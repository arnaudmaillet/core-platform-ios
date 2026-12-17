import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// The aim's halo bridge (#2982, the owner's design 2026-12-17): a liquid
/// neck between the two outlines' nearest points, wide at each face and
/// thin at its waist, that forms on its own as the target locks, retracts
/// for another target or a cancel, fades under Reduce Motion, and hands
/// itself to the halo's drop on a commit. Stepped frame by frame, never by
/// a clock: each wait is a budget of frames on the bridge's own state.
struct MapHaloBridgeTests {
    static let tuning = MapAimCueTuning.standard
    static let frame = 1.0 / 60

    static func circle(_ x: CGFloat, _ y: CGFloat, radius: Double) -> MapHaloShape {
        MapHaloShape(centre: CGPoint(x: x, y: y), outlineRadius: radius, visibleRadius: radius, corner: 1, cuts: false)
    }

    static func distance(_ lhs: CGPoint, _ rhs: CGPoint) -> Double {
        Double(hypot(lhs.x - rhs.x, lhs.y - rhs.y))
    }

    // MARK: - Its axis

    /// Between two circles, on the line between their centres: from the
    /// heard face's edge to the target's — on a diagonal too.
    @Test func itsEndsAreTheTwoOutlinesNearestPoints() throws {
        let heard = Self.circle(0, 0, radius: 50)
        let east = try #require(MapHaloBridge.ends(from: heard, to: Self.circle(200, 0, radius: 30)))
        #expect(Self.distance(east.start, CGPoint(x: 50, y: 0)) < 0.1, "\(east.start)")
        #expect(Self.distance(east.end, CGPoint(x: 170, y: 0)) < 0.1, "\(east.end)")
        let diagonal = try #require(MapHaloBridge.ends(from: heard, to: Self.circle(150, 150, radius: 30)))
        let unit = 0.5.squareRoot()
        #expect(Self.distance(diagonal.start, CGPoint(x: 50 * unit, y: 50 * unit)) < 0.2, "\(diagonal.start)")
        #expect(Self.distance(diagonal.end, CGPoint(x: 150 - 30 * unit, y: 150 - 30 * unit)) < 0.2, "\(diagonal.end)")
        #expect(MapHaloBridge.ends(from: heard, to: Self.circle(60, 0, radius: 30)) == nil, "overlapping: none")
    }

    /// A wide tile beside a round face: not on the line between their
    /// centres, but where the two outlines come nearest — the shortest gap
    /// between them, each end on its outline.
    @Test func offTheLineBetweenTheCentresItFindsTheShortestGap() throws {
        let tile = MapHaloShape(
            centre: .zero, outlineRadius: 40, visibleRadius: 40, corner: 0.3, cuts: false, aspect: 4
        )
        let target = Self.circle(120, 70, radius: 20)
        let ends = try #require(MapHaloBridge.ends(from: tile, to: target))
        #expect(abs(tile.edgeDistance(to: ends.start)) < 0.05 && abs(target.edgeDistance(to: ends.end)) < 0.05)
        // The shortest gap, sampled round both outlines.
        var shortest = Double.infinity
        for step in 0..<720 {
            let angle = Double(step) * Double.pi / 360
            let far = CGPoint(x: 1_000 * cos(angle), y: 1_000 * sin(angle))
            guard let edge = tile.edgePoint(toward: far) else { continue }
            shortest = min(shortest, target.edgeDistance(to: edge))
        }
        // Within a point and a half: the outline's field is a distance only
        // near it on a squircle, and its nearest points are stepped down it.
        #expect(abs(Self.distance(ends.start, ends.end) - shortest) < 1.5, "\(ends) vs \(shortest)")
        let way = atan2(Double(ends.end.y - ends.start.y), Double(ends.end.x - ends.start.x))
        #expect(abs(way - atan2(70.0, 120.0)) > 5 * Double.pi / 180, "not along the centres' line: \(ends)")
    }

    /// Toward an off-screen target's edge thumbnail: from the heard face's
    /// edge nearest it to its point; none when the point lies inside.
    @Test func towardAnEdgeThumbnailItRunsToItsPoint() throws {
        let heard = Self.circle(0, 0, radius: 50)
        let ends = try #require(MapHaloBridge.ends(from: heard, toward: CGPoint(x: 0, y: -300)))
        #expect(Self.distance(ends.start, CGPoint(x: 0, y: -50)) < 0.1 && ends.end == CGPoint(x: 0, y: -300))
        #expect(MapHaloBridge.ends(from: heard, toward: CGPoint(x: 10, y: 10)) == nil)
    }

    // MARK: - Its shape

