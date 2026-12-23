import Foundation
@preconcurrency import MapboxMaps
import Metal
import QuartzCore

/// What one frame draws: the instances in draw order.
struct MapFacesDrawList {
    var instances: [MapFaceInstance]
    /// Drawn only for the top three's sheets (#2637): nothing else moves.
    var isSheetFrame = false
    /// The halo's passes (#2769, #2792), in order: the heard face's halo,
    /// at rest or on its way to the next one, then the old one fading in
    /// place (#2922) — the same component.
    var halos: [MapHaloHandoffUniforms] = []
    /// Where the faces over the halo begin (#2814): the halo's pass is drawn
    /// after `instances[..<aboveHalo]` and before the rest.
    var aboveHalo: Int?
    /// The flowers' shadows and dots (#2863), drawn under every face.
    var flowers = MapFlowerPass()
    /// Drawn over every face, last (#3073): the halo while the reticle's
    /// ring morphs into it, then the reticle while the viewer aims.
    var halosOver: [MapHaloHandoffUniforms] = []
    var flowersOver = MapFlowerPass()
    /// The places' names (#3103), under every face; the one count, over them.
    var placeNames: [MapPlaceLabelQuad] = []
    var placeCount: [MapPlaceLabelQuad] = []
    static let empty = MapFacesDrawList(instances: [])

    /// Whether a face shows the blurred map (#2756): an icon alone, bare. A
    /// text post's icon stands on its bubble's ground (#2925), so a map of
    /// covers and bubbles has none, and blurring it for them cost a scale and
    /// a Gaussian of the whole drawable every frame (#3128).
    var showsBlurredMap: Bool {
        instances.contains { $0.flags & (MapFaceInstance.Flags.bare | MapFaceInstance.Flags.bubble)
            == MapFaceInstance.Flags.bare }
    }
}

/// The faces' custom layer (#2628): ONE instanced draw call per frame, inside
/// Mapbox's own render pass, added with the PUBLIC
/// `addPersistentCustomLayer(withId:layerHost:layerPosition:)` — no
/// `@_spi(Experimental)` (#2626).
///
/// Mapbox calls `render` on the main thread, from its display link, once per
/// drawn frame. The scene (`prepare`) steps its springs there and hands back
/// the instances; the atlas uploads at most 4 cells; the instances go into
/// one of three buffers and the draw is encoded on Mapbox's command buffer.
///
/// ⚠️ ONE DRAW A FRAME: the custom layer is its own render pass, about 0.9 ms
/// of GPU even for a few faces (#2626).
final class MapFacesRenderer: NSObject, CustomLayerHost, @unchecked Sendable {
    /// The frame's draw list, asked of the scene inside `render` (main).
    var prepare: (@MainActor (MapFacesFrame) -> MapFacesDrawList)?
    /// The cells that landed on the GPU this frame (main).
    var cellsLanded: (@MainActor ([Int]) -> Void)?
    /// A sheet's slot finished landing this frame (main, #2637).
    var sheetLanded: (@MainActor (Int) -> Void)?
    let atlas = MapFacesAtlas()
    /// The top three's sprite sheets (#2637), made only when enabled.
    let sheets = MapFacesSheets()
    /// The sheets' clock starts here.
    private let epoch = CACurrentMediaTime()

    /// The sheets' clock at `time`, as the shader reads it (`clock.x`).
    func sheetClock(at time: CFTimeInterval) -> Float {
        MapFacesSheets.clock(at: time, epoch: epoch)
    }
    let stats = MapFacesStats()
    /// The appearance's ground (`MapFaceUniforms.rim`), set on main by the
    /// scene when the appearance changes: an icon's disc leans to it.
    var rimColor = MapFacesRenderer.rim(dark: false)
    /// The drawable's pixels per point, read from each frame's attachment.
    private(set) var pixelsPerPoint: Double = 3

