import CoreGraphics
import Metal
import Testing
@testable import Maps

/// The swipe's target's quiet pre-halo and the dotted bridge to it (#2906):
/// the bridge's ends on both halos' edges for every halo shape, the
/// pre-halo at the release as the halo's first frame, the drop running
/// along the bridge, and their states.
struct MapPreHaloTests {
    private static let screen = CGSize(width: 400, height: 800)

    /// Every halo shape (#2785, #2792) at `centre`: a circle with its rim,
    /// a bare one, a rounded square, 4:5 and 5:4, a bare badged circle (its
    /// cut), an avatar whose rim follows its cut, a bare badged square.
    private static func shapes(_ id: String, at centre: CGPoint) -> [(name: String, slot: MapFaceSlot)] {
        let square = 30 * MapFaceShape.squareCorner
        func slot(
            corner: Double? = nil, bare: Bool = false, marked: Bool = false, followsCut: Bool = false,
            aspect: Double = 1
        ) -> MapFaceSlot {
            MapFaceSlot(
                id: id, centre: centre, radius: 30, isDot: false, tier: .topFirst, corner: corner, isBare: bare,
                isMarked: marked, rimFollowsCut: followsCut, aspect: aspect
            )
        }
        return [
            ("circle", slot()), ("bare circle", slot(bare: true)), ("rounded square", slot(corner: square)),
            ("4:5", slot(corner: square, aspect: 0.8)), ("5:4", slot(corner: square, aspect: 1.25)),
            ("badged icon", slot(bare: true, marked: true)), ("badged avatar", slot(marked: true, followsCut: true)),
            ("badged square", slot(corner: square, bare: true, marked: true))
        ]
    }

    /// Eight ways round, straight down through a badge's cut included.
    private static let directions: [CGVector] = (0..<8).map { step in
        let angle = Double(step) * .pi / 4
        return CGVector(dx: cos(angle), dy: sin(angle))
    }

    // MARK: - The bridge's ends

    /// ⚠️ ON BOTH HALOS' EDGES, FOR EVERY SHAPE (the issue's done-when): its
    /// start on the selection's halo edge and its end on the target's, on
    /// the line between their centres — measured by the Swift twin, then by
    /// the halo's own shader functions on the GPU.
    @Test func theBridgesEndsSitOnBothHalosEdgesForEveryShape() throws {
        var checks: [(point: CGPoint, shape: MapHaloShape)] = []
        for (fromName, fromSlot) in Self.shapes("a", at: CGPoint(x: 200, y: 400)) {
            for direction in Self.directions {
                let centre = CGPoint(x: 200 + direction.dx * 150, y: 400 + direction.dy * 150)
                for (toName, toSlot) in Self.shapes("b", at: centre) {
                    let from = MapHaloShape(fromSlot), to = MapHaloShape(toSlot)
                    let ends = try #require(MapAimBridge.ends(from: from, to: to), "\(fromName) → \(toName)")
                    let label = "\(fromName) → \(toName), \(direction)"
                    #expect(abs(from.edgeDistance(to: ends.start)) < 0.01, "its start is off: \(label)")
                    #expect(abs(to.edgeDistance(to: ends.end)) < 0.01, "its end is off: \(label)")
                    for point in [ends.start, ends.end] {
                        let across = (point.x - 200) * direction.dy - (point.y - 400) * direction.dx
                        #expect(abs(across) < 0.01, "off the line between the centres: \(label)")
                    }
                    checks += [(ends.start, from), (ends.end, to)]
                }
            }
        }
        try Self.expectOnTheShadersEdge(checks)
    }

    /// To the edge's arc (a target off the screen): from the halo's edge to
    /// the arc's point itself; none from inside the halo.
    @Test func toTheEdgesArcItRunsFromTheHalosEdgeToTheArcsPoint() throws {
        for (name, slot) in Self.shapes("a", at: CGPoint(x: 200, y: 400)) {
            let shape = MapHaloShape(slot)
            let arc = CGPoint(x: 400, y: 120)
            let ends = try #require(MapAimBridge.ends(from: shape, toward: arc), "\(name)")
            #expect(abs(shape.edgeDistance(to: ends.start)) < 0.01 && ends.end == arc, "\(name)")
            #expect(MapAimBridge.ends(from: shape, toward: CGPoint(x: 205, y: 400)) == nil, "\(name): from inside")
        }
    }

