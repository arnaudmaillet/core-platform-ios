import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// A step goes to the first face the finger points at (#2982, the owner
/// 2026-12-16): the corridor, the fallback within ±45°, then the reach; the
/// way back (#2924) only when it is the corridor's first face. The faces here
/// are points (no drawn frame): the corridor meets one within its half width
/// of the way. Frames and the scrub's live geometry:
/// `MapSnappedCorridorFrameTests`.
@MainActor
struct MapSnappedCorridorTests {
    // MARK: - A map for the navigator

    final class Host: MapSnappedNavHost {
        var candidates: [MapSnappedPick.Candidate] = []
        var offscreen: [MapSnappedPick.Candidate] = []
        var snappedViewSide: CGFloat = 800
        var snappedFocusSpot = CGPoint(x: 200, y: 300)
        var snappedDefaultFocus: String? = "o"
        var snappedZoom = 14.0
        private(set) var glides: [String] = []
        private(set) var rebounds = 0
        private(set) var scrubs: [MapSnappedScrub?] = []

        func snappedCandidates() -> [MapSnappedPick.Candidate] { candidates }
        func snappedOffscreenCandidates() -> [MapSnappedPick.Candidate] { offscreen }
        func snappedChanged() {}
        func snappedGlide(to target: MapSnappedPick.Candidate) { glides.append(target.id) }
        func snappedReachField(_ direction: CGVector) -> MapSnappedReach.Field? { nil }
        func snappedFetch(_ viewport: MapViewport, done: @escaping @MainActor ([MapSnappedReach.Post]) -> Void) {
            done([])
        }
        func snappedIsOnScreen(_ post: MapSnappedReach.Post) -> Bool { true }
        func snappedFaceID(of post: MapSnappedReach.Post) -> String? { nil }
        func snappedScreenPoint(of post: MapSnappedReach.Post) -> CGPoint? { nil }
        func snappedRebound(_ direction: CGVector) { rebounds += 1 }
        func snappedPanBegan() {}
        func snappedPan(by delta: CGVector) {}
        func snappedPanEnded(velocity: CGVector) {}
        func snappedScrub(_ scrub: MapSnappedScrub?) { scrubs.append(scrub) }

        /// The face last scrubbed (grown); nil when none.
        var scrubbed: String? { (scrubs.last ?? nil)?.target.id }
    }

    static func navigator(_ host: Host) -> MapSnappedNavigator {
        let navigator = MapSnappedNavigator(host: host)
        navigator.now = { 0 }
        navigator.playHaptic = { _ in }
        navigator.after = { _, _ in }
        return navigator
    }

    /// A face `distance` points from `origin` at `degrees` off the way down
    /// (positive: to the right on the screen).
    static func face(
        _ id: String, _ distance: CGFloat, at degrees: CGFloat, from origin: CGPoint = CGPoint(x: 200, y: 300)
    ) -> MapSnappedPick.Candidate {
        let radians = degrees * .pi / 180
        let centre = CGPoint(x: origin.x + distance * sin(radians), y: origin.y + distance * cos(radians))
        return .init(id: id, centre: centre)
    }

    private static let down = CGVector(dx: 0, dy: 1)
    private static let origin = CGPoint(x: 200, y: 300)

    private func first(_ candidates: [MapSnappedPick.Candidate], offScreen: [MapSnappedPick.Candidate] = [],
                       direction: CGVector = down) -> String? {
        MapSnappedNavigator.next(
            from: Self.origin, direction: direction, onScreen: [.init(id: "o", centre: Self.origin)] + candidates,
            offScreen: { offScreen }, reach: 1_200, excluding: "o", seen: [], tuning: .standard
        )?.id
    }

    // MARK: - The corridor

    /// The owner's case (2026-12-16, the overlay): within the old ±20° aim
    /// cone the nearest won — 138 pt away at 19° — over the face on the way,
    /// 151 pt at 3°. The corridor takes the face on the way.
    @Test func theFaceOnTheWayBeatsANearerOneBesideIt() {
        let besides = Self.face("m166", 138, at: 19), onTheWay = Self.face("m139", 151, at: 3)
        #expect(first([besides, onTheWay]) == "m139")
        #expect(first([onTheWay, besides]) == "m139", "the order the faces come in decided it")
    }

    /// A face standing on the way, 22° off it, comes before one straight
    /// ahead behind it: the one behind is two steps away (the old aim cone
    /// took the straight one; the widening cones never saw the first).
    @Test func aFaceBehindAnotherIsNeverTheFirstPick() {
        let onTheWay = Self.face("near", 60, at: 22), behind = Self.face("behind", 250, at: 0)
        #expect(first([behind, onTheWay]) == "near")
        // Each of a column of faces down the way: only the first is picked.
        let column = (1...5).map { Self.face("c\($0)", CGFloat($0) * 70, at: $0.isMultiple(of: 2) ? 4 : -4) }
        #expect(first(column.reversed()) == "c1")
    }

