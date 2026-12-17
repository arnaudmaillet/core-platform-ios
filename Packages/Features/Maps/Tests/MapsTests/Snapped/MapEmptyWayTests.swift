import CoreGraphics
import DesignSystem
import Foundation
import Testing
@testable import Maps

/// A swipe toward an empty way of the crown (#2989, the owner: no dead
/// gestures): the heard face leans toward the finger and springs back, with
/// a light haptic, once per gesture; nothing steps, the map reaches no
/// farther. A way with a satellite steps as before (#2982); a heard face
/// with no crown at all reaches farther, as before. Reduce Motion: the
/// haptic alone.
@MainActor
struct MapEmptyWayTests {
    // MARK: - The lean

    /// A rubber band: nothing under the scrub's start, then growing with
    /// the slide, each point adding less, never past `maxLean`; along the
    /// finger's way.
    @Test func theLeanGrowsWithTheSlideNeverPastItsMost() {
        let west = CGVector(dx: -1, dy: 0)
        #expect(MapEmptyWayLean.offset(toward: west, slide: Double(MapStepScrub.start)) == .zero)
        let leans = stride(from: 30.0, through: 600, by: 30).map {
            -Double(MapEmptyWayLean.offset(toward: west, slide: $0).dx)
        }
        #expect(leans == leans.sorted() && leans.allSatisfy { $0 > 0 && $0 < MapEmptyWayLean.maxLean })
        let halfway = Double(MapStepScrub.start) + MapEmptyWayLean.halfLeanSlide
        let half = MapEmptyWayLean.offset(toward: west, slide: halfway)
        #expect(abs(-Double(half.dx) - MapEmptyWayLean.maxLean / 2) < 1e-9 && half.dy == 0)
        #expect(MapEmptyWayLean.maxLean == 8, "a few points")
    }

    /// Followed, then released: it springs back to its place and is over.
    @Test func releasedTheLeanSpringsBackToItsPlace() {
        var lean = MapEmptyWayLean()
        lean.follow(CGVector(dx: -6, dy: 0), of: "heard", at: 0)
        #expect(abs(Double(lean.offset(at: 1).dx) + 6) < 0.1, "it holds the lean while the finger does")
        lean.release(at: 1)
        #expect(lean.isMoving(at: 1.05))
        #expect(abs(Double(lean.offset(at: 4).dx)) < 0.05 && lean.isDone(at: 4))
    }

    /// A flick that never slid: out by `kickLean` at its peak, then back.
    @Test func aFlickLeansOutAndStraightBack() {
        var lean = MapEmptyWayLean()
        lean.kick(toward: CGVector(dx: 0, dy: -2), of: "heard", at: 0)
        let swing = stride(from: 0.0, through: 0.5, by: 0.002).map { -Double(lean.offset(at: $0).dy) }
        let peak = swing.max() ?? 0
        #expect(abs(peak - MapEmptyWayLean.kickLean) < 0.05, "peak \(peak)")
        #expect(lean.isDone(at: 4))
    }

    /// Reduce Motion: it never leans.
    @Test func underReduceMotionItNeverLeans() {
        var lean = MapEmptyWayLean()
        lean.reducesMotion = true
        lean.follow(CGVector(dx: -6, dy: 0), of: "heard", at: 0)
        lean.kick(toward: CGVector(dx: 1, dy: 0), of: "heard", at: 0)
        #expect(lean.id == nil && lean.offset(at: 0.1) == .zero && !lean.isMoving(at: 0.1))
    }

    // MARK: - The navigator

    /// The heard face at (200, 300), one satellite east of it: west, north,
    /// south are empty ways.
    private func scene(crown: Bool = true) -> (Host, MapSnappedNavigator, haptics: () -> [Haptic]) {
        let host = Host()
        host.candidates = [Self.face("focus", 200, 300), Self.face("east", 320, 300)]
        host.snappedDefaultFocus = "focus"
        if crown {
            host.snappedSatellites = MapSatellites.freeze(heard: "focus", among: host.candidates, zoom: 14)
        }
        let nav = MapSnappedNavigator(host: host)
        var haptics: [Haptic] = []
        nav.playHaptic = { haptics.append($0) }
        nav.after = { _, _ in }
        return (host, nav, { haptics })
    }

