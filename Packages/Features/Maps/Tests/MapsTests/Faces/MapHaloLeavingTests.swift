import CoreGraphics
import DesignSystem
import Metal
import Testing
@testable import Maps

/// The drop of light leaves from the halo, never over a face (#2951): the
/// leaving face lies under the halo's pass till the drop has cleared it
/// (#2814), and the pass is transparent over its picture and its mark for
/// the whole step — the halo a ring with the face as its hole, the drop a
/// bead pulled off its edge toward the target. Reduce Motion: no travel.
struct MapHaloLeavingTests {
    private static let screen = CGSize(width: 400, height: 800)
    private static let from = CGPoint(x: 120, y: 300)
    private static let target = MapFaceSlot(
        id: "b", centre: CGPoint(x: 300, y: 520), radius: 30, isDot: false, tier: .topFirst
    )

    /// Every shape a face leaves from (#2785, #2792, #2949): a circle with
    /// its rim, a bare one, a rounded square, 4:5 and 5:4, a bare badged
    /// circle (its cut), an avatar whose rim follows its cut, a bare badged
    /// square.
    private static var shapes: [(name: String, slot: MapFaceSlot)] {
        let square = 30 * MapFaceShape.squareCorner
        func slot(
            corner: Double? = nil, bare: Bool = false, marked: Bool = false, followsCut: Bool = false,
            aspect: Double = 1
        ) -> MapFaceSlot {
            MapFaceSlot(
                id: "a", centre: from, radius: 30, isDot: false, tier: .topFirst, corner: corner, isBare: bare,
                markDiameter: marked || followsCut ? 0.6 : 0, aspect: aspect
            )
        }
        return [
            ("circle", slot()), ("bare circle", slot(bare: true)), ("rounded square", slot(corner: square)),
            ("4:5", slot(corner: square, aspect: 0.8)), ("5:4", slot(corner: square, aspect: 1.25)),
            ("badged icon", slot(bare: true, marked: true)), ("badged avatar", slot(marked: true, followsCut: true)),
            ("badged square", slot(corner: square, bare: true, marked: true)),
        ]
    }

    /// Points inside the face's picture by the CPU twin (`edgeDistance`),
    /// a pixel clear of its edge, on a 3 pt grid — and its mark's centre
    /// when it wears one.
    private static func inside(_ slot: MapFaceSlot) -> [SIMD2<Float>] {
        let shape = MapHaloShape(slot)
        var points: [SIMD2<Float>] = []
        for dx in stride(from: -45.0, through: 45, by: 3) {
            for dy in stride(from: -45.0, through: 45, by: 3) {
                let point = CGPoint(x: slot.centre.x + dx, y: slot.centre.y + dy)
                if shape.edgeDistance(to: point) < -1 { points.append(SIMD2(Float(point.x), Float(point.y))) }
            }
        }
        if slot.isMarked {
            let box = MapFaceAspect.halves(radius: 1, ratio: slot.aspect)
            let markY = box.height + Double(AvatarMarkCut.roundOutward) * slot.markDiameter
            points.append(SIMD2(Float(slot.centre.x), Float(slot.centre.y + markY * slot.radius)))
        }
        return points
    }

