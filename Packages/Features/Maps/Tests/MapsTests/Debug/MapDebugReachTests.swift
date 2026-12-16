#if DEBUG
import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// The map's debug overlay (#2981), the swipe reach and the gesture
/// trace: what they show is the navigator's own step, and with them on the
/// navigator does exactly what it does with none.
@MainActor
struct MapDebugReachTests {
    // MARK: - A map for the navigator

    private final class Host: MapSnappedNavHost {
        var candidates: [MapSnappedPick.Candidate] = []
        var offscreen: [MapSnappedPick.Candidate] = []
        var snappedViewSide: CGFloat = 800
        var snappedFocusSpot = CGPoint(x: 200, y: 300)
        var snappedDefaultFocus: String?
        var snappedZoom = 14.0
        /// What the navigator did, in order.
        private(set) var calls: [String] = []

        func snappedCandidates() -> [MapSnappedPick.Candidate] { candidates }
        func snappedOffscreenCandidates() -> [MapSnappedPick.Candidate] { offscreen }
        func snappedChanged() { calls.append("changed") }
        func snappedGlide(to target: MapSnappedPick.Candidate) { calls.append("glide \(target.id)") }
        func snappedReachField(_ direction: CGVector) -> MapSnappedReach.Field? { nil }
        func snappedFetch(_ viewport: MapViewport, done: @escaping @MainActor ([MapSnappedReach.Post]) -> Void) {
            calls.append("fetch")
            done([])
        }
        func snappedIsOnScreen(_ post: MapSnappedReach.Post) -> Bool { true }
        func snappedFaceID(of post: MapSnappedReach.Post) -> String? { nil }
        func snappedScreenPoint(of post: MapSnappedReach.Post) -> CGPoint? { nil }
        func snappedRebound(_ direction: CGVector) { calls.append("rebound") }
        func snappedPanBegan() { calls.append("pan began") }
        func snappedPan(by delta: CGVector) { calls.append("pan") }
        func snappedPanEnded(velocity: CGVector) { calls.append("pan ended") }
        func snappedScrub(_ scrub: MapSnappedScrub?) { calls.append("scrub \(scrub?.target.id ?? "-")") }
        func snappedScrubEnded(commits: Bool) { calls.append("scrub ended \(commits)") }

        /// The faces round the focus at (200, 300): a dense patch, two
        /// near-equal neighbours below, one far to the left, none above the
        /// right half.
        static func dense() -> Host {
            let host = Host()
            host.candidates = [
                .init(id: "o", centre: CGPoint(x: 200, y: 300)),
                .init(id: "n", centre: CGPoint(x: 205, y: 190)),
                .init(id: "e", centre: CGPoint(x: 320, y: 310)),
                .init(id: "s1", centre: CGPoint(x: 190, y: 400)),
                .init(id: "s2", centre: CGPoint(x: 215, y: 405)),
                .init(id: "w", centre: CGPoint(x: 20, y: 290)),
                .init(id: "se", centre: CGPoint(x: 300, y: 420)),
            ]
            host.offscreen = [.init(id: "far", centre: CGPoint(x: -300, y: 120))]
            host.snappedDefaultFocus = "o"
            return host
        }

        /// The calls since `mark`.
        func calls(since mark: Int) -> [String] { Array(calls.dropFirst(mark)) }
    }

    private func navigator(_ host: Host) -> MapSnappedNavigator {
        let navigator = MapSnappedNavigator(host: host)
        navigator.now = { 0 }
        navigator.playHaptic = { _ in }
        navigator.after = { _, _ in }
        return navigator
    }

    /// The face a step's calls glided to; "reach" when the map reached
    /// farther (here: a rebound, no region to ask).
    private func landed(_ calls: [String]) -> String? {
        if calls.contains("rebound") { return "reach" }
        return calls.last { $0.hasPrefix("glide ") }.map { String($0.dropFirst("glide ".count)) }
    }

    // MARK: - The swipe reach

    /// What the overlay shows for each direction of the turn — every 5°,
    /// the arrows' eight among them — is where a flick that way lands:
    /// the same face, or the same reach farther.
    @Test func theReachInEveryDirectionIsTheNavigatorsOwnStep() {
        let host = Host.dense()
        let shown = navigator(host)
        let swept = MapDebugReach.sweep { shown.debugPick($0, candidates: host.candidates) }
        #expect(swept.arrows.count == 8)
        for degrees in stride(from: 0.0, to: 360, by: MapDebugReach.sampleStep) {
            let direction = MapDebugReach.direction(degrees: degrees)
            let pick = shown.debugPick(direction, candidates: host.candidates)
            let stepper = navigator(host)
            let mark = host.calls.count
            stepper.step(direction)
            #expect(landed(host.calls(since: mark)) == (pick.faceID ?? "reach"), "at \(degrees)°")
        }
        let reached = Set(swept.reached.map(\.id))
        #expect(reached.isSuperset(of: ["n", "e", "w"]), "a neighbour no direction reaches: \(reached)")
        #expect(!reached.contains("o"), "the focused face reached itself")
        #expect(swept.reached.reduce(0) { $0 + $1.span } <= 360)
    }