    private var device: MTLDevice?
    private var colorFormat: MTLPixelFormat = .bgra8Unorm
    private var depthFormat: MTLPixelFormat = .invalid
    private var pipeline: MTLRenderPipelineState?
    /// The halo's handoff (#2769): a second draw in the same pass.
    private var handoffPipeline: MTLRenderPipelineState?
    /// The flowers' shadows and dots (#2863): drawn first in the same pass.
    private var flowerPipeline: MTLRenderPipelineState?
    /// The places' names (#3103): a quad each in the same pass, their
    /// pictures by words and look — eight names, the count, and those fading.
    private var placeLabelPipeline: MTLRenderPipelineState?
    let placeLabels = MapTextTileTexture(capacity: 24)
    private var pipelineSamples = 0
    private var depthState: MTLDepthStencilState?
    private var sampler: MTLSamplerState?
    /// The map behind the faces, blurred, for an icon's disc (#2756).
    let backdrop = MapFacesBackdrop()
    /// The heard face's live frame (#2769), and where its halo's pulse is (main).
    let live = MapFacesLive()
    /// The text tiles' words (#2952): their pictures, the two slots' keys
    /// (#2982, r26) and the shader's numbers this frame (main,
    /// `MapFacesScene+TextTile`).
    let textTile = MapTextTileTexture()
    var textKeys: [String?] = []
    var textUniform = SIMD4<Float>()
    var haloLevel: Float = 0
    /// How much of the halo shows (`MapFaceHaloFade`, #2773).
    var haloFade: Float = 1
    /// The heard face's speaker's glyphs (#3070) and how far it has turned
    /// to the muted one (main, `MapSpeakerMute`).
    let speakerGlyphs = MapSpeakerGlyphs()
    var speakerMuted: Float = 0
    /// A 1 × 1 texture standing in for the live planes when none is bound:
    /// never sampled, no instance is live then.
    private var placeholder2D: MTLTexture?
    /// Whether the faces blur the map behind an icon (a DEBUG run turns it
    /// off to measure its cost, `-map-faces-no-backdrop`).
    var isBackdropEnabled = true
    private var backdropReady = false
    #if DEBUG || LOAD_SUITE
    /// The frames that blurred the map (#3128, the load suite's count).
    private(set) var backdropEncodes = 0
    /// The faces and dots of the last frame.
    private(set) var drawnInstances = 0
    #endif
    private var buffers: [MTLBuffer] = []
    private var capacity = 0
    private var slot = 0
    private let inFlight = DispatchSemaphore(value: 3)
    private(set) var frameIndex = 0

    /// White on the light map, near-black on the dark one.
    static func rim(dark: Bool) -> SIMD4<Float> {
        MapFaceRim.color(dark: dark)
    }

    // MARK: CustomLayerHost

