import CoreGraphics
import DesignSystem
import Foundation
import Testing
@testable import Maps

/// One finger, one meaning (#2924): aim beats novelty — on the screen the
/// first face on the way since #2982, off it within 20° —, a flick back
/// returns, ties off the screen outside the narrow cone fall to the seen
/// weight.
@MainActor
struct MapOneFingerTests {
    private static let calm = MapSnappedNavTuning.standard

    private static func candidate(_ id: String, _ x: CGFloat, _ y: CGFloat) -> MapSnappedPick.Candidate {
        MapSnappedPick.Candidate(id: id, centre: CGPoint(x: x, y: y))
    }

    private static func first(
        _ candidates: [MapSnappedPick.Candidate], direction: CGVector, seen: Set<String> = [],
        tuning: MapSnappedNavTuning, offScreen: Bool = false
    ) -> String? {
        MapSnappedAim.ranked(
            from: CGPoint(x: 200, y: 400), direction: direction, onScreen: offScreen ? [] : candidates,
            offScreen: { offScreen ? candidates : [] }, reach: offScreen ? 1_000 : 0,
            excluding: nil, seen: seen, tuning: tuning, whole: false
        ).first?.id
    }

    // MARK: The aim

    /// Aimed straight at a seen face, the flick lands on it — not, as by
    /// the seen weight alone, on an unseen one a little off the line.
    @Test func aFlickAimedStraightAtASeenFaceLandsOnIt() {
        let seenFace = Self.candidate("seen", 200, 300)    // straight up, 100 pt
        let offLine = Self.candidate("fresh", 230, 320)    // ~21° off, 85 pt
        let faces = [seenFace, offLine]
        let up = CGVector(dx: 0, dy: -1)
        #expect(Self.first(faces, direction: up, seen: ["seen"], tuning: Self.calm) == "seen")
    }