    /// A root is 35 % of its face's side across the bridge, at most 24 pt:
    /// a circle's whatever the way; a wide tile's narrow along it, wide
    /// across it.
    @Test func aRootIsAShareOfTheFacesSideAcrossCapped() {
        let tuning = Self.tuning
        let diagonal = 0.5.squareRoot()
        for (wayX, wayY) in [(1.0, 0.0), (diagonal, diagonal)] {
            let root = MapHaloBridge.rootRadius(Self.circle(0, 0, radius: 50), wayX: wayX, wayY: wayY, tuning: tuning)
            #expect(abs(root - 17.5) < 1e-9, "\(wayX), \(wayY): \(root)")
        }
        #expect(MapHaloBridge.rootRadius(Self.circle(0, 0, radius: 100), wayX: 1, wayY: 0, tuning: tuning) == 24)
        let tile = MapHaloShape(centre: .zero, outlineRadius: 40, visibleRadius: 40, corner: 0, cuts: false, aspect: 4)
        let along = MapHaloBridge.rootRadius(tile, wayX: 1, wayY: 0, tuning: tuning)
        #expect(abs(along - 7) < 1e-9, "along: its 20 pt half: \(along)")
        #expect(MapHaloBridge.rootRadius(tile, wayX: 0, wayY: 1, tuning: tuning) == 24, "across: capped")
    }

    /// The neck between a 50 pt and a 30 pt circle, `gap` apart, formed.
    static func neck(gap: Double, form: MapHaloBridge.Form = .init(extend: 1, join: 1)) -> MapHaloBridge.Neck? {
        let heard = circle(0, 0, radius: 50), target = circle(CGFloat(80 + gap), 0, radius: 30)
        return MapHaloBridge.neck(
            start: CGPoint(x: 50, y: 0), end: CGPoint(x: 50 + gap, y: 0), heard: heard, target: target, form: form,
            head: nil, tuning: tuning
        )
    }

    /// Its waist: 60 % of the smaller root (10.5 pt here), thinner the
    /// longer the gap, never under 3 pt — and nearer the narrower root.
    @Test func itsWaistThinsWithTheGapNeverUnderItsFloorNearerTheNarrowerRoot() throws {
        let short = try #require(Self.neck(gap: 20))
        #expect(abs(short.near.w - 0.6 * 10.5 * 40 / 60) < 1e-6, "the waist: \(short.near)")
        #expect(abs(short.near.z - 20 * 17.5 / 28) < 1e-6, "nearer the target's narrower root: \(short.near)")
        #expect(short.far.x == 20 && short.far.w == 1, "joined, to the target's edge")
        let long = try #require(Self.neck(gap: 200))
        #expect(long.near.w == Self.tuning.waistMin, "the floor: \(long.near)")
        #expect(short.near.y > 0 && short.far.y > 0, "both flanks curve")
    }

    /// Reaching across, not joined yet: its round tip short of the target,
    /// nothing flared into it.
    @Test func reachingAcrossItsTipStopsShortOfTheTarget() throws {
        let reaching = try #require(Self.neck(gap: 40, form: .init(extend: 0.5)))
        #expect(reaching.far.w == 0 && reaching.far.y == 0)
        #expect(reaching.far.x < 40, "its tip: \(reaching.far)")
        #expect(Self.neck(gap: 40, form: .init()) == nil, "unformed: nothing shows")
    }

    // MARK: - Its forming

    /// The form over its 0.3 s, eased out: the drop reaches across till
    /// `joinAt` of the way (60 %), then joins, its waist swelling at the
    /// join's middle and settling; monotonic; to an edge thumbnail it only
    /// reaches.
    @Test func itFormsInOneMotionReachingThenJoining() {
        let tuning = Self.tuning
        var last = MapHaloBridge.Form()
        var swell = 0.0
        for step in 0...100 {
            let form = MapHaloBridge.Form.at(Double(step) / 100, swelling: 1, toEdge: false, tuning: tuning)
            #expect(form.extend >= last.extend && form.join >= last.join, "at \(step) %")
            swell = max(swell, form.swell)
            last = form
        }
        #expect(last.extend == 1 && last.join == 1 && abs(last.swell) < 1e-9, "formed: \(last)")
        #expect(abs(swell - tuning.joinSwell) < 0.01, "the overshoot: \(swell)")
        // Eased out, `joinAt` of the way is reached at 1 − √0.4 of the time.
        let joins = 1 - (1 - tuning.joinAt).squareRoot()
        let before = MapHaloBridge.Form.at(joins - 0.01, swelling: 1, toEdge: false, tuning: tuning)
        let after = MapHaloBridge.Form.at(joins + 0.01, swelling: 1, toEdge: false, tuning: tuning)
        #expect(before.join == 0 && before.extend < 1 && after.join > 0 && after.extend == 1)
        #expect(MapHaloBridge.Form.at(0.8, swelling: 0, toEdge: false, tuning: tuning).swell == 0, "no swell left")
        let edge = MapHaloBridge.Form.at(0.5, swelling: 1, toEdge: true, tuning: tuning)
        #expect(edge.join == 0 && edge.swell == 0 && abs(edge.extend - 0.75) < 1e-9)
    }

