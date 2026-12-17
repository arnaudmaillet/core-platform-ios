import CoreGraphics
import Metal
import Testing
@testable import Maps

/// The heard face's halo travelling to the next one (#2769): when it
/// travels and when it comes up in place, the drop of light it becomes on
/// the way, how it turns to a new face and fades out when its face leaves,
/// and the shader that draws it.
struct MapHaloHandoffTests {
    private static let screen = CGSize(width: 400, height: 800)
    private static let frame = 1.0 / 120

    private static func slot(_ id: String, _ x: Double, _ y: Double, radius: Double = 30, corner: Double? = nil,
                             dot: Bool = false) -> MapFaceSlot {
        MapFaceSlot(id: id, centre: CGPoint(x: x, y: y), radius: radius, isDot: dot, tier: .topFirst, corner: corner)
    }

    private static func begin(_ from: MapFaceSlot?, _ to: MapFaceSlot?, reduceMotion: Bool = false) -> MapHaloHandoff? {
        MapHaloHandoff.begin(
            from: ("a", from), to: ("b", to), level: 0.6, reduceMotion: reduceMotion, viewSize: screen, now: 10
        )
    }

    /// One moment of a run: the drop, and what its step came to.
    private struct Moment {
        let handoff: MapHaloHandoff
        let outcome: MapHaloHandoff.Outcome
    }

    /// Steps `handoff` at 120 Hz from `start` for `seconds`, the faces
    /// `slots` gives (by id; nil: gone), until it lands or fades out.
    private static func run(
        _ handoff: inout MapHaloHandoff, from start: Double = 10, for seconds: Double = 3,
        slots: (String) -> MapFaceSlot?
    ) -> [Moment] {
        var moments: [Moment] = []
        var now = start
        while now < start + seconds {
            now += frame
            let outcome = handoff.step(
                at: now, leavingSlot: slots(handoff.leaving.id), targetSlot: handoff.to.flatMap(slots),
                viewSize: screen
            )
            moments.append(Moment(handoff: handoff, outcome: outcome))
            if case .draw = outcome { continue }
            break
        }
        return moments
    }

    // MARK: - When it travels

    /// Two faces on the screen, a walk apart: the halo travels, carrying
    /// the old halo's pulse, and heads for the new face.
    @Test func twoFacesOnScreenHandTheHaloOver() throws {
        let handoff = try #require(Self.begin(Self.slot("a", 100, 300), Self.slot("b", 250, 420)))
        #expect(handoff.to == "b" && handoff.leaving.id == "a" && handoff.fromLevel == 0.6)
        #expect(handoff.isHeading(to: "b") && !handoff.isHeading(to: "a") && !handoff.isHeading(to: nil))
    }

    /// In place instead: Reduce Motion, a face missing or off the screen,
    /// the old one a dot, the two too far apart or one on the other.
    /// The face it leaves stays lifted over the others (#2814) till the
    /// drop has cleared its outline — then for good, before it lands.
    @Test func itClearsTheFaceItLeavesOnceAndBeforeLanding() throws {
        var handoff = try #require(Self.begin(Self.slot("a", 100, 300), Self.slot("b", 260, 520)))
        #expect(!handoff.hasClearedLeaving, "cleared at the take-off")
        let slots = ["a": Self.slot("a", 100, 300), "b": Self.slot("b", 260, 520)]
        let moments = Self.run(&handoff) { slots[$0] }
        let cleared = try #require(moments.firstIndex { $0.handoff.hasClearedLeaving })
        #expect(moments[cleared...].allSatisfy { $0.handoff.hasClearedLeaving }, "it went back under")
        #expect(cleared < moments.count - 1, "it cleared only at the landing")
    }

