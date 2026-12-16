import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// The corridor on the faces' drawn frames (#2982): where the band meets a
/// frame, the frame counting rather than its centre, dense layouts, and the
/// live geometry of the scrub — the aim reads the faces as they are drawn,
/// not where they were laid.
@MainActor
struct MapSnappedCorridorFrameTests {
    private typealias Host = MapSnappedCorridorTests.Host
    private static let origin = CGPoint(x: 200, y: 300)
    private static let down = CGVector(dx: 0, dy: 1)

    /// A face laid at `laid`, drawn as a rounded square of half side `half`
    /// (a circle by default) centred on `drawn` (default: where it was laid).
    private static func face(
        _ id: String, laid: CGPoint, drawn: CGPoint? = nil, half: CGFloat = 24, corner: CGFloat? = nil
    ) -> MapSnappedPick.Candidate {
        var candidate = MapSnappedPick.Candidate(id: id, centre: laid)
        candidate.drawn = MapSnappedPick.Frame(
            centre: drawn ?? laid, halves: CGSize(width: half, height: half), corner: corner ?? half
        )
        return candidate
    }

    private static var focus: MapSnappedPick.Candidate {
        face("o", laid: origin, half: 60, corner: 16)
    }

    // MARK: - The band

    /// The band meets a circle where the way comes within its radius plus
    /// the half width; a rounded square at its flat side or its corner's
    /// curve; nothing behind; at once when it starts on it.
    @Test func theBandMeetsAFrameWhereTheWayComesWithinItsHalfWidth() throws {
        let way = CGVector(dx: 0, dy: 1), start = CGPoint.zero
        let circle = MapSnappedPick.Frame(
            centre: CGPoint(x: 30, y: 100), halves: CGSize(width: 10, height: 10), corner: 10
        )
        // Within 34 pt of (30, 100): x = 0 at y = 100 − √(34² − 30²) = 84.
        let met = try #require(MapSnappedCorridor.entry(of: circle, from: start, way: way, halfWidth: 24))
        #expect(abs(met - (100 - (34.0 * 34 - 900).squareRoot())) < 1e-9)
        #expect(MapSnappedCorridor.entry(of: circle, from: start, way: way, halfWidth: 19) == nil, "39 pt aside")
        // A square (no corner): its near side, 24 pt early.
        let square = MapSnappedPick.Frame(
            centre: CGPoint(x: 0, y: 100), halves: CGSize(width: 20, height: 30), corner: 0
        )
        #expect(MapSnappedCorridor.entry(of: square, from: start, way: way, halfWidth: 24) == 46)
        // A rounded square beside the way: met on its corner's curve, the
        // disc of 10 + 24 pt round its core's corner (30, 90).
        let rounded = MapSnappedPick.Frame(
            centre: CGPoint(x: 40, y: 100), halves: CGSize(width: 20, height: 20), corner: 10
        )
        let curve = try #require(MapSnappedCorridor.entry(of: rounded, from: start, way: way, halfWidth: 24))
        #expect(abs(curve - (90 - (34.0 * 34 - 30 * 30).squareRoot())) < 1e-9)
        #expect(MapSnappedCorridor.entry(of: square, from: start, way: CGVector(dx: 0, dy: -1), halfWidth: 24) == nil,
                "behind")
        #expect(MapSnappedCorridor.entry(of: square, from: CGPoint(x: 10, y: 90), way: way, halfWidth: 24) == 0)
        #expect(MapSnappedCorridor.entry(of: square, from: start, way: .zero, halfWidth: 24) == nil)
    }

    /// A large face whose frame lies across the way wins over a small one
    /// straight ahead behind it, though its centre is 25° off: the frame
    /// counts, not the centre.
    @Test func aLargeFaceAcrossTheWayCountsByItsFrame() {
        let large = Self.face("large", laid: CGPoint(x: 260, y: 430), half: 44)
        let small = Self.face("small", laid: CGPoint(x: 200, y: 560), half: 12)
        let first = MapSnappedNavigator.next(
            from: Self.origin, direction: Self.down, onScreen: [Self.focus, small, large], offScreen: { [] },
            reach: 1_200, excluding: "o", seen: [], tuning: .standard
        )
        #expect(first?.id == "large")
    }

    /// Faces of every size scattered round the focus: in every direction of
    /// a turn, the face picked is the first the band meets among the faces
    /// within ±45°; none is picked past another the band meets before it.
    @Test func inADensePatchNoFaceIsPickedPastAnotherOnTheWay() throws {
        var generator = SeededGenerator(seed: 2982)
        let patch = (0..<40).map { index -> MapSnappedPick.Candidate in
            let distance = CGFloat.random(in: 70...380, using: &generator)
            let angle = CGFloat.random(in: 0...(2 * .pi), using: &generator)
            let half = [12, 16, 24, 30, 44].randomElement(using: &generator) ?? 24
            return Self.face("f\(index)", laid: CGPoint(x: 200 + distance * sin(angle), y: 300 + distance * cos(angle)),
                             half: CGFloat(half), corner: CGFloat(half) * 0.6)
        }
        let tuning = MapSnappedNavTuning.standard
        var picks: Set<String> = []
        for degrees in stride(from: 0.0, to: 360, by: 3) {
            let radians = degrees * .pi / 180
            let way = CGVector(dx: sin(radians), dy: -cos(radians))
            guard let picked = MapSnappedNavigator.next(
                from: Self.origin, direction: way, onScreen: [Self.focus] + patch, offScreen: { [] }, reach: 1_200,
                excluding: "o", seen: [], tuning: tuning
            ) else { continue }
            picks.insert(picked.id)
            let entry = MapSnappedCorridor.entry(
                of: picked.aimFrame, from: Self.origin, way: way, halfWidth: tuning.corridorHalfWidth
            )
            for other in patch where other.id != picked.id {
                let towards = CGVector(dx: other.aimCentre.x - Self.origin.x, dy: other.aimCentre.y - Self.origin.y)
                guard MapStepScrub.angle(towards, way) <= tuning.fallbackCone, let before = MapSnappedCorridor.entry(
                    of: other.aimFrame, from: Self.origin, way: way, halfWidth: tuning.corridorHalfWidth
                ) else { continue }
                let pickedEntry = try #require(entry, "\(picked.id) picked off the band while \(other.id) is on it")
                #expect(pickedEntry <= before, "\(picked.id) picked past \(other.id) at \(degrees)°")
            }
        }
        #expect(picks.count >= 6, "a turn reached only \(picks.count) faces")
    }

    // MARK: - Live geometry

    /// The aim reads where a face is drawn, not where it was laid: laid on
    /// the way but drawn aside (pushed by the lens, moved by the scrub), it
    /// is not on the way; laid aside but drawn on it, it is.
    @Test func theAimReadsTheDrawnFramesNotTheLaidOnes() {
        let pushedOff = Self.face("pushed", laid: CGPoint(x: 200, y: 420), drawn: CGPoint(x: 290, y: 420), half: 20)
        let pushedOn = Self.face("onto", laid: CGPoint(x: 120, y: 520), drawn: CGPoint(x: 205, y: 520), half: 20)
        let first = MapSnappedNavigator.next(
            from: Self.origin, direction: Self.down, onScreen: [Self.focus, pushedOff, pushedOn], offScreen: { [] },
            reach: 1_200, excluding: "o", seen: [], tuning: .standard
        )
        #expect(first?.id == "onto")
    }

    /// While the finger slides on, the target's growth pushes a neighbour
    /// onto the way before it: the neighbour becomes the target. The
    /// neighbour then going back aside never hands the aim back while the
    /// finger holds its way (no flicker); a real turn does.
    @Test func aNeighbourPushedOntoTheWayByTheGrowthBecomesTheTarget() {
        let host = Host()
        let target = Self.face("t", laid: CGPoint(x: 200, y: 520))
        let aside = CGPoint(x: 290, y: 430)
        host.candidates = [
            Self.focus, target, Self.face("n", laid: aside), Self.face("w", laid: CGPoint(x: 60, y: 420)),
        ]
        let navigator = MapSnappedCorridorTests.navigator(host)
        navigator.scrub(translation: CGVector(dx: 0, dy: -40), speed: 0)
        #expect(host.scrubbed == "t")
        // The target grows; its neighbour is drawn pushed onto the way.
        host.candidates[1] = Self.face("t", laid: CGPoint(x: 200, y: 520), half: 50)
        host.candidates[2] = Self.face("n", laid: aside, drawn: CGPoint(x: 215, y: 400))
        navigator.scrub(translation: CGVector(dx: 0, dy: -60), speed: 0)
        #expect(host.scrubbed == "n", "a face on the way before the target")
        // "t" rewinds, "n" goes back aside: the aim stays on "n".
        host.candidates[1] = target
        host.candidates[2] = Self.face("n", laid: aside, half: 40)
        for dy in [-70.0, -80, -90] {
            navigator.scrub(translation: CGVector(dx: 0, dy: dy), speed: 0)
            #expect(host.scrubbed == "n", "the aim flickered back at \(dy)")
        }
        // The release lands on the face that grew.
        navigator.fingerLifted(translation: CGVector(dx: 0, dy: -130), speed: 0)
        #expect(navigator.focusedID == "n")
    }

    /// The heard face shrinks and moves with the slide: the corridor stays
    /// where the aim began, so its move never swings the aim; released, the
    /// next swipe starts from where it is drawn then.
    @Test func theCorridorStartsWhereTheAimBeganForTheWholeSwipe() {
        let host = Host()
        host.candidates = [Self.focus, Self.face("a", laid: CGPoint(x: 200, y: 470)),
                           Self.face("b", laid: CGPoint(x: 290, y: 470))]
        let navigator = MapSnappedCorridorTests.navigator(host)
        navigator.scrub(translation: CGVector(dx: 0, dy: -40), speed: 0)
        #expect(host.scrubbed == "a")
        // The heard face drawn 90 pt to the right: from there, "b" would be
        // straight below.
        host.candidates[0] = Self.face("o", laid: Self.origin, drawn: CGPoint(x: 290, y: 300), half: 40, corner: 12)
        navigator.scrub(translation: CGVector(dx: 0, dy: -60), speed: 0)
        #expect(host.scrubbed == "a" && (host.scrubs.last ?? nil)?.origin == Self.origin)
        navigator.fingerLifted(translation: CGVector(dx: 0, dy: -60), speed: 0)
        #expect(navigator.aimOrigin(host.candidates) == CGPoint(x: 290, y: 300))
    }

    /// The latch: a face the faces moved the aim off never takes it back
    /// while the finger holds; a turn past the margin clears that.
    @Test func theLatchNeverHandsTheAimBackToAFaceTheFacesMovedOff() {
        var latch = MapAimLatch()
        let way = CGVector(dx: 0, dy: 1), turned = CGVector(dx: 1, dy: 1)
        #expect(latch.update(best: "t", direction: way, latchedHolds: false) == "t")
        #expect(latch.update(best: "t", direction: way, latchedHolds: true, stillFirst: true) == "t")
        #expect(latch.update(best: "n", direction: way, latchedHolds: true, stillFirst: true) == "t", "nothing moved")
        #expect(latch.update(best: "n", direction: way, latchedHolds: true, stillFirst: false) == "n", "n came first")
        #expect(latch.update(best: "t", direction: way, latchedHolds: true, stillFirst: false) == "n", "no way back")
        #expect(latch.update(best: "t", direction: turned, latchedHolds: true, stillFirst: false) == "t", "a turn")
    }

    // MARK: - The overlay's reach

    #if DEBUG
    /// With frames, as the map draws them, the overlay's pick in each
    /// direction of a turn is still the navigator's own step.
    @Test func theReachLayersPickIsTheStepsOnTheDrawnFrames() {
        var generator = SeededGenerator(seed: 81)
        let patch = (0..<24).map { index -> MapSnappedPick.Candidate in
            let distance = CGFloat.random(in: 70...300, using: &generator)
            let angle = CGFloat.random(in: 0...(2 * .pi), using: &generator)
            let laid = CGPoint(x: 200 + distance * sin(angle), y: 300 + distance * cos(angle))
            let push = CGVector(dx: CGFloat.random(in: -20...20, using: &generator),
                                dy: CGFloat.random(in: -20...20, using: &generator))
            return Self.face("f\(index)", laid: laid, drawn: CGPoint(x: laid.x + push.dx, y: laid.y + push.dy),
                             half: CGFloat.random(in: 12...40, using: &generator))
        }
        for degrees in stride(from: 0.0, to: 360, by: MapDebugReach.sampleStep) {
            let host = Host()
            host.candidates = [Self.focus] + patch
            let direction = MapDebugReach.direction(degrees: degrees)
            let shown = MapSnappedCorridorTests.navigator(host).debugPick(direction, candidates: host.candidates)
            let stepper = MapSnappedCorridorTests.navigator(host)
            stepper.step(direction)
            let landed = host.rebounds > 0 ? nil : stepper.focusedID
            #expect(landed == shown.faceID, "at \(degrees)°")
        }
    }
    #endif
}

/// A seeded generator: the dense patches are the same at every run.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