    /// A slide toward an empty way: the heard face leans with the finger,
    /// one light haptic for the whole gesture; at the lift it springs back,
    /// nothing steps and the map reaches no farther.
    @Test func aSlideTowardAnEmptyWayLeansOnceAndStepsNowhere() {
        let (host, nav, haptics) = scene()
        nav.scrub(translation: CGVector(dx: -60, dy: 0), speed: 60)
        nav.scrub(translation: CGVector(dx: -90, dy: 0), speed: 60)
        nav.scrub(translation: CGVector(dx: -140, dy: 0), speed: 60)
        #expect(haptics() == [.boundary], "once per gesture")
        #expect(host.resists.map(\.slide) == [60, 90, 140])
        #expect(host.resists.allSatisfy { $0.direction.dx < 0 && $0.direction.dy == 0 })
        nav.fingerLifted(translation: CGVector(dx: -140, dy: 0), speed: 60)
        #expect(host.resistEnds == 1, "it springs back at the lift")
        #expect(host.glides.isEmpty && host.reaches == 0 && host.rebounds == 0, "nothing steps")
        #expect(haptics() == [.boundary] && host.resists.count == 3, "no second resistance at the lift")
    }

    /// A flick too quick to have slid: a lean out and back, the haptic, once;
    /// the next gesture meets it afresh.
    @Test func aFlickTowardAnEmptyWayResistsOncePerGesture() {
        let (host, nav, haptics) = scene()
        nav.fingerLifted(translation: CGVector(dx: 0, dy: -50), speed: 900)
        #expect(haptics() == [.boundary] && host.resists.count == 1 && host.resists[0].slide == nil)
        nav.fingerLifted(translation: CGVector(dx: 0, dy: 50), speed: 900)
        #expect(haptics() == [.boundary, .boundary], "a new gesture, a new resistance")
        #expect(host.glides.isEmpty && host.reaches == 0)
    }

    /// Turning from an empty way to the satellite mid-slide: the lean
    /// springs back, the satellite aimed; released, the step lands on it as
    /// before (#2982).
    @Test func towardASatelliteTheSwipeStepsAsBefore() {
        let (host, nav, haptics) = scene()
        nav.scrub(translation: CGVector(dx: -60, dy: 0), speed: 60)
        nav.scrub(translation: CGVector(dx: 144, dy: 0), speed: 60)
        #expect(host.resistEnds == 1, "turned toward a face: the lean springs back")
        nav.fingerLifted(translation: CGVector(dx: 144, dy: 0), speed: 60)
        #expect(host.glides == ["east"])
        #expect(haptics().first == .boundary && haptics().contains(.tick))
    }

    /// With no crown (a heard face with no satellite at all), nothing
    /// resists: the step reaches farther as before — here a rebound, the
    /// map holding nothing more.
    @Test func withoutACrownTheMapReachesFartherAsBefore() {
        let (host, nav, haptics) = scene(crown: false)
        nav.fingerLifted(translation: CGVector(dx: -50, dy: 0), speed: 900)
        #expect(host.resists.isEmpty && host.reaches == 1 && host.rebounds == 1)
        #expect(haptics() == [.boundary], "the rebound's own")
    }

    private static func face(_ id: String, _ x: CGFloat, _ y: CGFloat) -> MapSnappedPick.Candidate {
        MapSnappedPick.Candidate(id: id, centre: CGPoint(x: x, y: y))
    }

    private final class Host: MapSnappedNavHost {
        var candidates: [MapSnappedPick.Candidate] = []
        var snappedViewSide: CGFloat = 800
        var snappedFocusSpot = CGPoint(x: 200, y: 300)
        var snappedDefaultFocus: String?
        var snappedZoom = 14.0
        var snappedSatellites: MapSatellites?
        private(set) var glides: [String] = []
        private(set) var resists: [(direction: CGVector, slide: CGFloat?)] = []
        private(set) var resistEnds = 0
        private(set) var reaches = 0
        private(set) var rebounds = 0
        func snappedCandidates() -> [MapSnappedPick.Candidate] { candidates }
        func snappedOffscreenCandidates() -> [MapSnappedPick.Candidate] { [] }
        func snappedChanged() {}
        func snappedGlide(to target: MapSnappedPick.Candidate) { glides.append(target.id) }
        func snappedReachField(_ direction: CGVector) -> MapSnappedReach.Field? {
            reaches += 1
            return nil
        }
        func snappedFetch(_ viewport: MapViewport, done: @escaping @MainActor ([MapSnappedReach.Post]) -> Void) {
            done([])
        }
        func snappedIsOnScreen(_ post: MapSnappedReach.Post) -> Bool { false }
        func snappedFaceID(of post: MapSnappedReach.Post) -> String? { nil }
        func snappedScreenPoint(of post: MapSnappedReach.Post) -> CGPoint? { nil }
        func snappedRebound(_ direction: CGVector) { rebounds += 1 }
        func snappedPanBegan() {}
        func snappedPan(by delta: CGVector) {}
        func snappedPanEnded(velocity: CGVector) {}
        func snappedResist(toward direction: CGVector, slide: CGFloat?) { resists.append((direction, slide)) }
        func snappedResistEnded() { resistEnds += 1 }
    }
}