    func renderingWillStart(_ metalDevice: MTLDevice, colorPixelFormat: UInt, depthStencilPixelFormat: UInt) {
        device = metalDevice
        colorFormat = MTLPixelFormat(rawValue: colorPixelFormat) ?? .bgra8Unorm
        depthFormat = MTLPixelFormat(rawValue: depthStencilPixelFormat) ?? .invalid
        let depth = MTLDepthStencilDescriptor()
        depth.depthCompareFunction = .always
        depth.isDepthWriteEnabled = false
        depthState = metalDevice.makeDepthStencilState(descriptor: depth)
        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.minFilter = .linear
        samplerDescriptor.magFilter = .linear
        samplerDescriptor.mipFilter = .linear
        samplerDescriptor.sAddressMode = .clampToEdge
        samplerDescriptor.tAddressMode = .clampToEdge
        sampler = metalDevice.makeSamplerState(descriptor: samplerDescriptor)
        makeBuffers(capacity: 1024)
        atlas.makeTexture(device: metalDevice)
        sheets.makeTexture(device: metalDevice)
        live.makeCache(device: metalDevice)
        speakerGlyphs.makeTexture(device: metalDevice)
        let one = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: 1, height: 1, mipmapped: false)
        one.usage = .shaderRead
        placeholder2D = metalDevice.makeTexture(descriptor: one)
        pipelineSamples = 0
    }

    func render(
        _ parameters: CustomLayerRenderParameters, mtlCommandBuffer: MTLCommandBuffer,
        mtlRenderPassDescriptor: MTLRenderPassDescriptor
    ) {
        let started = CACurrentMediaTime()
        frameIndex += 1
        let frame = MapFacesFrame(parameters)
        if let pixels = mtlRenderPassDescriptor.colorAttachments[0].texture?.width, parameters.width > 0 {
            pixelsPerPoint = Double(pixels) / parameters.width
        }
        let list = drawList(for: frame)
        #if DEBUG || LOAD_SUITE
        drawnInstances = list.instances.count
        #endif
        if !list.instances.isEmpty {
            var uniforms = frame.uniforms(
                pixelsPerPoint: pixelsPerPoint, cellUV: MapFacesAtlas.cellUV,
                cellsPerRow: Float(MapFacesAtlas.cellsPerRow), cellsPerPage: Float(MapFacesAtlas.cellsPerPage)
            )
            uniforms.rim = rimColor
            let grid = MapFacesSheets.gridUniforms
            uniforms.clock = SIMD4(sheetClock(at: started), grid.x, grid.y, grid.z)
            let liveFrame = live.bind()
            uniforms.live = liveFrame?.uniforms ?? .zero
            uniforms.picture = liveFrame?.picture ?? .zero
            uniforms.halo = SIMD4(haloLevel, haloFade, speakerMuted, 0)
            // The tiles' words, once their pictures are on the GPU (#2952):
            // a slot whose picture is not there shows none.
            let words = (0..<MapFacesTextTiles.slots).map { slot in
                textTile.bind(slot < textKeys.count ? textKeys[slot] : nil, device: device)
            }
            uniforms.text = textUniform
            for (slot, bound) in words.enumerated() where bound == nil {
                uniforms.text[slot] = 0
            }
            if let liveFrame {
                // The frame's textures live until the GPU is done with them.
                let kept = liveFrame.keep
                mtlCommandBuffer.addCompletedHandler { _ in withExtendedLifetime(kept) {} }
            }
            backdropReady = isBackdropEnabled && list.showsBlurredMap && device.map {
                backdrop.encode(from: mtlRenderPassDescriptor.colorAttachments[0].texture,
                                commandBuffer: mtlCommandBuffer, device: $0)
            } ?? false
            #if DEBUG || LOAD_SUITE
            if backdropReady { backdropEncodes += 1 }
            #endif
            encode(list, uniforms: uniforms, frame: frame, commandBuffer: mtlCommandBuffer,
                   descriptor: mtlRenderPassDescriptor, live: liveFrame, words: words)
        }
        let isSheetFrame = list.isSheetFrame
        stats.recordCPU((CACurrentMediaTime() - started) * 1000, at: started, sheetFrame: isSheetFrame)
        mtlCommandBuffer.addCompletedHandler { [stats] buffer in
            let gpu = (buffer.gpuEndTime - buffer.gpuStartTime) * 1000
            if gpu > 0 { stats.recordGPU(gpu, sheetFrame: isSheetFrame) }
        }
    }

    /// What `frame` draws (main): the cells and the sheet's row waiting go up,
    /// the scene hears what landed, then steps and lists its instances. All
    /// of a frame but its encoding, so the load suite (#3128) runs a session
    /// of frames with no map view.
    func drawList(for frame: MapFacesFrame) -> MapFacesDrawList {
        let landed = atlas.upload()
        if sheets.isEnabled, sheets.texture == nil, let device { sheets.makeTexture(device: device) }
        let sheetSlot = sheets.upload()
        let prepare = prepare
        let cellsLanded = cellsLanded
        let sheetLanded = sheetLanded
        return MainActor.assumeIsolated {
            if !landed.isEmpty { cellsLanded?(landed) }
            if let sheetSlot { sheetLanded?(sheetSlot) }
            return prepare?(frame) ?? .empty
        }
    }

    func renderingWillEnd() {
        pipeline = nil
        handoffPipeline = nil
        flowerPipeline = nil
        placeLabelPipeline = nil
        buffers = []
        capacity = 0
        atlas.dropTexture()
        sheets.dropTexture()
        backdrop.drop()
        live.drop()
        textTile.drop()
        placeLabels.drop()
        speakerGlyphs.drop()
        placeholder2D = nil
    }

    // MARK: Encoding

    private func encode(
        _ list: MapFacesDrawList, uniforms: MapFaceUniforms, frame: MapFacesFrame,
        commandBuffer: MTLCommandBuffer, descriptor: MTLRenderPassDescriptor, live: MapFacesLive.Bound?,
        words: [MTLTexture?]
    ) {
        let instances = list.instances
        let samples = descriptor.colorAttachments[0].texture?.sampleCount ?? 1
        if samples != pipelineSamples || pipeline == nil, let device {
            let key = MapFacesShaderCache.Key(color: colorFormat, depth: depthFormat, samples: samples)
            pipeline = MapFacesShaderCache.shared.pipeline(device: device, key: key)
            handoffPipeline = MapFacesShaderCache.shared.pipeline(device: device, key: key, program: .handoff)
            flowerPipeline = MapFacesShaderCache.shared.pipeline(device: device, key: key, program: .flower)
            placeLabelPipeline = MapFacesShaderCache.shared.pipeline(device: device, key: key, program: .placeLabel)
            pipelineSamples = samples
        }
        guard let pipeline, let texture = atlas.texture else { return }
        if instances.count > capacity { makeBuffers(capacity: instances.count * 2) }
        // ⚠️ NEVER A HUNG MAP: should a command buffer never complete, the
        // frame draws from a fresh buffer instead of waiting for ever.
        let acquired = inFlight.wait(timeout: .now() + .milliseconds(50)) == .success
        let buffer: MTLBuffer
        if acquired, buffers.count == 3 {
            slot = (slot + 1) % 3
            buffer = buffers[slot]
        } else if let fresh = device?.makeBuffer(
            length: MemoryLayout<MapFaceInstance>.stride * instances.count, options: .storageModeShared
        ) {
            buffer = fresh
        } else {
            if acquired { inFlight.signal() }
            return
        }
        instances.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            buffer.contents().copyMemory(from: base, byteCount: MemoryLayout<MapFaceInstance>.stride * instances.count)
        }
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else {
            if acquired { inFlight.signal() }
            return
        }
        encoder.label = "map-faces"
        encoder.setViewport(MTLViewport(
            originX: 0, originY: 0, width: frame.width * pixelsPerPoint, height: frame.height * pixelsPerPoint,
            znear: 0, zfar: 1
        ))
        if let depthState { encoder.setDepthStencilState(depthState) }
        encoder.setCullMode(.none)
        encodeFlowers(list.flowers, frame: frame, encoder: encoder)
        encodePlaceLabels(list.placeNames, frame: frame, encoder: encoder)
        // The faces' state, set once; the halo's pass only swaps the
        // pipeline and its own bytes at index 1.
        var values = uniforms
        func bindFaces() {
            encoder.setRenderPipelineState(pipeline)
            encoder.setVertexBytes(&values, length: MemoryLayout<MapFaceUniforms>.stride, index: 1)
            encoder.setFragmentBytes(&values, length: MemoryLayout<MapFaceUniforms>.stride, index: 1)
        }
        bindFaces()
        encoder.setVertexBuffer(buffer, offset: 0, index: 0)
        encoder.setFragmentTexture(texture, index: 0)
        // No sheet texture (not asked for, or not made yet): the atlas stands
        // in, never sampled — no instance names a sheet then.
        encoder.setFragmentTexture(sheets.texture ?? texture, index: 1)
        if let sampler { encoder.setFragmentSamplerState(sampler, index: 0) }
        // No backdrop this frame (an unreadable drawable): the atlas stands
        // in, never sampled — the disc takes its opaque fallback.
        let backdropTexture = backdropReady ? backdrop.texture : nil
        var hasBackdrop: Float = backdropTexture == nil ? 0 : 1
        encoder.setFragmentTexture(backdropTexture ?? texture, index: 2)
        encoder.setFragmentBytes(&hasBackdrop, length: MemoryLayout<Float>.stride, index: 2)
        // The heard face's planes (#2769); the placeholder stands in.
        let stand = placeholder2D ?? backdropTexture
        if let luma = live?.luma ?? stand { encoder.setFragmentTexture(luma, index: 3) }
        if let chroma = live?.chroma ?? live?.luma ?? stand { encoder.setFragmentTexture(chroma, index: 4) }
        // Its sharp cover under the frame (#2811, #2950).
        if let still = live?.still ?? stand { encoder.setFragmentTexture(still, index: 5) }
        // The text tiles' words (#2952), a slot each (#2982, r26).
        for (slot, bound) in words.enumerated() {
            if let picture = bound ?? stand { encoder.setFragmentTexture(picture, index: 6 + slot) }
        }
        // The heard face's speaker's glyphs (#3070).
        if let glyphs = speakerGlyphs.texture ?? stand { encoder.setFragmentTexture(glyphs, index: 8) }
        // ⚠️ THE HALO ABOVE THE FACES (#2814, the owner 2026-12-09: the
        // neighbours covered it): every other face first, then the halo —
        // at rest or travelling —, then the faces it lifts (`aboveHalo` on).
        let split = min(max(list.aboveHalo ?? instances.count, 0), instances.count)
        if !list.halos.isEmpty, let handoffPipeline {
            if split > 0 {
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: split)
            }
            encoder.setRenderPipelineState(handoffPipeline)
            for halo in list.halos {
                var haloValues = halo
                encoder.setVertexBytes(&haloValues, length: MemoryLayout<MapHaloHandoffUniforms>.stride, index: 1)
                encoder.setFragmentBytes(&haloValues, length: MemoryLayout<MapHaloHandoffUniforms>.stride, index: 1)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            }
            if split < instances.count {
                bindFaces()
                encoder.drawPrimitives(
                    type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: instances.count - split,
                    baseInstance: split
                )
            }
        } else {
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: instances.count)
        }
        encodePlaceLabels(list.placeCount, frame: frame, encoder: encoder)
        // Over every face (#3073): the ring becoming the halo, then the
        // reticle while the viewer aims.
        if !list.halosOver.isEmpty, let handoffPipeline {
            encoder.setRenderPipelineState(handoffPipeline)
            for halo in list.halosOver {
                var haloValues = halo
                encoder.setVertexBytes(&haloValues, length: MemoryLayout<MapHaloHandoffUniforms>.stride, index: 1)
                encoder.setFragmentBytes(&haloValues, length: MemoryLayout<MapHaloHandoffUniforms>.stride, index: 1)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            }
        }
        encodeFlowers(list.flowersOver, frame: frame, encoder: encoder)
        encoder.endEncoding()
        if acquired {
            let semaphore = inFlight
            commandBuffer.addCompletedHandler { _ in semaphore.signal() }
        }
    }

    /// The flowers' fields and dots (#2863), under every face: one instanced
    /// quad per flower's field or dot, the fields reading their branches
    /// from the same buffer, after the instances. That buffer is made per
    /// frame, only while a flower is on the map, under the DEBUG flag.
    private func encodeFlowers(_ flowers: MapFlowerPass, frame: MapFacesFrame, encoder: MTLRenderCommandEncoder) {
        guard !flowers.isEmpty, let flowerPipeline, let device else { return }
        let instanceBytes = MemoryLayout<MapFlowerInstance>.stride * flowers.instances.count
        let branchBytes = MemoryLayout<MapFlowerBranchInstance>.stride * flowers.branches.count
        guard let buffer = device.makeBuffer(length: instanceBytes + branchBytes, options: .storageModeShared) else {
            return
        }
        flowers.instances.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            buffer.contents().copyMemory(from: base, byteCount: instanceBytes)
        }
        flowers.branches.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            buffer.contents().advanced(by: instanceBytes).copyMemory(from: base, byteCount: branchBytes)
        }
        encoder.setRenderPipelineState(flowerPipeline)
        encoder.setVertexBuffer(buffer, offset: 0, index: 0)
        // A frame of dots alone still binds the branches' slot.
        encoder.setFragmentBuffer(buffer, offset: branchBytes > 0 ? instanceBytes : 0, index: 2)
        var view = SIMD4<Float>(
            Float(frame.width), Float(frame.height), Float(MapFlowerShadows.feather),
            Float(MapFlowerShadows.gradientCurve)
        )
        encoder.setVertexBytes(&view, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
        encoder.setFragmentBytes(&view, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
        encoder.drawPrimitives(
            type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: flowers.instances.count
        )
    }

    /// The places' names (#3103): one quad each, its picture its own. One
    /// whose picture is not on the GPU draws nothing this frame.
    private func encodePlaceLabels(
        _ labels: [MapPlaceLabelQuad], frame: MapFacesFrame, encoder: MTLRenderCommandEncoder
    ) {
        guard !labels.isEmpty, let placeLabelPipeline else { return }
        encoder.setRenderPipelineState(placeLabelPipeline)
        for label in labels {
            guard let picture = placeLabels.bind(label.key, device: device) else { continue }
            var values = MapPlaceLabelUniforms(
                rect: SIMD4(
                    Float(label.rect.minX), Float(label.rect.minY), Float(label.rect.width), Float(label.rect.height)
                ),
                view: SIMD4(Float(frame.width), Float(frame.height), label.opacity, 0)
            )
            encoder.setVertexBytes(&values, length: MemoryLayout<MapPlaceLabelUniforms>.stride, index: 1)
            encoder.setFragmentBytes(&values, length: MemoryLayout<MapPlaceLabelUniforms>.stride, index: 1)
            encoder.setFragmentTexture(picture, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
    }

    private func makeBuffers(capacity count: Int) {
        guard let device else { return }
        let length = MemoryLayout<MapFaceInstance>.stride * max(count, 1)
        buffers = (0..<3).compactMap { _ in device.makeBuffer(length: length, options: .storageModeShared) }
        capacity = buffers.count == 3 ? max(count, 1) : 0
    }
}

extension MapFacesFrame {
    /// The frame Mapbox is drawing: its projection matrix, and on the globe
    /// its model and transition matrices and phase (Mapbox's custom-layer
    /// example).
    init(_ parameters: CustomLayerRenderParameters) {
        let projection = parameters.projection
        self.init(
            width: parameters.width, height: parameters.height, zoom: parameters.zoom,
            latitude: parameters.latitude, longitude: parameters.longitude, bearing: parameters.bearing,
            projection: Self.matrix(parameters.projectionMatrix.map(\.doubleValue)),
            transition: Self.matrix(projection.getTransitionMatrix().map(\.doubleValue)),
            model: Self.matrix(projection.getModelMatrix().map(\.doubleValue)),
            phase: Double(projection.getTransitionPhase()),
            // ⚠️ THE LAYER'S PITCH IS IN RADIANS (0.7853 at the camera's 45°,
            // measured on the simulator, Mapbox 11.36), the camera state's in
            // degrees: a frame compared in the wrong unit is always stale.
            worldSize: Projection.worldSize(scale: pow(2, parameters.zoom)), pitch: parameters.pitch * 180 / .pi
        )
    }
}

/// The faces' numbers (#2628), recorded on the main thread (CPU, frames)
/// and on Metal's completion thread (GPU), behind one lock.
final class MapFacesStats: @unchecked Sendable {
    private let lock = NSLock()
    private var cpu = RollingSamples()
    private var gpu = RollingSamples()
    private var intervals = RollingSamples()
    private var placement = RollingSamples()
    private var lastFrame: CFTimeInterval = 0
    /// The frames drawn only for the top three's sheets (#2637): their GPU
    /// time and when they were drawn.
    private var sheetGPU = RollingSamples()
    private var sheetFrameTimes: [CFTimeInterval] = []
    private var lastWasSheetFrame = false

    /// Our CPU in `render`, and the interval since the last drawn frame
    /// (a frame's time while the map draws continuously). A frame drawn
    /// only for the top three's sheets (#2637) is counted apart: its 83 ms
    /// beat is the sheet's frame rate, not a slow frame.
    func recordCPU(_ milliseconds: Double, at time: CFTimeInterval, sheetFrame: Bool = false) {
        lock.lock()
        cpu.add(milliseconds)
        let interval = (time - lastFrame) * 1000
        // Only back-to-back frames: an idle map draws nothing, and the gap
        // since its last frame is no frame time.
        if lastFrame > 0, interval < 100, !sheetFrame, !lastWasSheetFrame { intervals.add(interval) }
        if sheetFrame {
            sheetFrameTimes.append(time)
            sheetFrameTimes.removeAll { time - $0 > Self.sheetWindow }
        }
        lastFrame = time
        lastWasSheetFrame = sheetFrame
        lock.unlock()
    }

    /// The map's whole frame on the GPU, our pass included.
    func recordGPU(_ milliseconds: Double, sheetFrame: Bool = false) {
        lock.lock()
        gpu.add(milliseconds)
        if sheetFrame { sheetGPU.add(milliseconds) }
        lock.unlock()
    }

    /// The window the sheets' frame rate is counted over, in seconds.
    static let sheetWindow = 2.0

    func recordPlacement(_ milliseconds: Double) {
        lock.lock()
        placement.add(milliseconds)
        lock.unlock()
    }

    struct Summary {
        var cpuP95: Double
        var cpuMean: Double
        var gpuP95: Double
        var gpuMean: Double
        var frameP95: Double
        var frames: Int
        var placementP95: Double
        var placementLast: Double
        /// The frames a second drawn only for the sheets, over the last
        /// `sheetWindow`; their GPU mean and p95 (#2637).
        var sheetFPS: Double
        var sheetGPUMean: Double
        var sheetGPUP95: Double
    }

    var summary: Summary {
        lock.lock()
        defer { lock.unlock() }
        let now = CACurrentMediaTime()
        let recent = sheetFrameTimes.count { now - $0 <= Self.sheetWindow }
        return Summary(
            cpuP95: cpu.p95, cpuMean: cpu.mean, gpuP95: gpu.p95, gpuMean: gpu.mean, frameP95: intervals.p95,
            frames: intervals.count, placementP95: placement.p95, placementLast: placement.last,
            sheetFPS: Double(recent) / Self.sheetWindow, sheetGPUMean: sheetGPU.mean, sheetGPUP95: sheetGPU.p95
        )
    }

    func reset() {
        lock.lock()
        cpu = RollingSamples()
        gpu = RollingSamples()
        intervals = RollingSamples()
        placement = RollingSamples()
        sheetGPU = RollingSamples()
        sheetFrameTimes.removeAll()
        lastWasSheetFrame = false
        lastFrame = 0
        lock.unlock()
    }
}

/// The last `limit` samples, with their mean and 95th percentile.
struct RollingSamples {
    private(set) var values: [Double] = []
    let limit: Int

    init(limit: Int = 600) {
        self.limit = limit
    }

    var count: Int { values.count }
    var last: Double { values.last ?? 0 }
    var mean: Double { values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count) }

    var p95: Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        return sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.95))]
    }

    mutating func add(_ value: Double) {
        values.append(value)
        if values.count > limit { values.removeFirst(values.count - limit) }
    }
}
