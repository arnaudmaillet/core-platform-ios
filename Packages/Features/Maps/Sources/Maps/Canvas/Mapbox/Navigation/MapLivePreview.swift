import Foundation
import LaunchArguments

// The preview under the finger (#3249, behind `-map-live-preview`, off by
// default). Today a finger holds it back: nothing is heard till the lift,
// even with the map still and the reticle right on a post. On, the post on
// the reticle is heard once the map moves slowly enough, finger down or not:
//
// - it opens under `slowSpeed`, held for a look (`lookInterval`), and closes
//   past `closeSpeed`: the gap between the two is what stops it flickering;
// - under the finger it stays on its post, over neighbours that do not move
//   (`MapFacesScene.heardFloats`); at the lift it drifts to the centre and
//   they make room, as today;
// - it leaves once its post stands `keepMargin` past the reticle, and another
//   takes over when clearly nearer, the map slow;
// - a new drag no longer closes it at once: the same rules decide.
//
// Who picks does not change: `MapFocusNavigator`, in the viewfinder (#3067).
// This file is its eye on the map's speed, and its looks while the finger is
// down. A zoom, a rotation or a fling frees the map as today.

extension MapFreeNav {
    /// Under this speed of the map on the screen, in points a second, the
    /// post on the reticle opens under the finger. DEBUG: `-map-live-slow`.
    static let liveSlowSpeed = tuned(LaunchArgument.mapLiveSlow, shipped: 250)
    /// Past this one, it closes. DEBUG: `-map-live-close`.
    static let liveCloseSpeed = max(tuned(LaunchArgument.mapLiveClose, shipped: 650), liveSlowSpeed)
    /// How far past the reticle its post may stand and stay open under the
    /// finger, in points — at rest, `MapFocusViewfinder.keepMargin`. DEBUG:
    /// `-map-live-margin`.
    static let liveKeepMargin = CGFloat(tuned(LaunchArgument.mapLiveMargin, shipped: 20))
    /// The speed is the map's way over this long: a finger's small stops and
    /// starts do not show in it.
    static let liveSpeedWindow: TimeInterval = 0.1
    /// Between two looks under the finger: slow at two running, it opens.
    static let liveLookInterval: TimeInterval = 0.05
}

/// How fast the map goes under the finger: its way on the screen over the
/// last `window`. Pure — and right with no camera change at all, which is how
/// a still finger looks.
struct MapLivePace: Equatable {
    enum Speed: Equatable {
        /// Slow for two looks running: a post may open, or take over.
        case slow
        /// Neither: what is open stays, nothing opens.
        case between
        /// Too fast to read a preview: it closes.
        case fast
    }

    let window: TimeInterval
    private var steps: [Step] = []
    private var wasSlow = false

    init(window: TimeInterval = MapFreeNav.liveSpeedWindow) { self.window = window }

    private struct Step: Equatable {
        let at: TimeInterval
        let way: Double
    }

    /// The map moved `way` points on the screen.
    mutating func moved(_ way: Double, at time: TimeInterval) {
        steps.append(Step(at: time, way: way))
        steps.removeAll { $0.at <= time - window }
    }

    /// The map's speed at `time`, in points a second.
    func speed(at time: TimeInterval) -> Double {
        steps.reduce(0) { $1.at > time - window ? $0 + $1.way : $0 } / window
    }

    /// One look.
    mutating func look(at time: TimeInterval, slow: Double, close: Double) -> Speed {
        let speed = speed(at: time)
        let isSlow = speed < slow
        defer { wasSlow = isSlow }
        guard !isSlow else { return wasSlow ? .slow : .between }
        return speed > close ? .fast : .between
    }
}

/// The looks while a finger drags the map, or holds it still. The navigator
/// decides at each (`MapFocusNavigator.looked`).
@MainActor
final class MapLivePreview {
    /// Whether the flag is on; read at each drag, so the switch acts at once.
    var isEnabled: () -> Bool = { DebugFlags.isOn("-map-live-preview") }
    /// A finger is down and the looks run.
    private(set) var isLooking = false
    /// A look's answer.
    var onLook: ((MapLivePace.Speed) -> Void)?
    /// The finger lifted since the last look: the rest looks once more.
    private(set) var owesRestLook = false
    private var pace = MapLivePace()
    private var run = 0
    private let now: () -> TimeInterval
    private let after: (TimeInterval, @escaping @MainActor () -> Void) -> Void

    /// The clock and the scheduler: injected by the tests.
    init(
        now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        after: @escaping (TimeInterval, @escaping @MainActor () -> Void) -> Void = { delay, body in
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { MainActor.assumeIsolated { body() } }
        }
    ) {
        self.now = now
        self.after = after
    }

    /// A finger takes the map: the looks begin. False with the flag off.
    func begin() -> Bool {
        guard isEnabled() else { return false }
        guard !isLooking else { return true }
        isLooking = true
        owesRestLook = false
        pace = MapLivePace()
        run += 1
        lookLater(run)
        return true
    }

    /// The map moved `way` points on the screen.
    func moved(_ way: Double) {
        guard isLooking else { return }
        pace.moved(way, at: now())
    }

    /// The finger lifted, or another gesture took the map.
    func end() {
        if isLooking { owesRestLook = true }
        isLooking = false
    }

    /// The app takes the map itself, to a post it chose: no look more, not
    /// even the rest's — it would judge a post the finger did not leave.
    func cancel() {
        isLooking = false
        owesRestLook = false
    }

    /// Whether the map, at rest, must look at the preview left open by the
    /// finger: once.
    func takeRestLook() -> Bool {
        defer { owesRestLook = false }
        return owesRestLook
    }

    private func lookLater(_ run: Int) {
        after(MapFreeNav.liveLookInterval) { [weak self] in
            guard let self, isLooking, self.run == run else { return }
            onLook?(pace.look(at: now(), slow: MapFreeNav.liveSlowSpeed, close: MapFreeNav.liveCloseSpeed))
            lookLater(run)
        }
    }
}