    @Test func otherwiseTheHaloComesUpInPlace() {
        let a = Self.slot("a", 100, 300), b = Self.slot("b", 250, 420)
        #expect(Self.begin(a, b, reduceMotion: true) == nil)
        #expect(Self.begin(nil, b) == nil && Self.begin(a, nil) == nil)
        #expect(Self.begin(Self.slot("a", -40, 300), b) == nil, "the old face was off the screen")
        #expect(Self.begin(Self.slot("a", 100, 300, dot: true), b) == nil)
        // The diagonal is 894 pt: 0.6 of it is 537.
        #expect(Self.begin(Self.slot("a", 20, 20), Self.slot("b", 380, 700)) == nil, "771 pt is too far")
        #expect(Self.begin(Self.slot("a", 20, 20), Self.slot("b", 300, 400)) != nil, "472 pt travels")
        #expect(Self.begin(a, Self.slot("b", 100.5, 300)) == nil, "on top of each other")
    }

    // MARK: - The way there

    /// It leaves as the old face's halo and lands on the new face in well
    /// under a second, never past it, and lands there as the new face's
    /// halo: its size, bright, its pulse at rest.
    @Test func itLandsOnTheNewFaceNeverPastIt() throws {
        let a = Self.slot("a", 100, 300), b = Self.slot("b", 250, 420)
        var handoff = try #require(Self.begin(a, b))
        let moments = Self.run(&handoff) { ["a": a, "b": b][$0] }
        #expect(moments.last?.outcome == .landed("b"))
        let took = Double(moments.count) * Self.frame
        #expect(took > 0.4 && took < 1, "it took \(took) s")
        // Along the way from a to b, it never runs past b.
        let way = CGVector(dx: 150, dy: 120), length = hypot(150.0, 120.0)
        let farthest = moments.map {
            (($0.handoff.position.x - 100) * way.dx + ($0.handoff.position.y - 300) * way.dy) / length
        }.max() ?? 0
        #expect(farthest <= length + 0.5, "it ran \(farthest - length) pt past the new face")
        let last = try #require(moments.dropLast().last?.handoff)
        #expect(abs(last.radius - 30) < 1 && last.brightness > 0.95 && last.level < 0.05)
    }

    /// On its way it runs the straight line to its face (#2951), gathers to a spark, dims
    /// to about half, trails a tail behind it as long as its speed, and
    /// blooms a touch as it lands; the old face's shape sinks as it pulls
    /// out, the new one's rises only as it lands.
    @Test func onItsWayItGathersDimsTrailsAndBlooms() throws {
        let a = Self.slot("a", 100, 300), b = Self.slot("b", 250, 420)
        var handoff = try #require(Self.begin(a, b))
        let moments = Self.run(&handoff) { ["a": a, "b": b][$0] }.map(\.handoff)
        let radii = moments.map(\.radius)
        #expect((radii.min() ?? 0) < 30 * 0.35, "it gathered only to \(radii.min() ?? 0)")
        #expect((radii.max() ?? 0) > 30 * 1.03 && (radii.max() ?? 99) < 30 * 1.2, "the bloom: \(radii.max() ?? 0)")
        let dimmest = moments.map(\.brightness).min() ?? 1
        #expect(dimmest > 0.5 && dimmest < 0.7, "dimmest \(dimmest)")
        // Straight (#2951): never off the line from a to b, never back.
        let offLine = moments.map { m -> Double in
            abs((m.position.x - 100) * 120 - (m.position.y - 300) * 150) / (150 * 150 + 120 * 120).squareRoot()
        }.max() ?? 99
        #expect(offLine < 0.01, "off the straight line by \(offLine) pt")
        let fastest = try #require(moments.max { $0.speed < $1.speed })
        let tail = fastest.uniforms(at: fastest.time, viewSize: Self.screen).tail
        #expect(tail.z > 10 && Double(tail.z) <= 30 * MapHaloHandoff.longestTail && Double(tail.w) < fastest.radius)
        #expect(Double(tail.x) * fastest.velocity.dx + Double(tail.y) * fastest.velocity.dy < 0, "the tail led")
        // The shapes: the old one gone early, the new one risen only late.
        let early = try #require(moments.first { $0.time - 10 >= MapHaloHandoff.departTime })
        #expect(early.leavingRadius(at: early.time) == MapHaloHandoff.gone && early.arrivingRadius < 0)
        #expect((moments.last?.arrivingRadius ?? 0) > 29)
    }