    /// On the screen (#2982): the face on the way wins over a nearer one
    /// beside it, seen or not; off the screen, within 20°, the nearest, as
    /// before (#2924).
    @Test func theFaceOnTheWayWinsOnTheScreenTheNearestWithin20DegreesOffIt() {
        let near = Self.candidate("near", 230, 300)        // ~17° off, 104 pt: 30 pt beside the way
        let straight = Self.candidate("straight", 200, 280) // on the line, 120 pt
        let up = CGVector(dx: 0, dy: -1)
        #expect(Self.first([straight, near], direction: up, tuning: Self.calm) == "straight")
        #expect(Self.first([straight, near], direction: up, seen: ["straight"], tuning: Self.calm) == "straight")
        #expect(Self.first([straight, near], direction: up, tuning: Self.calm, offScreen: true) == "near")
        #expect(Self.first([straight, near], direction: up, seen: ["near"], tuning: Self.calm, offScreen: true)
                == "near")
    }

    /// Off the screen, outside the narrow cone, #2803's score: the seen
    /// weight breaks ties. On the screen, off the corridor: the nearest
    /// within ±45° (#2982), the first met on a tie.
    @Test func outsideTheNarrowConeTiesFallToTheSeenWeight() {
        let left = Self.candidate("left", 150, 330)        // 35.5° off on the left
        let right = Self.candidate("right", 250, 330)      // the same on the right
        let up = CGVector(dx: 0, dy: -1)
        #expect(Self.first([left, right], direction: up, seen: ["left"], tuning: Self.calm, offScreen: true) == "right")
        #expect(Self.first([left, right], direction: up, seen: ["right"], tuning: Self.calm, offScreen: true) == "left")
        #expect(Self.first([left, right], direction: up, seen: ["left"], tuning: Self.calm) == "left")
    }

    @Test func theAimConeIsTwentyDegrees() {
        #expect(Self.calm.aimCone == 20)
    }

    // MARK: The flick back

    private final class Host: MapSnappedNavHost {
        var candidates: [MapSnappedPick.Candidate] = []
        var snappedViewSide: CGFloat = 800
        var snappedFocusSpot = CGPoint(x: 200, y: 400)
        var snappedDefaultFocus: String?
        var snappedZoom = 14.0
        private(set) var glides: [String] = []
        func snappedCandidates() -> [MapSnappedPick.Candidate] { candidates }
        func snappedOffscreenCandidates() -> [MapSnappedPick.Candidate] { [] }
        func snappedChanged() {}
        func snappedGlide(to target: MapSnappedPick.Candidate) { glides.append(target.id) }
        func snappedReachField(_ direction: CGVector) -> MapSnappedReach.Field? { nil }
        func snappedFetch(_ viewport: MapViewport, done: @escaping @MainActor ([MapSnappedReach.Post]) -> Void) {
            done([])
        }
        func snappedIsOnScreen(_ post: MapSnappedReach.Post) -> Bool { false }
        func snappedFaceID(of post: MapSnappedReach.Post) -> String? { nil }
        func snappedScreenPoint(of post: MapSnappedReach.Post) -> CGPoint? { nil }
        func snappedRebound(_ direction: CGVector) {}
        private(set) var scrubs: [MapSnappedScrub?] = []
        func snappedScrub(_ scrub: MapSnappedScrub?) { scrubs.append(scrub) }
        func snappedPanBegan() {}
        func snappedPan(by delta: CGVector) {}
        func snappedPanEnded(velocity: CGVector) {}
    }

    private func navigator(_ host: Host, tuning: MapSnappedNavTuning) -> MapSnappedNavigator {
        let navigator = MapSnappedNavigator(host: host)
        navigator.tuning = tuning
        navigator.playHaptic = { _ in }
        navigator.after = { _, _ in }
        return navigator
    }

    /// Ten steps, each followed by a flick back: back on the post just left,
    /// ten times out of ten — though a face lies nearer that way within the
    /// aim's cone, and the post left is a seen one.
    @Test func aStepThenAFlickBackReturnsTenTimesOutOfTen() {
        // The focus; the post below it; a decoy beside the focus, 14° off the
        // way back from below and nearer than the focus (165 pt vs 200).
        let faces = [Self.candidate("start", 200, 400), Self.candidate("below", 200, 600),
                     Self.candidate("decoy", 240, 440)]
        // The swipe points the way (#2982): the finger down, a step down.
        let flickDown = CGVector(dx: 0, dy: 80)   // a step down
        let flickUp = CGVector(dx: 0, dy: -80)    // a step up, back
        func run(_ tuning: MapSnappedNavTuning) -> (returns: Int, host: Host, nav: MapSnappedNavigator) {
            let host = Host()
            host.candidates = faces
            host.snappedDefaultFocus = "start"
            let nav = navigator(host, tuning: tuning)
            var returns = 0
            for _ in 0..<10 {
                nav.released(translation: flickDown, speed: 1_200)
                guard nav.focusedID == "below" else { continue }
                nav.released(translation: flickUp, speed: 1_200)
                if nav.focusedID == "start" { returns += 1 }
            }
            return (returns, host, nav)
        }
        let calm = run(Self.calm)
        #expect(calm.returns == 10)
        // The scrub grows the way back while the finger is down.
        calm.nav.released(translation: flickDown, speed: 1_200)
        calm.nav.scrub(translation: flickUp, speed: 0)
        #expect((calm.host.scrubs.last ?? nil)?.target.id == "start")
    }

    /// The way back is spent once used the other way: a second flick on the
    /// same side steps on, not back.
    @Test func aFlickOnTheSameWayStepsOn() {
        let host = Host()
        host.candidates = [
            Self.candidate("a", 200, 400), Self.candidate("b", 200, 520), Self.candidate("c", 200, 640),
        ]
        host.snappedDefaultFocus = "a"
        let nav = navigator(host, tuning: Self.calm)
        nav.released(translation: CGVector(dx: 0, dy: 80), speed: 1_200)
        #expect(nav.focusedID == "b")
        nav.released(translation: CGVector(dx: 0, dy: 80), speed: 1_200)
        #expect(nav.focusedID == "c")
        nav.released(translation: CGVector(dx: 0, dy: -80), speed: 1_200)
        #expect(nav.focusedID == "b")
        nav.released(translation: CGVector(dx: 0, dy: -80), speed: 1_200)
        #expect(nav.focusedID == "a")
    }
}