    /// Steps `bridge` a frame at a time till `done`, within `budget` frames:
    /// the frames it took, nil when it never came.
    static func frames(
        _ bridge: inout MapHaloBridge, reduceMotion: Bool = false, dropHeading: Bool = false, budget: Int = 120,
        until done: (MapHaloBridge) -> Bool
    ) -> Int? {
        for count in 1...budget {
            bridge.step(elapsed: frame, dropHeading: dropHeading, reduceMotion: reduceMotion, tuning: tuning)
            if done(bridge) { return count }
        }
        return nil
    }

    /// The lock: it forms by itself in about 0.3 s, wherever the finger is;
    /// another target: it retracts first (0.12 s), then forms toward it; a
    /// cancel: it retracts (0.15 s) and is gone.
    @Test func itFormsAtTheLockRetractsForAnotherTargetAndOnACancel() throws {
        var bridge = MapHaloBridge()
        bridge.aim(.face("t"))
        #expect(!bridge.isShown, "nothing before the first frame")
        let formed = try #require(Self.frames(&bridge) { $0.formed == 1 })
        #expect((17...19).contains(formed), "\(formed) frames")
        #expect(bridge.isShown && !bridge.isMoving && bridge.end == .face("t"))
        bridge.aim(.face("u"))
        _ = Self.frames(&bridge, budget: 1) { _ in true }
        #expect(bridge.end == .face("t") && bridge.formed < 1, "the old one retracts first")
        let switched = try #require(Self.frames(&bridge) { $0.end == .face("u") })
        #expect(switched <= 8, "\(switched) frames")
        _ = try #require(Self.frames(&bridge) { $0.formed == 1 })
        bridge.aim(nil)
        let gone = try #require(Self.frames(&bridge) { $0.end == nil })
        #expect((9...10).contains(gone), "\(gone) frames")
        #expect(!bridge.isShown && !bridge.isMoving)
    }

    /// Reduce Motion: formed at once, fading in; on a cancel it fades out,
    /// never retracting.
    @Test func underReduceMotionItFadesInFormedAndFadesOut() throws {
        var bridge = MapHaloBridge()
        bridge.aim(.face("t"))
        _ = Self.frames(&bridge, reduceMotion: true, budget: 1) { _ in true }
        #expect(bridge.formed == 1 && bridge.strength > 0 && bridge.strength < 1)
        _ = try #require(Self.frames(&bridge, reduceMotion: true) { $0.strength == 1 })
        bridge.aim(nil)
        _ = Self.frames(&bridge, reduceMotion: true, budget: 1) { _ in true }
        #expect(bridge.formed == 1 && bridge.strength < 1, "fading, not retracting")
        _ = try #require(Self.frames(&bridge, reduceMotion: true) { $0.end == nil })
    }

    /// A commit hands it to the halo's drop: held while the drop heads for
    /// the target, gone once it has landed. With no drop it goes as on a
    /// cancel once the step had its grace.
    @Test func aCommitHandsItToTheHalosDrop() throws {
        var bridge = MapHaloBridge()
        bridge.aim(.face("t"))
        _ = try #require(Self.frames(&bridge) { $0.formed == 1 })
        bridge.release(from: "h", commits: true)
        #expect(bridge.run == MapHaloBridge.Run(from: "h", to: "t"))
        _ = Self.frames(&bridge, dropHeading: true, budget: 30) { _ in false }
        #expect(bridge.end == .face("t") && bridge.isShown, "held while the drop runs along it")
        _ = Self.frames(&bridge, budget: 1) { _ in true }
        #expect(bridge.end == nil && bridge.run == nil, "the drop landed: gone")
        var undropped = MapHaloBridge()
        undropped.aim(.face("t"))
        _ = try #require(Self.frames(&undropped) { $0.formed == 1 })
        undropped.release(from: "h", commits: true)
        _ = Self.frames(&undropped, budget: 5) { _ in false }
        #expect(undropped.formed == 1, "the step's grace")
        _ = try #require(Self.frames(&undropped) { $0.end == nil })
        // Released while it still turned to another target: no run.
        var turning = MapHaloBridge()
        turning.aim(.face("t"))
        _ = try #require(Self.frames(&turning) { $0.formed == 1 })
        turning.aim(.face("u"))
        turning.release(from: "h", commits: true)
        #expect(turning.run == nil)
    }
}