    // MARK: - Interrupted

    /// A new face mid-flight: it bends its way there from where it is, at
    /// the speed it had — no jump — and lands on the new face; the face it
    /// headed for wears nothing of it.
    @Test func aNewFaceMidFlightTurnsItThere() throws {
        let a = Self.slot("a", 100, 300), b = Self.slot("b", 250, 420), c = Self.slot("c", 120, 520)
        let slots = { (id: String) in ["a": a, "b": b, "c": c][id] }
        var handoff = try #require(Self.begin(a, b))
        let before = Self.run(&handoff, for: 0.12, slots: slots)
        let then = try #require(before.last?.handoff)
        let turned = handoff.retarget(to: "c", slot: c, viewSize: Self.screen, now: then.time)
        #expect(turned)
        #expect(handoff.isHeading(to: "c") && !handoff.isHeading(to: "b"))
        #expect(handoff.position == then.position && handoff.velocity == then.velocity, "it jumped")
        let after = Self.run(&handoff, from: then.time, slots: slots)
        #expect(after.last?.outcome == .landed("c"))
        // No jump frame to frame: never more than its speed allows.
        var last = then
        for moment in after.dropLast() {
            let moved = hypot(moment.handoff.position.x - last.position.x, moment.handoff.position.y - last.position.y)
            #expect(moved < 40, "it jumped \(moved) pt")
            #expect(abs(moment.handoff.radius - last.radius) < 5, "its size jumped")
            last = moment.handoff
        }
    }

    /// Nearly settled on its face, a new face makes it lift off again: the
    /// shape it was rising into becomes the one it leaves, and sinks.
    @Test func nearlySettledItLiftsOffAgain() throws {
        let a = Self.slot("a", 100, 300), b = Self.slot("b", 250, 420), c = Self.slot("c", 120, 520)
        let slots = { (id: String) in ["a": a, "b": b, "c": c][id] }
        var handoff = try #require(Self.begin(a, b))
        let then = try #require(Self.run(&handoff, for: 0.4, slots: slots).last?.handoff)
        #expect(then.arrivingRadius > 0, "b's shape had not risen")
        let turned = handoff.retarget(to: "c", slot: c, viewSize: Self.screen, now: then.time)
        #expect(turned)
        #expect(handoff.leaving.id == "b" && abs(handoff.leavingRadius(at: then.time) - then.arrivingRadius) < 1e-9)
        #expect(handoff.progress <= MapHaloHandoff.relaunch + 1e-9, "it would arrive at once")
        let landing = Self.run(&handoff, from: then.time, slots: slots)
        #expect(landing.last?.outcome == .landed("c"))
    }

    /// A face it cannot reach — off the screen, too far — is no new target:
    /// the caller fades it out.
    @Test func aFaceOutOfReachIsNoNewTarget() throws {
        var handoff = try #require(Self.begin(Self.slot("a", 100, 300), Self.slot("b", 250, 420)))
        let offScreen = handoff.retarget(to: "c", slot: Self.slot("c", 500, 300), viewSize: Self.screen, now: 10.1)
        let missing = handoff.retarget(to: "c", slot: nil, viewSize: Self.screen, now: 10.1)
        #expect(!offScreen && !missing)
        #expect(handoff.isHeading(to: "b"))
    }