    /// The halo shader's own distance (`handoffShape`, `handoffCutShape`,
    /// their tips as its vertex finds them) at each point: on the edge.
    private static func expectOnTheShadersEdge(_ checks: [(point: CGPoint, shape: MapHaloShape)]) throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return }
        let kernel = """

        kernel void bridgeEdgeTwin(device const float4 *input [[buffer(0)]], device float *output [[buffer(1)]],
                                   uint id [[thread_position_in_grid]]) {
            float4 at = input[id * 3]; float4 shape = input[id * 3 + 1]; float4 cut = input[id * 3 + 2];
            if (cut.x > 0.5) {
                float4 tip; float4 dirs;
                handoffTip(shape.x, shape.z, shape.w, cut.y, cut.z, tip, dirs);
                output[id] = handoffCutShape(at.xy, at.zw, shape.x, cut.y, shape.y, shape.z, shape.w, tip, dirs);
            } else {
                output[id] = handoffShape(at.xy, at.zw, shape.y, shape.z, shape.w);
            }
        }
        """
        let inputs: [SIMD4<Float>] = checks.flatMap { check -> [SIMD4<Float>] in
            let shape = check.shape
            return [
                SIMD4(Float(check.point.x), Float(check.point.y), Float(shape.centre.x), Float(shape.centre.y)),
                SIMD4(Float(shape.outlineRadius), Float(shape.visibleRadius), Float(shape.corner), Float(shape.aspect)),
                SIMD4(shape.cuts ? 1 : 0, MapFaceRim.width, Float(MapHaloHandoffUniforms.defaultPixelsPerPoint), 0)
            ]
        }
        let output = try Self.run(
            kernel, named: "bridgeEdgeTwin", device: device, queue: queue, count: checks.count, outputIndex: 1
        ) { encoder in
            encoder.setBytes(inputs, length: MemoryLayout<SIMD4<Float>>.stride * inputs.count, index: 0)
        }
        let distances = output.contents().bindMemory(to: Float.self, capacity: checks.count)
        for index in checks.indices {
            #expect(abs(distances[index]) < 0.05, "the shader's edge is \(distances[index]) pt away")
        }
    }

    // MARK: - The release

    /// ⚠️ THE PRE-HALO'S STATE AT THE RELEASE IS THE HALO'S FIRST FRAME (the
    /// issue's done-when), for every shape. Travelling, the handoff's first
    /// frame draws the target's shape exactly as the pre-halo did — the same
    /// shape, size, cut, pulse, brightness and gradient — and the shader's
    /// colour round the target is the same, pixel for pixel. In place, the
    /// growth's first frame IS the pre-halo, and its last the halo at rest.
    @Test func thePreHalosStateAtTheReleaseIsTheHalosFirstFrame() throws {
        var preHalo = MapPreHalo()
        preHalo.aim("b")
        preHalo.step(elapsed: 0.1)
        let inset = preHalo.inset
        #expect(inset > MapPreHalo.quietInset && inset < MapPreHalo.hiddenInset, "released while still rising")
        let from = MapFaceSlot(id: "a", centre: CGPoint(x: 100, y: 300), radius: 30, isDot: false, tier: .topFirst)
        for (name, slot) in Self.shapes("b", at: CGPoint(x: 250, y: 470)) {
            let shape = MapHaloShape(slot)
            let quiet = preHalo.uniforms(on: shape, viewSize: Self.screen)
            let handoff = try #require(MapHaloHandoff.begin(
                from: ("a", from), to: ("b", slot), level: 0.7, reduceMotion: false, viewSize: Self.screen, now: 10,
                preHalo: slot.visibleRadius - inset
            ), "\(name)")
            let first = handoff.uniforms(at: 10, viewSize: Self.screen)
            #expect(first.to == quiet.to, "\(name): its shape or size jumps")
            #expect(first.outlines.z == quiet.outlines.z && first.outlines.w == quiet.outlines.w, "\(name)")
            #expect(first.cuts.y == quiet.cuts.y && first.aspects.y == quiet.aspects.y, "\(name): its cut jumps")
            #expect(first.joining == SIMD4(1, MapPreHalo.quietLevel, 1, 0), "\(name): its own steady look")
            #expect(quiet.view.w == MapPreHalo.quietLevel && quiet.view.z == 1 && quiet.joining == .zero, "\(name)")
            try Self.expectSameColour(round: shape, quiet, first, name)
            // In place (Reduce Motion, too far): the growth's ends.
            let growth = MapHaloGrowth(id: "b", inset: inset)
            let growing = { (grown: Double) in
                MapHaloHandoffUniforms.growing(
                    on: shape, inset: inset, growth: grown, level: grown == 0 ? growth.level(halo: 0) : 0,
                    brightness: 1, viewSize: Self.screen
                )
            }
            #expect(growing(0) == quiet, "\(name): the growth's first frame is not the pre-halo")
            #expect(growing(1) == .resting(on: shape, level: 0, brightness: 1, viewSize: Self.screen), "\(name)")
        }
    }

    /// The halo's pass run on the GPU (`handoffColour`) for `quiet` and
    /// `first` round `shape`, outside it up to the glow's reach: the same.
    private static func expectSameColour(
        round shape: MapHaloShape, _ quiet: MapHaloHandoffUniforms, _ first: MapHaloHandoffUniforms, _ name: String
    ) throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return }
        let kernel = """

        kernel void haloColourTwin(constant HandoffUniforms &h [[buffer(0)]], device const float2 *points [[buffer(1)]],
                                   device float4 *output [[buffer(2)]], uint id [[thread_position_in_grid]]) {
            float4 fromTip; float4 fromDirs; float4 toTip; float4 toDirs;
            handoffTips(h, fromTip, fromDirs, toTip, toDirs);
            output[id] = handoffColour(points[id], h, fromTip, fromDirs, toTip, toDirs);
        }
        """
        var points: [SIMD2<Float>] = []
        for step in 0..<24 {
            let angle = CGFloat(step) * .pi / 12
            let toward = CGPoint(x: shape.centre.x + cos(angle) * 100, y: shape.centre.y + sin(angle) * 100)
            guard let edge = shape.edgePoint(toward: toward) else { continue }
            for out in stride(from: CGFloat(0.5), through: 9.5, by: 1.5) {
                points.append(SIMD2(Float(edge.x + cos(angle) * out), Float(edge.y + sin(angle) * out)))
            }
        }
        func colours(_ uniforms: MapHaloHandoffUniforms) throws -> [SIMD4<Float>] {
            var values = uniforms
            let output = try run(
                kernel, named: "haloColourTwin", device: device, queue: queue, count: points.count, outputIndex: 2
            ) { encoder in
                encoder.setBytes(&values, length: MemoryLayout<MapHaloHandoffUniforms>.stride, index: 0)
                encoder.setBytes(points, length: MemoryLayout<SIMD2<Float>>.stride * points.count, index: 1)
            }
            let bound = output.contents().bindMemory(to: SIMD4<Float>.self, capacity: points.count)
            return (0..<points.count).map { bound[$0] }
        }
        let before = try colours(quiet), after = try colours(first)
        #expect(before.contains { $0.w > 0.05 }, "\(name): the pre-halo shows nothing")
        for (index, colour) in before.enumerated() {
            let delta = colour - after[index]
            let change = [delta.x, delta.y, delta.z, delta.w].map(abs).max() ?? 0
            #expect(change < 0.01, "\(name): the ring jumps by \(change) at \(points[index])")
        }
    }

    /// One compute pass of `kernel` (appended to the faces' library) over
    /// `count` threads, its output (at `outputIndex`) a `float4` each at most.
    private static func run(
        _ kernel: String, named name: String, device: MTLDevice, queue: MTLCommandQueue, count: Int,
        outputIndex: Int, bind: (MTLComputeCommandEncoder) -> Void
    ) throws -> MTLBuffer {
        let library = try device.makeLibrary(source: MapFacesShaders.source + kernel, options: nil)
        let function = try #require(library.makeFunction(name: name))
        let pipeline = try device.makeComputePipelineState(function: function)
        let output = try #require(device.makeBuffer(length: MemoryLayout<SIMD4<Float>>.stride * max(count, 1)))
        let buffer = try #require(queue.makeCommandBuffer())
        let encoder = try #require(buffer.makeComputeCommandEncoder())
        encoder.setComputePipelineState(pipeline)
        bind(encoder)
        encoder.setBuffer(output, offset: 0, index: outputIndex)
        encoder.dispatchThreads(
            MTLSize(width: count, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1)
        )
        encoder.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        return output
    }

    /// From a pre-halo the drop runs the bridge's straight line, where a
    /// plain handoff throws it on a lob; it lands on the target all the same.
    @Test func fromAPreHaloTheDropRunsAlongTheBridge() throws {
        let from = MapFaceSlot(id: "a", centre: CGPoint(x: 100, y: 300), radius: 30, isDot: false, tier: .topFirst)
        let to = MapFaceSlot(id: "b", centre: CGPoint(x: 280, y: 420), radius: 30, isDot: false, tier: .topFirst)
        func farthestOffTheLine(_ preHalo: Double?) -> (off: Double, landed: Bool) {
            guard var handoff = MapHaloHandoff.begin(
                from: ("a", from), to: ("b", to), level: 0, reduceMotion: false, viewSize: Self.screen, now: 10,
                preHalo: preHalo
            ) else { return (.infinity, false) }
            let wayX: CGFloat = 180, wayY: CGFloat = 120, length = hypot(wayX, wayY)
            var off = 0.0, now = 10.0
            while now < 13 {
                now += 1.0 / 120
                let outcome = handoff.step(at: now, leavingSlot: from, targetSlot: to, viewSize: Self.screen)
                let position = handoff.position
                let across = ((position.x - 100) * wayY - (position.y - 300) * wayX) / length
                off = max(off, Double(abs(across)))
                if outcome == .landed("b") { return (off, true) }
            }
            return (off, false)
        }
        let straight = farthestOffTheLine(30 - MapPreHalo.quietInset)
        #expect(straight.landed && straight.off < 0.01, "off the bridge by \(straight.off) pt")
        #expect(farthestOffTheLine(nil).off > 5, "a plain handoff no longer lobs")
    }

    // MARK: - The states

    /// It comes up quiet, moves to a new target where it is — never two —
    /// goes when nothing is aimed, and hands over to the halo once.
    @Test func thePreHaloComesUpQuietMovesOnAndGoes() {
        var preHalo = MapPreHalo()
        preHalo.aim("b")
        #expect(preHalo.inset == MapPreHalo.hiddenInset && preHalo.isMoving)
        for _ in 0..<20 { preHalo.step(elapsed: 1.0 / 60) }
        #expect(abs(preHalo.inset - MapPreHalo.quietInset) < 1e-9 && !preHalo.isMoving)
        preHalo.aim("c")
        #expect(preHalo.id == "c" && abs(preHalo.inset - MapPreHalo.quietInset) < 1e-9, "a new target takes it over")
        preHalo.aim(nil)
        preHalo.step(elapsed: 1.0 / 60)
        #expect(preHalo.id == "c" && preHalo.isShown && preHalo.isMoving, "it fades, not gone at once")
        var released = preHalo
        #expect(released.handOver(to: "b") == nil, "only its own face takes it over")
        #expect(released.handOver(to: "c").map { $0 > MapPreHalo.quietInset } == true)
        #expect(!released.isShown && released.handOver(to: "c") == nil, "taken over once")
        for _ in 0..<20 { preHalo.step(elapsed: 1.0 / 60) }
        #expect(preHalo.id == nil && !preHalo.isShown && !preHalo.isMoving)
    }

    /// The bridge fades in, its dots drift toward the target — still under
    /// Reduce Motion —, the released step's drop erases it as it runs, and
    /// it is gone once it lands.
    @Test func theBridgeDriftsTowardTheTargetAndGoesBehindTheDrop() {
        var bridge = MapAimBridge(), still = MapAimBridge()
        for state in [0, 1] {
            var aimed = state == 0 ? bridge : still
            aimed.aim(.face("b", CGPoint(x: 250, y: 420)))
            for _ in 0..<12 { aimed.step(elapsed: 1.0 / 60, reduceMotion: state == 1) }
            if state == 0 { bridge = aimed } else { still = aimed }
        }
        #expect(bridge.opacity == 1 && bridge.phase > 0 && bridge.isMoving(reduceMotion: false), "it drifts")
        #expect(still.opacity == 1 && still.phase == 0 && !still.isMoving(reduceMotion: true), "Reduce Motion")
        let start = CGPoint(x: 100, y: 300), end = CGPoint(x: 300, y: 300)
        let aimed = bridge.uniforms(start: start, end: end, drop: nil, viewSize: Self.screen, pixelsPerPoint: 3)
        #expect(aimed.dots.w < 0 && aimed.dots.y < aimed.dots.z, "nothing erased; the dots grow toward the target")
        bridge.aim(nil)
        bridge.release(from: "a", to: "b")
        bridge.step(elapsed: 1.0 / 60, reduceMotion: false)
        #expect(bridge.run == MapAimBridge.Run(from: "a", to: "b") && bridge.isShown, "the drop runs along it")
        let running = bridge.uniforms(
            start: start, end: end, drop: CGPoint(x: 160, y: 310), viewSize: Self.screen, pixelsPerPoint: 3
        )
        #expect(abs(running.dots.w - 60) < 1e-4, "erased up to the drop")
        bridge.finish()
        #expect(!bridge.isShown && bridge.end == nil)
    }

    /// The bridge's dots build into the faces' pipeline cache.
    @Test func theBridgesPipelineBuilds() throws {
        #expect(MemoryLayout<MapAimBridgeUniforms>.stride == 64)
        #expect(MapFacesShaders.library.contains("struct BridgeUniforms { float4 ends; float4 view; float4 dots;"))
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let key = MapFacesShaderCache.Key(color: .bgra8Unorm, depth: .invalid, samples: 1)
        #expect(MapFacesShaderCache.shared.pipeline(device: device, key: key, program: .bridge) != nil)
    }
}
