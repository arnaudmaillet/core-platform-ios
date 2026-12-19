import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// The heard focus on free navigation (#2996, the map's only navigation
/// since #3037): the mode's clock, the pick of the post nearest the focus
/// spot — at rest, at the pan's lift, corrected at rest — the three's order
/// and the dwell.
@MainActor
struct MapFocusNavigatorTests {
    // MARK: - The mode's clock

    /// Free while the map moves; the halo comes back once it has rested for
    /// the delay; a move before then waits for the next rest.
    @Test func freeStaysFreeThenTheHaloComesBackAtRest() {
        var mode = MapFocusMode()
        mode.becameFree()
        #expect(mode.isFree)
        mode.mapRested(at: 1)
        #expect(!mode.hopsBack(at: 1.04, delay: 0.05))
        #expect(mode.hopsBack(at: 1.06, delay: 0.05))
        mode.mapMoved()
        #expect(!mode.hopsBack(at: 2, delay: 0.05), "moving again: no hop")
        mode.mapRested(at: 2)
        #expect(mode.hopsBack(at: 2.1, delay: 0.05))
        mode.heardAgain()
        #expect(!mode.isFree && !mode.hopsBack(at: 3, delay: 0.05))
    }

    // MARK: - The navigator

    @MainActor
    private final class Host: MapFocusHost {
        var candidates: [MapFocusPick.Candidate] = []
        var focusSpot = CGPoint(x: 200, y: 300)
        var focusComfortZone: CGRect?
        var defaultFocus: String?
        private(set) var changes = 0

        func focusCandidates() -> [MapFocusPick.Candidate] { candidates }
        func focusChanged() { changes += 1 }
    }

    @MainActor
    private final class Clock {
        var now: TimeInterval = 0
        var pending: [(at: TimeInterval, body: @MainActor () -> Void)] = []
        /// Runs what falls due by `time`, in order — what those schedule too.
        func run(until time: TimeInterval) {
            while let index = pending.indices.filter({ pending[$0].at <= time })
                .min(by: { pending[$0].at < pending[$1].at }) {
                let item = pending.remove(at: index)
                now = max(now, item.at)
                item.body()
            }
            now = time
        }
    }

    private func navigator(_ host: Host, _ clock: Clock) -> MapFocusNavigator {
        let navigator = MapFocusNavigator(host: host)
        navigator.now = { clock.now }
        navigator.after = { delay, body in clock.pending.append((clock.now + delay, body)) }
        return navigator
    }

    private func candidate(_ id: String, _ x: CGFloat, _ y: CGFloat) -> MapFocusPick.Candidate {
        MapFocusPick.Candidate(id: id, centre: CGPoint(x: x, y: y))
    }

    /// A move of the viewer's frees the map at once; `restDelay` after the
    /// rest, the post nearest the focus spot is heard — a zoom or not.
    @Test func aMoveFreesTheMapAndTheNearestPostIsHeardAfterTheRest() {
        let host = Host(), clock = Clock()
        host.candidates = [candidate("far", 20, 20), candidate("spot", 205, 310)]
        host.defaultFocus = "far"
        let nav = navigator(host, clock)
        nav.viewerMoved()
        #expect(nav.mode.isFree && host.changes == 1, "free at once: the halo out")
        nav.viewerMoved()
        #expect(host.changes == 1, "already free: no second change")
        nav.mapMoved()
        clock.now = 1
        nav.mapRested()
        clock.run(until: 1 + nav.tuning.restDelay / 2)
        #expect(nav.mode.isFree, "not before the delay")
        clock.run(until: 1.2)
        #expect(!nav.mode.isFree && nav.focusedID == "spot" && host.changes == 2)
    }