    /// Its face gone mid-flight: it glides on, slowing, and fades out within
    /// a moment; nothing lands.
    @Test func itsFaceGoneItFadesOut() throws {
        let a = Self.slot("a", 100, 300), b = Self.slot("b", 250, 420)
        var handoff = try #require(Self.begin(a, b))
        let then = try #require(Self.run(&handoff, for: 0.15) { ["a": a, "b": b][$0] }.last?.handoff)
        let after = Self.run(&handoff, from: then.time) { $0 == "a" ? a : nil }
        #expect(after.last?.outcome == .vanished)
        #expect(Double(after.count) * Self.frame < 0.5, "it took \(Double(after.count) * Self.frame) s to go")
        #expect(!handoff.isHeading(to: "b") && handoff.to == nil)
        let speeds = after.map(\.handoff.speed)
        #expect(zip(speeds, speeds.dropFirst()).allSatisfy { $0 >= $1 }, "it sped up fading")
        // Asked outright (no face heard any more): the same.
        var asked = try #require(Self.begin(a, b))
        asked.fade(at: 10.05)
        let gone = Self.run(&asked, from: 10.05) { ["a": a, "b": b][$0] }
        #expect(gone.last?.outcome == .vanished)
        let fadingTurned = asked.retarget(to: "b", slot: b, viewSize: Self.screen, now: 10.1)
        #expect(!fadingTurned, "a fading drop turned")
    }

    /// The whole map dragged under it: it rides with the faces — its way
    /// between them exactly the way it takes on a still map, shifted by the
    /// drag, never lagging behind.
    @Test func aDraggedMapCarriesItWithTheFaces() throws {
        let a = Self.slot("a", 100, 300), b = Self.slot("b", 250, 420)
        var still = try #require(Self.begin(a, b))
        let stillWay = Self.run(&still) { ["a": a, "b": b][$0] }
        var dragged = try #require(Self.begin(a, b))
        var step = 0.0
        var shifts: [String: Int] = [:]
        let draggedWay = Self.run(&dragged) { id in
            // Each face asked once a frame: both shifted 1.5 pt a frame.
            let frame = shifts[id, default: 0] + 1
            shifts[id] = frame
            let shift = 1.5 * Double(frame)
            step = max(step, shift)
            let face = id == "a" ? a : b
            return Self.slot(id, face.centre.x + shift, face.centre.y - shift / 2)
        }
        #expect(draggedWay.count == stillWay.count, "the drag changed its timing")
        for (index, (calm, moved)) in zip(stillWay, draggedWay).enumerated() {
            let shift = 1.5 * Double(index + 1)
            let offX = moved.handoff.position.x - shift - calm.handoff.position.x
            let offY = moved.handoff.position.y + shift / 2 - calm.handoff.position.y
            #expect(hypot(offX, offY) < 0.01, "frame \(index): it lagged \(hypot(offX, offY)) pt behind the faces")
        }
        #expect(step > 0)
    }

    /// Its face alone moving (making room in the three): it rides with it
    /// and lands where the face is, not where it was.
    @Test func itLandsWhereItsFaceIsNow() throws {
        let a = Self.slot("a", 100, 300)
        var handoff = try #require(Self.begin(a, Self.slot("b", 250, 420)))
        var x = 250.0
        let moments = Self.run(&handoff) { id in
            guard id == "b" else { return a }
            x = min(x + 0.5, 300)
            return Self.slot("b", x, 420)
        }
        #expect(moments.last?.outcome == .landed("b"))
        let last = try #require(moments.last?.handoff)
        #expect(x > 260, "the face never moved")
        #expect(abs(last.position.x - x) < 1 && abs(last.position.y - 420) < 1, "it landed off its face")
    }

    // MARK: - Its look

    /// Bright at either face, dimmest halfway along — never under 55 %.
    @Test func itDimsMidwayAndBrightensAsItLands() {
        #expect(MapHaloHandoff.brightness(at: 0) == 1 && abs(MapHaloHandoff.brightness(at: 1) - 1) < 1e-9)
        #expect(abs(MapHaloHandoff.brightness(at: 0.5) - 0.55) < 1e-9)
        let way = stride(from: 0.0, through: 1, by: 0.01).map(MapHaloHandoff.brightness)
        #expect(way.allSatisfy { $0 >= 0.55 - 1e-9 && $0 <= 1 })
    }