    /// ⚠️ AT NO MOMENT OF THE STEP IS THE LEAVING FACE COVERED BY COLOUR
    /// (the owner's device, 2026-12-15: a violet-to-cyan block the size of
    /// the face): from the take-off to the landing, for every shape, every
    /// point of its picture and its mark is left clear.
    @Test func theDropNeverCoversTheFaceItLeaves() throws {
        guard let gpu = HaloGPU() else { return }
        for (name, slot) in Self.shapes {
            var handoff = try #require(MapHaloHandoff.begin(
                from: ("a", slot), to: ("b", Self.target), level: 0.6, reduceMotion: false, viewSize: Self.screen,
                now: 10
            ), "\(name)")
            let points = Self.inside(slot)
            #expect(points.count > 50, "\(name)")
            var now = 10.0, frame = 0
            var uniforms = handoff.uniforms(at: now, viewSize: Self.screen)
            while true {
                let alphas = try gpu.colours(uniforms, at: points).map(\.w)
                let worst = alphas.max() ?? 0
                #expect(worst < 0.02, "\(name): frame \(frame) covers the face by \(worst)")
                if frame > 240 { break }
                now += 1.0 / 120
                frame += 1
                guard case .draw(let next) = handoff.step(
                    at: now, leavingSlot: slot, targetSlot: Self.target, viewSize: Self.screen
                ) else { break }
                uniforms = next
            }
            #expect(handoff.hasClearedLeaving, "\(name): the drop never left the face")
            #expect(frame > 20, "\(name): the flight was cut short")
        }
    }

    /// The take-off is the halo's ring round the face, lit all round; then
    /// the drop pulls off its edge on the side facing the target, a bead:
    /// the light just off the edge leans straight toward it (within 8°).
    @Test func theDropLeavesFromTheHalosEdgeTowardTheTarget() throws {
        guard let gpu = HaloGPU() else { return }
        let slot = Self.shapes[0].slot
        var handoff = try #require(MapHaloHandoff.begin(
            from: ("a", slot), to: ("b", Self.target), level: 0.6, reduceMotion: false, viewSize: Self.screen, now: 10
        ))
        let way = SIMD2<Float>(Float(Self.target.centre.x - Self.from.x), Float(Self.target.centre.y - Self.from.y))
        let toward = way / (way.x * way.x + way.y * way.y).squareRoot()
        let centre = SIMD2<Float>(Float(Self.from.x), Float(Self.from.y))
        let ring = (0..<16).map { step -> SIMD2<Float> in
            let angle = Float(step) * .pi / 8
            return centre + SIMD2(cos(angle), sin(angle)) * 32
        }
        let first = try gpu.colours(handoff.uniforms(at: 10, viewSize: Self.screen), at: ring)
        #expect(first.allSatisfy { $0.w > 0.1 }, "the take-off is no ring: \(first.map(\.w))")
        // Just off the edge, all round: once the ring gathers, the drop's
        // light there is on the target's side.
        let edge = (0..<24).map { step -> SIMD2<Float> in
            let angle = Float(step) * .pi / 12
            return centre + SIMD2(cos(angle), sin(angle)) * 36
        }
        var pulled = false
        var now = 10.0
        for _ in 0..<14 {
            now += 1.0 / 120
            guard case .draw(let uniforms) = handoff.step(
                at: now, leavingSlot: slot, targetSlot: Self.target, viewSize: Self.screen
            ) else { break }
            let alphas = try gpu.colours(uniforms, at: edge).map(\.w)
            guard let top = alphas.max(), let low = alphas.min(), top - low > 0.2 else { continue }
            // Where the light off the edge leans: its points weighted by how
            // much brighter than the dimmest they are.
            var lean = SIMD2<Float>()
            for (index, alpha) in alphas.enumerated() { lean += (edge[index] - centre) * (alpha - low) }
            let length = (lean.x * lean.x + lean.y * lean.y).squareRoot()
            guard length > 0 else { continue }
            let facing = (lean.x * toward.x + lean.y * toward.y) / length
            #expect(facing > 0.99, "the bead leaves \(acos(min(facing, 1)) * 180 / .pi)° off the target's way")
            pulled = true
        }
        #expect(pulled, "the drop does not leave from the edge facing the target")
    }

    /// The halo at rest is unchanged: its face over it (#2814), nothing
    /// masked — the quiet fade (#2922) and Reduce Motion's fade in place
    /// leave the face clear too.
    @Test func theRestingHaloIsUnmaskedAndTheQuietFadeLeavesTheFaceClear() throws {
        guard let gpu = HaloGPU() else { return }
        let slot = Self.shapes[0].slot
        let points = Self.inside(slot)
        let resting = MapHaloHandoffUniforms.resting(
            on: MapHaloShape(slot), level: 0.5, brightness: 1, viewSize: Self.screen
        )
        #expect(try gpu.colours(resting, at: points).allSatisfy { $0.w > 0.3 }, "the resting halo changed")
        var fade = MapHaloHandoff.fadeInPlace("a", slot: slot, level: 0.5, now: 10)
        guard case .draw(let uniforms) = fade.step(at: 10.05, leavingSlot: slot, targetSlot: nil, viewSize: Self.screen)
        else {
            Issue.record("the quiet fade drew nothing")
            return
        }
        #expect(try gpu.colours(uniforms, at: points).allSatisfy { $0.w < 0.02 }, "the quiet fade covers its face")
    }

    /// The drop runs after the viewer's own step only (#2922), and never
    /// under Reduce Motion: the halos cross-fade (#2951).
    @Test func reduceMotionCrossFadesTheHalos() {
        #expect(MapFacesScene.haloTravels(viewerStepped: true, reducesMotion: false))
        #expect(!MapFacesScene.haloTravels(viewerStepped: true, reducesMotion: true))
        #expect(!MapFacesScene.haloTravels(viewerStepped: false, reducesMotion: false))
        let slot = Self.shapes[0].slot
        #expect(MapHaloHandoff.begin(
            from: ("a", slot), to: ("b", Self.target), level: 0, reduceMotion: true, viewSize: Self.screen, now: 0
        ) == nil)
    }
}

/// The halo's pass (`handoffColour`) run on the GPU at given points.
struct HaloGPU {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let pipeline: MTLComputePipelineState

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        let kernel = """

        kernel void haloLeavingTwin(constant HandoffUniforms &h [[buffer(0)]],
                                    device const float2 *points [[buffer(1)]],
                                    device float4 *output [[buffer(2)]], uint id [[thread_position_in_grid]]) {
            float4 fromTip; float4 fromDirs; float4 toTip; float4 toDirs;
            handoffTips(h, fromTip, fromDirs, toTip, toDirs);
            output[id] = handoffColour(points[id], h, fromTip, fromDirs, toTip, toDirs);
        }
        """
        guard let library = try? device.makeLibrary(source: MapFacesShaders.source + kernel, options: nil),
              let function = library.makeFunction(name: "haloLeavingTwin"),
              let pipeline = try? device.makeComputePipelineState(function: function) else { return nil }
        (self.device, self.queue, self.pipeline) = (device, queue, pipeline)
    }

    func colours(_ uniforms: MapHaloHandoffUniforms, at points: [SIMD2<Float>]) throws -> [SIMD4<Float>] {
        let count = points.count
        let output = try #require(device.makeBuffer(length: MemoryLayout<SIMD4<Float>>.stride * max(count, 1)))
        let buffer = try #require(queue.makeCommandBuffer())
        let encoder = try #require(buffer.makeComputeCommandEncoder())
        encoder.setComputePipelineState(pipeline)
        var values = uniforms
        encoder.setBytes(&values, length: MemoryLayout<MapHaloHandoffUniforms>.stride, index: 0)
        encoder.setBytes(points, length: MemoryLayout<SIMD2<Float>>.stride * max(count, 1), index: 1)
        encoder.setBuffer(output, offset: 0, index: 2)
        encoder.dispatchThreads(
            MTLSize(width: count, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1)
        )
        encoder.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        let bound = output.contents().bindMemory(to: SIMD4<Float>.self, capacity: count)
        return (0..<count).map { bound[$0] }
    }
}