    /// A move before the delay: the hop waits for the next rest.
    @Test func aMoveBeforeTheDelayCancelsTheHop() {
        let host = Host(), clock = Clock()
        host.candidates = [candidate("spot", 200, 300)]
        let nav = navigator(host, clock)
        nav.viewerMoved()
        nav.mapRested()
        nav.mapMoved()
        clock.run(until: 1)
        #expect(nav.mode.isFree, "the map moved again: nothing heard")
        nav.mapRested()
        clock.run(until: 2)
        #expect(!nav.mode.isFree && nav.focusID == "spot")
    }

    /// The comfort zone first: the nearest inside it, else the nearest
    /// anywhere.
    @Test func theNearestInsideTheComfortZoneIsHeard() {
        let host = Host(), clock = Clock()
        host.focusSpot = CGPoint(x: 110, y: 240)
        host.focusComfortZone = CGRect(x: 100, y: 100, width: 200, height: 300)
        host.candidates = [candidate("edge", 90, 240), candidate("inside", 200, 360)]
        let nav = navigator(host, clock)
        nav.viewerMoved()
        nav.mapRested()
        clock.run(until: 1)
        #expect(nav.focusID == "inside")
    }

    /// At the pan's lift, with a glide to come: the post nearest the focus
    /// spot where the glide will stop is heard at once.
    @Test func atTheLiftThePostTheGlideStopsNearestIsHeard() {
        let host = Host(), clock = Clock()
        host.candidates = [candidate("now", 200, 300), candidate("ahead", 200, 500)]
        let nav = navigator(host, clock)
        #expect(nav.hopBackAtLift(glide: CGVector(dx: 0, dy: -200)) == nil, "not free: nothing to do")
        nav.viewerMoved()
        let picked = nav.hopBackAtLift(glide: CGVector(dx: 0, dy: -200))
        #expect(picked == "ahead" && nav.focusID == "ahead" && !nav.mode.isFree)
    }

    /// At rest after the lift's pick, another post is heard instead only
    /// when asked, and never while the map is free.
    @Test func aCorrectionAtRestHearsTheNearerPost() {
        let host = Host(), clock = Clock()
        host.candidates = [candidate("a", 200, 300), candidate("b", 260, 300)]
        let nav = navigator(host, clock)
        nav.viewerMoved()
        nav.refocusAtRest("b")
        #expect(nav.focusID == nil, "free: no correction")
        _ = nav.hopBackAtLift(glide: .zero)
        #expect(nav.focusID == "a")
        nav.refocusAtRest("b")
        #expect(nav.focusID == "b")
    }

    /// A new visit forgets the focus: the largest face leads again.
    @Test func aNewVisitForgetsTheFocus() {
        let host = Host(), clock = Clock()
        host.candidates = [candidate("spot", 200, 300)]
        host.defaultFocus = "big"
        let nav = navigator(host, clock)
        nav.viewerMoved()
        nav.mapRested()
        clock.run(until: 1)
        #expect(nav.focusedID == "spot")
        nav.forgetFocus()
        #expect(nav.focusID == nil && nav.focusedID == "big")
    }

    // MARK: - The three's order

    @Test func theFocusLeadsTheThree() {
        #expect(MapFocusOrder.three(focus: nil, ranked: ["a", "b", "c"]) == ["a", "b", "c"])
        #expect(MapFocusOrder.three(focus: "c", ranked: ["a", "b", "c"]) == ["c", "a", "b"])
        #expect(MapFocusOrder.three(focus: "x", ranked: ["a", "b", "c"]) == ["x", "a", "b"])
    }

    // MARK: - The dwell

    /// A run of quick changes starts no sound but the last one's, after the
    /// dwell.
    @Test func theDwellPlaysOnlyTheLastChange() {
        let host = Host(), clock = Clock()
        let nav = navigator(host, clock)
        var played: [Int] = []
        for change in 1...3 {
            nav.afterDwell { played.append(change) }
            clock.run(until: clock.now + 0.1)
        }
        #expect(played.isEmpty, "a sound started before the dwell")
        clock.run(until: clock.now + 0.3)
        #expect(played == [3])
    }
}
