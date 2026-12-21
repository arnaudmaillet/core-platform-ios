import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// The heard focus on free navigation (#2996, the map's only navigation
/// since #3037): the mode's clock, the pick of the post in the viewfinder
/// (#3067) — at rest, at the pan's lift, corrected at rest, at the opening —
/// the three's order and the dwell.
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

    /// A round face 48 pt across, the large face's plain size.
    private func candidate(_ id: String, _ x: CGFloat, _ y: CGFloat) -> MapFocusPick.Candidate {
        MapFocusPick.Candidate(id: id, centre: CGPoint(x: x, y: y), outline: .circle(radius: 24))
    }

    /// The ring's reach plus a face's radius: how far a large face's centre
    /// may stand from the focus spot and still be heard.
    private var heardRadius: CGFloat { 24 + MapFocusViewfinder.standard.reach }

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

    /// #3067: a face off the reticle is never heard, however near; with
    /// none on it, nothing is — the map stays free, the halo and the sound
    /// out — until a rest finds one.
    @Test func withNoFaceInTheViewfinderNothingIsHeard() {
        let host = Host(), clock = Clock()
        host.candidates = [candidate("near", 200 + heardRadius + 1, 300), candidate("far", 20, 20)]
        let nav = navigator(host, clock)
        nav.viewerMoved()
        nav.mapRested()
        clock.run(until: 1)
        #expect(nav.mode.isFree && nav.focusID == nil && host.changes == 1, "nothing heard, nothing changed")
        host.candidates.append(candidate("onto", 200, 300 + heardRadius - 1))
        nav.mapMoved()
        nav.mapRested()
        clock.run(until: 2)
        #expect(!nav.mode.isFree && nav.focusID == "onto", "brought onto the reticle: heard")
    }

    /// #3067: at rest, the heard face keeps its place till it leaves the
    /// ring by the keep margin — no flicker at its edge.
    @Test func theHeardFaceKeepsItsPlaceWithinTheMargin() {
        let host = Host(), clock = Clock()
        let margin = MapFocusViewfinder.standard.keepMargin
        host.candidates = [candidate("a", 200, 300)]
        let nav = navigator(host, clock)
        nav.viewerMoved()
        nav.mapRested()
        clock.run(until: 1)
        #expect(nav.focusID == "a")
        func rest(withAAt x: CGFloat, until time: TimeInterval) {
            host.candidates = [candidate("a", x, 300)]
            nav.viewerMoved()
            nav.mapRested()
            clock.run(until: time)
        }
        rest(withAAt: 200 + heardRadius + margin / 2, until: 2)
        #expect(!nav.mode.isFree && nav.focusID == "a", "off the ring, within the margin: kept")
        rest(withAAt: 200 + heardRadius + margin + 1, until: 3)
        #expect(nav.mode.isFree && nav.focusID == nil, "past the margin: heard no more")
        rest(withAAt: 200 + heardRadius + margin / 2, until: 4)
        #expect(nav.mode.isFree, "back within the margin of a face no longer heard: not heard")
    }

    /// The opening (#2938's new visit too): no post chosen, the one on the
    /// reticle is heard — never the largest face off it; none there, none.
    @Test func atTheOpeningOnlyTheFaceInTheViewfinderIsHeard() {
        let host = Host(), clock = Clock()
        host.candidates = [candidate("big", 40, 40), candidate("spot", 210, 300)]
        host.defaultFocus = "big"
        let nav = navigator(host, clock)
        nav.pickAtRest()
        #expect(nav.focusID == "spot" && !nav.mode.isFree)
        nav.forgetFocus()
        host.candidates = [candidate("big", 40, 40)]
        nav.pickAtRest()
        #expect(nav.mode.isFree && nav.focusID == nil, "nothing on the reticle: nothing heard")
        // Its picture arrived: the face on the reticle is drawn now.
        host.candidates.append(candidate("late", 200, 300))
        nav.pickAtRest()
        #expect(!nav.mode.isFree && nav.focusID == "late", "a later look at rest hears it")
    }

    /// The pick at rest never hears ahead of a viewer's move: while it runs,
    /// or before its rest's hop.
    @Test func thePickAtRestWaitsForTheViewersMove() {
        let host = Host(), clock = Clock()
        host.candidates = [candidate("spot", 200, 300)]
        let nav = navigator(host, clock)
        nav.viewerMoved()
        nav.mapMoved()
        nav.pickAtRest()
        #expect(nav.mode.isFree, "moving: nothing heard")
        nav.mapRested()
        nav.pickAtRest()
        #expect(nav.mode.isFree, "the hop is due: it decides")
        clock.run(until: 1)
        #expect(nav.focusID == "spot")
    }

    /// At the pan's lift, with a glide to come: the post in the viewfinder
    /// where the glide will stop is heard at once.
    @Test func atTheLiftThePostTheGlideStopsNearestIsHeard() {
        let host = Host(), clock = Clock()
        host.candidates = [candidate("now", 200, 300), candidate("ahead", 200, 500)]
        let nav = navigator(host, clock)
        #expect(nav.hopBackAtLift(glide: CGVector(dx: 0, dy: -200)) == nil, "not free: nothing to do")
        nav.viewerMoved()
        let picked = nav.hopBackAtLift(glide: CGVector(dx: 0, dy: -200))
        #expect(picked == "ahead" && nav.focusID == "ahead" && !nav.mode.isFree)
    }

    /// #3067 at the lift: the predicted stop puts no face on the reticle —
    /// nothing is heard, and the map's rest looks again.
    @Test func atTheLiftTheViewfinderRuleAppliesAtThePredictedStop() {
        let host = Host(), clock = Clock()
        host.candidates = [candidate("now", 200, 300), candidate("beside", 200 + heardRadius + 1, 500)]
        let nav = navigator(host, clock)
        nav.viewerMoved()
        #expect(nav.hopBackAtLift(glide: CGVector(dx: 0, dy: -200)) == nil)
        #expect(nav.mode.isFree && nav.focusID == nil, "the face under the reticle now is not where it stops")
        nav.mapRested()
        clock.run(until: 1)
        #expect(nav.focusID == "now", "the rest looks again")
    }

    /// #3067 at rest after the lift: a pick the glide left off the reticle is
    /// heard no more; one clearly nearer takes over.
    @Test func atRestTheLiftsPickIsCheckedInTheViewfinder() {
        let host = Host(), clock = Clock()
        host.candidates = [candidate("a", 200, 300)]
        let nav = navigator(host, clock)
        nav.viewerMoved()
        _ = nav.hopBackAtLift(glide: .zero)
        host.candidates = [candidate("a", 200 + heardRadius - 1, 300), candidate("b", 200, 300)]
        nav.checkAtRest()
        #expect(nav.focusID == "b", "clearly nearer")
        host.candidates = [candidate("b", 20, 20)]
        nav.checkAtRest()
        #expect(nav.mode.isFree && nav.focusID == nil, "off the reticle: nothing heard")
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