    // MARK: - The fallback, then the reach

    /// Nothing on the corridor: the nearest face within ±45°, seen or not;
    /// nothing within ±45° on the screen: the faces off it, as before; none
    /// within reach: the map reaches farther.
    @Test func anEmptyCorridorFallsBackToTheNearestWithin45DegreesThenTheReach() {
        // Off the corridor (24 pt each side), both within ±45°: the nearer.
        let near = Self.face("near40", 100, at: 40), aligned = Self.face("far30", 130, at: -30)
        #expect(first([aligned, near]) == "near40")
        // At 60° on the screen: no more a step that way; the face off the
        // screen 10° off the way is.
        let wide = Self.face("wide", 90, at: 60), off = Self.face("off", 900, at: 10)
        #expect(first([wide], offScreen: [off]) == "off")
        // Nothing at all within reach: none, the map reaches farther.
        #expect(first([wide], offScreen: [Self.face("beyond", 2_000, at: 0)]) == nil)
    }

    /// The navigator's step: an empty corridor and an empty cone reach
    /// farther (here a rebound: no region to ask).
    @Test func aStepWithNothingWithin45DegreesReachesFarther() {
        let host = Host()
        host.candidates = [.init(id: "o", centre: Self.origin), Self.face("wide", 90, at: 60)]
        let navigator = Self.navigator(host)
        navigator.step(Self.down)
        #expect(host.glides.isEmpty && host.rebounds == 1)
    }

    // MARK: - The way back (#2924)

    /// The way back retraces the trail when the previous post is the
    /// corridor's first face, and never jumps over a face: one that came
    /// between takes the step.
    @Test func theWayBackOnlyWhenThePreviousPostIsFirstOnTheWay() {
        let host = Host()
        host.candidates = [.init(id: "o", centre: Self.origin), .init(id: "e", centre: CGPoint(x: 330, y: 300))]
        let navigator = Self.navigator(host)
        navigator.step(CGVector(dx: 1, dy: 0))
        #expect(navigator.focusedID == "e")
        // Back: "o" is first on the way, the trail takes it.
        let back = CGVector(dx: -1, dy: 0)
        #expect(navigator.debugPickIsRetrace(back))
        navigator.step(back)
        #expect(navigator.focusedID == "o" && navigator.trail.behind.isEmpty, "the way back was not the trail's")
        // Forward again, then a face comes between "e" and "o".
        navigator.step(CGVector(dx: 1, dy: 0))
        #expect(navigator.focusedID == "e" && navigator.trail.behind.count == 1)
        host.candidates.append(.init(id: "between", centre: CGPoint(x: 265, y: 296)))
        #expect(!navigator.debugPickIsRetrace(back))
        navigator.step(back)
        #expect(navigator.focusedID == "between", "the way back jumped over a face")
        #expect(navigator.trail.behind.count == 2, "a new step, not a retrace")
    }

    // MARK: - The live aim's hysteresis

    /// The finger wavering a few degrees either side of the way keeps the
    /// face it grows, though the corridor's first changes under it; a real
    /// turn, past the margin, changes it.
    @Test func theAimHoldsItsTargetWhileTheFingerWavers() {
        let host = Host()
        // Two faces side by side below, 30 pt apart: the corridor's first
        // turns from one to the other within a few degrees; a third 50° off
        // to the left, outside the cone till the finger turns.
        host.candidates = [.init(id: "o", centre: Self.origin), .init(id: "l", centre: CGPoint(x: 185, y: 480)),
                           .init(id: "r", centre: CGPoint(x: 215, y: 470)), Self.face("w", 150, at: -50)]
        let navigator = Self.navigator(host)
        navigator.scrub(translation: CGVector(dx: 0, dy: -60), speed: 0)
        #expect(host.scrubbed == "r")
        #expect(navigator.aim(translation: CGVector(dx: 8, dy: -60), speed: 0)?.target?.id == "l",
                "8 pt aside, the corridor's first is the other face")
        for dx in [8.0, -8, 6, -6, 8, 4] {
            navigator.scrub(translation: CGVector(dx: dx, dy: -60), speed: 0)
            #expect(host.scrubbed == "r", "the target flickered at \(dx)")
        }
        navigator.scrub(translation: CGVector(dx: 72, dy: -60), speed: 0)
        #expect(host.scrubbed == "w", "a real turn kept the old target")
    }
}

extension MapSnappedNavigator {
    /// Whether a flick `direction` retraces the trail (#2924) now.
    func debugPickIsRetrace(_ direction: CGVector) -> Bool {
        #if DEBUG
        if case .retrace = debugPick(direction, candidates: host.snappedCandidates()) { return true }
        return false
        #else
        return false
        #endif
    }
}
