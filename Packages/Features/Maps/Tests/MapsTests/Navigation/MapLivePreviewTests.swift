import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// The preview under the finger (#3249): the map's speed as a finger drags
/// it, the looks, and what each leaves open.
@MainActor
struct MapLivePreviewTests {
    @MainActor
    private final class Host: MapFocusHost {
        var candidates: [MapFocusPick.Candidate] = []
        var focusSpot = CGPoint(x: 200, y: 300)
        var defaultFocus: String?
        /// The heard post at each change, "-" when the map went free.
        private(set) var heard: [String] = []
        weak var navigator: MapFocusNavigator?

        func focusCandidates() -> [MapFocusPick.Candidate] { candidates }
        func focusChanged() {
            guard let navigator else { return }
            heard.append(navigator.mode.isFree ? "-" : navigator.focusID ?? "?")
        }
    }

    @MainActor
    private final class Clock {
        var now: TimeInterval = 0
        private var pending: [(at: TimeInterval, body: @MainActor () -> Void)] = []

        func after(_ delay: TimeInterval, _ body: @escaping @MainActor () -> Void) {
            pending.append((now + delay, body))
        }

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
        navigator.after = { clock.after($0, $1) }
        host.navigator = navigator
        return navigator
    }

    /// A round face 48 pt across, the large face's plain size, `x` points
    /// right of the reticle.
    private func face(_ id: String, _ x: CGFloat) -> MapFocusPick.Candidate {
        MapFocusPick.Candidate(id: id, centre: CGPoint(x: 200 + x, y: 300), outline: .circle(radius: 24))
    }

    /// How far its centre may stand and reach the ring.
    private var reach: CGFloat { 24 + MapFocusViewfinder.standard.reach }

    // MARK: - The speed

    /// The way over the window, and nothing once the finger is still: no
    /// camera change comes then.
    @Test func theSpeedIsTheWayOverTheWindowAndFallsToNothingWhenStill() {
        var pace = MapLivePace(window: 0.1)
        for step in 1...20 { pace.moved(5, at: Double(step) * 0.01) }
        #expect(abs(pace.speed(at: 0.2) - 500) < 1)
        #expect(pace.speed(at: 0.25) < 260)
        #expect(pace.speed(at: 0.31) == 0)
    }

    /// Slow only at two looks running; fast past the other speed; between
    /// them, neither.
    @Test func slowTakesTwoLooksAndTheTwoSpeedsLeaveAGap() {
        func speeds(_ perSecond: [Double]) -> [MapLivePace.Speed] {
            var pace = MapLivePace(window: 0.1)
            return perSecond.enumerated().map { index, speed in
                let time = Double(index + 1)
                pace.moved(speed * 0.1, at: time)
                return pace.look(at: time, slow: 250, close: 650)
            }
        }
        #expect(speeds([100, 100, 100]) == [.between, .slow, .slow])
        #expect(speeds([100, 300, 100, 100]) == [.between, .between, .between, .slow])
        #expect(speeds([650, 700, 249]) == [.between, .fast, .between])
    }

    // MARK: - The looks

    private func preview(_ clock: Clock, on: Bool = true) -> MapLivePreview {
        let preview = MapLivePreview(now: { clock.now }, after: { clock.after($0, $1) })
        preview.isEnabled = { on }
        return preview
    }

    /// A finger holding the map still: slow at the second look, and the looks
    /// stop with the finger.
    @Test func aStillFingerIsSlowAtTheSecondLookAndTheLooksEndWithIt() {
        let clock = Clock(), preview = preview(clock)
        var looks: [MapLivePace.Speed] = []
        preview.onLook = { looks.append($0) }
        #expect(preview.begin())
        clock.run(until: 0.11)
        #expect(looks == [.between, .slow])
        preview.end()
        clock.run(until: 1)
        #expect(looks.count == 2 && !preview.isLooking)
        #expect(preview.takeRestLook() && !preview.takeRestLook(), "the rest looks once")
    }

    /// A drag begun again before the last look fell due runs one set of
    /// looks, not two.
    @Test func aNewDragRunsOneSetOfLooks() {
        let clock = Clock(), preview = preview(clock)
        var looks = 0
        preview.onLook = { _ in looks += 1 }
        _ = preview.begin()
        clock.run(until: 0.02)
        preview.end()
        _ = preview.begin()
        #expect(!preview.takeRestLook(), "a new drag: the rest owes nothing")
        clock.run(until: 0.121)
        #expect(looks == 2)
    }

    /// Off: no look, and nothing owed to the rest.
    @Test func withTheFlagOffNothingRuns() {
        let clock = Clock(), preview = preview(clock, on: false)
        var looks = 0
        preview.onLook = { _ in looks += 1 }
        #expect(!preview.begin())
        preview.moved(10)
        preview.end()
        clock.run(until: 1)
        #expect(looks == 0 && !preview.isLooking && !preview.takeRestLook())
    }

    /// A long press takes the map to its own post, the finger still down: no
    /// look gives that post up on the way, and the rest judges nothing.
    @Test func theAppsOwnTripEndsTheLooksAndOwesNothing() {
        let clock = Clock(), preview = preview(clock)
        var looks = 0
        preview.onLook = { _ in looks += 1 }
        _ = preview.begin()
        clock.run(until: 0.06)
        preview.end()
        preview.cancel()
        // The finger's own lift, later.
        preview.end()
        clock.run(until: 1)
        #expect(looks == 1 && !preview.isLooking && !preview.takeRestLook())
    }