    /// After a step, a flick back retraces the trail (#2924): the overlay's
    /// pick for that way is the retrace, and the step goes there.
    @Test func theReachShowsTheTrailsWayBack() throws {
        let host = Host.dense()
        let stepper = navigator(host)
        stepper.step(CGVector(dx: 1, dy: 0))
        #expect(stepper.focusedID == "e")
        let back = CGVector(dx: -1, dy: 0)
        let pick = stepper.debugPick(back, candidates: host.candidates)
        guard case .retrace(let retrace, let drawn) = pick else {
            Issue.record("the way back is not the trail's: \(pick)")
            return
        }
        #expect(retrace.backwards && drawn?.id == "o")
        let swept = MapDebugReach.sweep { stepper.debugPick($0, candidates: host.candidates) }
        #expect(try #require(swept.reached.first { $0.id == "o" }).byTrail)
        let mark = host.calls.count
        stepper.step(back)
        #expect(landed(host.calls(since: mark)) == "o")
        // Back on it, the way forward is the trail's again.
        let ahead = MapDebugReach.sweep { stepper.debugPick($0, candidates: host.candidates) }
        #expect(try #require(ahead.reached.first { $0.id == "e" }).byTrail)
    }

    /// The ranking the trace shows is the step's: its first is the face a
    /// plain step lands on, ranked by where the corridor meets it (#2982).
    @Test func theTracesRankingLeadsWithTheStepsTarget() throws {
        let host = Host.dense()
        let navigator = navigator(host)
        let down = CGVector(dx: 0, dy: 1)
        let ranking = navigator.debugRanking(down, candidates: host.candidates)
        let first = try #require(ranking.first)
        #expect(first.candidate.id == navigator.plannedStep(down, candidates: host.candidates)?.id)
        #expect(ranking.count >= 2, "no runner-up for two near-equal faces below")
        #expect(first.stage == .corridor)
        let expected = MapSnappedCorridor.entry(
            of: first.candidate.aimFrame, from: CGPoint(x: 200, y: 300), way: down,
            halfWidth: navigator.tuning.corridorHalfWidth
        )
        #expect(first.key == expected)
    }

    // MARK: - Every layer on, the same map

    /// What the overlay reads at each of the navigator's events, every layer
    /// on: the whole turn's picks and the live ranking.
    private final class Reader: MapSnappedNavDebugObserving {
        weak var navigator: MapSnappedNavigator?
        let host: Host
        private(set) var events = 0
        init(host: Host) { self.host = host }

        func navigatorNoted(_ event: MapNavDebugEvent) {
            events += 1
            guard let navigator else { return }
            _ = MapDebugReach.sweep { navigator.debugPick($0, candidates: self.host.candidates) }
            _ = navigator.debugRanking(CGVector(dx: 0, dy: 1), candidates: host.candidates)
        }
    }

    /// One run of gestures: scrubs and releases, flicks, a way back, a free
    /// press and the rest after it. Returns the host's calls and the
    /// navigator's state at the end.
    private func run(observed: Bool) -> (calls: [String], focus: String?, behind: Int, events: Int) {
        let host = Host.dense()
        let navigator = navigator(host)
        let reader = Reader(host: host)
        if observed {
            reader.navigator = navigator
            navigator.debugObserver = reader
        }
        navigator.scrub(translation: CGVector(dx: 0, dy: -30), speed: 300)
        navigator.scrub(translation: CGVector(dx: 8, dy: -90), speed: 600)
        navigator.fingerLifted(translation: CGVector(dx: 8, dy: -130), speed: 600)
        navigator.scrub(translation: CGVector(dx: -40, dy: 0), speed: 100)
        navigator.fingerLifted(translation: CGVector(dx: -40, dy: 0), speed: 100)
        navigator.released(translation: CGVector(dx: 0, dy: 80), speed: 900)
        navigator.released(translation: CGVector(dx: -90, dy: 0), speed: 900)
        navigator.released(translation: CGVector(dx: 0, dy: 300), speed: 900)
        navigator.pressBegan(at: CGPoint(x: 100, y: 100))
        navigator.mapRested()
        navigator.released(translation: CGVector(dx: 70, dy: 0), speed: 900)
        return (host.calls, navigator.focusedID, navigator.trail.behind.count, reader.events)
    }

    @Test func everyLayerOnTheNavigatorDoesExactlyWhatItDoesWithNone() {
        let plain = run(observed: false)
        let observed = run(observed: true)
        #expect(observed.events > 0, "the overlay was told nothing")
        #expect(observed.calls == plain.calls)
        #expect(observed.focus == plain.focus && observed.behind == plain.behind)
    }
}
#endif