    /// The shader's numbers at the start: the drop on the old face at its
    /// size, the old shape whole, the new one not risen, no tail yet, the
    /// old pulse; the quad round both faces.
    @Test func itsNumbersStartOnTheOldFace() throws {
        let handoff = try #require(Self.begin(Self.slot("a", 100, 300), Self.slot("b", 250, 420)))
        let start = handoff.uniforms(at: 10, viewSize: Self.screen)
        #expect(start.head.x == 100 && start.head.y == 300 && start.head.z == 30 && start.head.w > 0)
        #expect(start.from == SIMD4(100, 300, 30, 1) && start.to.x == 250 && start.to.z < 0)
        #expect(start.view == SIMD4(400, 800, 1, 0.6))
        for point in [SIMD2<Float>(100, 300), SIMD2<Float>(250, 420)] {
            #expect(point.x > start.bounds.x && point.x < start.bounds.z)
            #expect(point.y > start.bounds.y && point.y < start.bounds.w)
        }
    }

    // MARK: - The landing

    /// ⚠️ ONE HALO (#2792, the owner on the device 2026-12-08: the landing
    /// still jumped). The drop's last frame IS the halo at rest on its face:
    /// head on the face at its size, melted by the face's reach, the face's
    /// shape whole, its pulse at rest and its brightness full — nothing
    /// changes as the pass goes from travelling to resting.
    @Test func theLandingIsTheRestingHalo() throws {
        let to = Self.slot("b", 250, 420, radius: 24)
        var handoff = try #require(Self.begin(Self.slot("a", 100, 300), to))
        let moments = Self.run(&handoff) { $0 == "a" ? Self.slot("a", 100, 300) : to }
        #expect(moments.last?.outcome == .landed("b"))
        guard moments.count >= 2, case .draw(let last) = moments[moments.count - 2].outcome else {
            Issue.record("no frame before the landing")
            return
        }
        let rest = MapHaloHandoffUniforms.resting(on: MapHaloShape(to), level: 0, brightness: 1, viewSize: Self.screen)
        #expect(abs(last.head.x - rest.head.x) < 1 && abs(last.head.y - rest.head.y) < 1)
        #expect(abs(last.head.z - rest.head.z) < 0.6, "the drop's head changes size as it lands")
        #expect(abs(last.head.w - rest.head.w) < 0.05, "the melt changes as it lands")
        #expect(abs(last.to.z - rest.to.z) < 0.05 && last.to.w == rest.to.w)
        #expect(last.view.w < 0.02, "the pulse jumps as it lands")
        #expect(abs(last.view.z - rest.view.z) < 0.02, "the brightness jumps as it lands")
    }

    // MARK: - The shader

    /// Its pipeline builds from the faces' library, and its numbers are the
    /// MSL struct's sixteen `float4`s (the mark's cut's two since #2792, the
    /// faces' shapes since #2785, the wave since #2952, the aim's halo
    /// bridge's six since #2982's hourglass).
    @Test func itsPipelineBuilds() throws {
        #expect(MemoryLayout<MapHaloHandoffUniforms>.stride == 256)
        let fields = "float4 cuts; float4 outlines;\n    float4 aspects; float4 wave;"
        let bridge = " float4 axis; float4 near; float4 far; float4 melts; float4 joint;\n    float4 link;\n};"
        #expect(MapFacesShaders.source.contains(fields + bridge))
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let library = try device.makeLibrary(source: MapFacesShaders.source, options: nil)
        #expect(library.makeFunction(name: MapFacesShaders.handoffVertexName) != nil)
        #expect(library.makeFunction(name: MapFacesShaders.handoffFragmentName) != nil)
        let key = MapFacesShaderCache.Key(color: .bgra8Unorm, depth: .invalid, samples: 1)
        #expect(MapFacesShaderCache.shared.pipeline(device: device, key: key, program: .handoff) != nil)
    }
}