    // MARK: - What a look leaves open

    /// The post on the reticle opens once the map is slow, never before.
    @Test func thePostOnTheReticleOpensOnceTheMapIsSlow() {
        let host = Host(), clock = Clock(), nav = navigator(host, clock)
        host.candidates = [face("on", 10), face("off", reach + 1)]
        nav.viewerMoved()
        nav.looked(.fast)
        nav.looked(.between)
        #expect(nav.mode.isFree)
        nav.looked(.slow)
        #expect(!nav.mode.isFree && nav.focusID == "on")
        nav.looked(.slow)
        #expect(host.heard == ["-", "on"], "one change each, no flicker")
    }

    /// Open, it bears a faster map, and stands farther past the reticle than
    /// at rest; past either, it closes.
    @Test func anOpenPreviewStaysThroughTheGapAndClosesPastIt() {
        let host = Host(), clock = Clock(), nav = navigator(host, clock)
        host.candidates = [face("on", 0)]
        nav.viewerMoved()
        nav.looked(.slow)
        host.candidates = [face("on", reach + MapFreeNav.liveKeepMargin - 1)]
        nav.looked(.between)
        #expect(!nav.mode.isFree, "within the margin, the map not slow")
        host.candidates = [face("on", reach + MapFreeNav.liveKeepMargin + 1)]
        nav.looked(.between)
        #expect(nav.mode.isFree, "clearly out of the reticle")
        host.candidates = [face("on", 0)]
        nav.looked(.slow)
        nav.looked(.fast)
        #expect(nav.mode.isFree && host.heard == ["-", "on", "-", "on", "-"])
    }

    /// Another takes over only clearly nearer, and only with the map slow.
    @Test func anotherTakesOverClearlyNearerAndSlow() {
        let host = Host(), clock = Clock(), nav = navigator(host, clock)
        host.candidates = [face("first", 0)]
        nav.viewerMoved()
        nav.looked(.slow)
        host.candidates = [face("first", -20), face("next", 10)]
        nav.looked(.slow)
        #expect(nav.focusID == "first", "10 pt nearer: not clearly")
        host.candidates = [face("first", -30), face("next", 10)]
        nav.looked(.between)
        #expect(nav.focusID == "first", "clearly, but the map is not slow")
        nav.looked(.slow)
        #expect(nav.focusID == "next" && !nav.mode.isFree)
        #expect(host.heard == ["-", "first", "next"], "straight from one to the other")
    }

    /// The map not slow, the open post gone and another on the reticle: it
    /// closes, and the other waits.
    @Test func aPostGoneClosesEvenWithAnotherOnTheReticle() {
        let host = Host(), clock = Clock(), nav = navigator(host, clock)
        host.candidates = [face("first", 0)]
        nav.viewerMoved()
        nav.looked(.slow)
        host.candidates = [face("first", -100), face("next", 0)]
        nav.looked(.between)
        #expect(nav.mode.isFree)
        nav.looked(.slow)
        #expect(nav.focusID == "next")
    }

    // MARK: - The lift

    /// The glide leaves it on the reticle: it stays, with no change told —
    /// never closed and opened again.
    @Test func theLiftKeepsAnOpenPreviewTheGlideLeavesOnTheReticle() {
        let host = Host(), clock = Clock(), nav = navigator(host, clock)
        host.candidates = [face("on", 30)]
        nav.viewerMoved()
        nav.looked(.slow)
        #expect(nav.carryThroughLift(glide: CGVector(dx: -25, dy: 0)) == "on")
        #expect(host.heard == ["-", "on"])
    }

    /// The glide carries another onto it: straight to that one; none: free.
    @Test func theLiftGoesToWhatTheGlideBrings() {
        let host = Host(), clock = Clock(), nav = navigator(host, clock)
        host.candidates = [face("on", 0), face("next", 100)]
        nav.viewerMoved()
        nav.looked(.slow)
        #expect(nav.carryThroughLift(glide: CGVector(dx: -100, dy: 0)) == "next")
        #expect(host.heard == ["-", "on", "next"])
        #expect(nav.carryThroughLift(glide: CGVector(dx: 300, dy: 0)) == nil)
        #expect(nav.mode.isFree)
    }

    /// Where the glide goes is still to be decided: the open preview stays if
    /// the free glide leaves it on the reticle, closes if not, and no other is
    /// heard ahead of the decision.
    @Test func anUndecidedLiftKeepsOrClosesAndHearsNoOther() {
        let host = Host(), clock = Clock(), nav = navigator(host, clock)
        host.candidates = [face("on", 0), face("next", 160)]
        nav.viewerMoved()
        nav.looked(.slow)
        nav.keepThroughUndecidedLift(glide: CGVector(dx: -20, dy: 0))
        #expect(nav.focusID == "on" && !nav.mode.isFree)
        nav.keepThroughUndecidedLift(glide: CGVector(dx: -160, dy: 0))
        #expect(nav.mode.isFree && host.heard == ["-", "on", "-"], "closed, the next one not heard")
        nav.keepThroughUndecidedLift(glide: .zero)
        #expect(nav.mode.isFree, "a free map stays free")
    }
}
