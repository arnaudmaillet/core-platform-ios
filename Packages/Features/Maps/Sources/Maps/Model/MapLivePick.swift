import CoreGraphics
import CoreModels
import Foundation
import LaunchArguments
import QuartzCore

/// The featured post's pick WHILE THE MAP MOVES (#2621, the owner,
/// 2026-11-29: the preview follows the map live at low speed). Pure: motion
/// samples, the fingers, the candidates and the clock in; keep, pick or fold
/// out.
///
/// - **Slow, it follows.** Below `speedThreshold`, the pick runs live —
///   with the finger lifted (a glide, an animation) at once; with a finger
///   on the map once it has stayed slow for `fingerDwell` (held still, or
///   dragging gently), so a drag turning round does not pick as it passes
///   through zero.
/// - **Hysteresis.** Another candidate takes the slot only when it is nearer
///   the open part's centre by more than `swapGive` and stays the nearest for
///   `swapDwell`: no ping-pong between neighbours. With nothing featured, or
///   the featured marker gone from the open part, the nearest takes it at once.
/// - **Fast, or zooming, nothing new.** Above the threshold, during a pinch or
///   while the zoom changes: no pick. The open preview stays while its marker
///   is in the open part and folds only when it leaves it.
/// - **A glide slowing down** picks again as it crosses the threshold, not
///   at the rest.
/// - **At rest** the rest pick runs, as before (`MapCentrePick`,
///   `MapRestPick`): `end()` hands over to it.
///
/// The clip plays while the map is slow (`isSlow`) and holds on a fast move.
struct MapLivePick<ID: Equatable> {
    /// Its tuning, in one place — the owner sets it on the device
    /// (`-map-live-pick-speed <pt/s>`).
    struct Constants: Equatable {
        /// Below this speed of the map under its centre, in points per
        /// second, the pick follows the map.
        var speedThreshold: CGFloat = 250
        /// How long a finger on the map stays slow before the pick runs.
        var fingerDwell: TimeInterval = 0.15
        /// How much nearer a candidate must be to take the slot while the map
        /// moves — more than the rest pick's (`MapCentrePick.give`, 18 pt).
        var swapGive: CGFloat = 32
        /// How long that candidate stays the nearest before it takes it.
        var swapDwell: TimeInterval = 0.12

        static var initial: Constants { Constants() }

        /// The initial tuning, its speed threshold from `-map-live-pick-speed
        /// <pt/s>` when one is passed (DEBUG builds).
        static func launch(arguments: [String] = ProcessInfo.processInfo.arguments) -> Constants {
            var constants = Constants.initial
            #if DEBUG
            if let speed = LaunchArgument.mapLivePickSpeed.doubleValue(in: arguments), speed > 0 {
                constants.speedThreshold = CGFloat(speed)
            }
            #endif
            return constants
        }
    }

    /// A marker standing in the open part, by its post, and how far its
    /// point is from the open part's centre.
    struct Candidate {
        var id: ID
        var distance: CGFloat
    }

    enum Decision: Equatable {
        /// Leave the featured post as it is (or none, if none is).
        case keep
        /// Feature this one.
        case pick(ID)
        /// Fold the featured post: its marker left the open part.
        case fold
    }

    let constants: Constants
    private let clock: () -> TimeInterval

    /// Whether the last sample was slow — under the threshold, not zooming:
    /// the clip plays. True until a sample says otherwise.
    private(set) var isSlow = true
    /// Whether the pick follows the map now.
    private(set) var picksLive = false
    /// Since when the map has been slow.
    private var slowSince: TimeInterval?
    /// The candidate nearer than the featured one by more than the give, and
    /// since when.
    private var challenger: (id: ID, since: TimeInterval)?

    init(constants: Constants = .launch(), clock: @escaping () -> TimeInterval = { CACurrentMediaTime() }) {
        self.constants = constants
        self.clock = clock
    }

    /// The map starts moving: nothing is decided yet.
    mutating func begin() {
        isSlow = true
        picksLive = false
        slowSince = nil
        challenger = nil
    }

    /// The map rests: the rest pick takes over.
    mutating func end() {
        begin()
    }

    /// One frame's motion: whether the map is slow, and whether the pick
    /// follows it.
    mutating func observe(_ motion: MapMotionSample) {
        isSlow = !motion.isZooming && motion.speed < constants.speedThreshold
        guard isSlow else {
            slowSince = nil
            picksLive = false
            challenger = nil
            return
        }
        let now = clock()
        let since = slowSince ?? now
        slowSince = since
        picksLive = !motion.isFingerDown || now - since >= constants.fingerDwell
    }

    /// What the featured post does this frame, after `observe(_:)`.
    ///
    /// - `candidates`: the markers in the open part that may be featured —
    ///   read only while `picksLive` (empty otherwise: none is needed).
    /// - `current`: the featured post; `currentVisible`: whether its marker
    ///   stands in the open part (while `picksLive`, the candidates say).
    mutating func decide(candidates: [Candidate], current: ID?, currentVisible: Bool) -> Decision {
        guard picksLive else {
            challenger = nil
            return current != nil && !currentVisible ? .fold : .keep
        }
        let best = candidates.min { $0.distance < $1.distance }
        guard let current, let kept = candidates.first(where: { $0.id == current }) else {
            // Nothing featured, or its marker left the open part: the nearest
            // takes the slot at once, or the slot empties.
            challenger = nil
            if let best { return .pick(best.id) }
            return current == nil ? .keep : .fold
        }
        guard let best, best.id != current, best.distance + constants.swapGive < kept.distance else {
            challenger = nil
            return .keep
        }
        let now = clock()
        guard let challenger, challenger.id == best.id else {
            self.challenger = (best.id, now)
            return .keep
        }
        guard now - challenger.since >= constants.swapDwell else { return .keep }
        self.challenger = nil
        return .pick(best.id)
    }

    /// `observe(_:)`, then `decide(candidates:current:currentVisible:)`.
    mutating func decide(
        _ motion: MapMotionSample, candidates: [Candidate], current: ID?, currentVisible: Bool
    ) -> Decision {
        observe(motion)
        return decide(candidates: candidates, current: current, currentVisible: currentVisible)
    }
}

// MARK: - On the map

/// What the live pick reads and does on the map's screen
/// (`MapsViewController+LivePick`).
@MainActor
protocol MapLivePickHost: AnyObject {
    /// Whether the pick may run: the map in sight, no post opening or open.
    var livePickMayRun: Bool { get }
    /// The featured post, if any.
    var liveFeaturedID: PostID? { get }
    /// Whether the featured marker stands in the open part.
    var liveFeaturedIsVisible: Bool { get }
    /// The markers in the open part that may be featured, and their distance
    /// to its centre.
    func liveCandidates() -> [MapLivePick<PostID>.Candidate]
    /// Features `id`'s marker (nil: folds the featured one).
    func featureLive(_ id: PostID?)
    /// The map turned slow or fast: the clip plays or holds.
    func liveSpeedChanged()
}

/// The live pick on the map: each frame's motion, from the canvas, decided
/// (`MapLivePick`) and done (`MapLivePickHost`).
@MainActor
final class MapLivePickDriver {
    private weak var host: (any MapLivePickHost)?
    private(set) var pick: MapLivePick<PostID>
    /// The last frame's motion, while the map moves.
    private(set) var lastMotion: MapMotionSample?

    init(host: any MapLivePickHost, pick: MapLivePick<PostID> = MapLivePick()) {
        self.host = host
        self.pick = pick
    }

    /// Whether the clip may play while the map moves.
    var playsWhileMoving: Bool { pick.isSlow }

    /// The map starts moving.
    func begin() {
        pick.begin()
        lastMotion = nil
    }

    /// The map rests.
    func end() {
        pick.end()
        lastMotion = nil
    }

    /// One frame of the map's motion.
    func canvasMoved(_ motion: MapMotionSample) {
        lastMotion = motion
        guard let host, host.livePickMayRun else { return }
        let wasSlow = pick.isSlow
        pick.observe(motion)
        let current = host.liveFeaturedID
        // Fast, only whether the featured marker is still in sight is read.
        let visible = current != nil && !pick.picksLive && host.liveFeaturedIsVisible
        let decision = pick.picksLive
            ? pick.decide(candidates: host.liveCandidates(), current: current, currentVisible: true)
            : pick.decide(candidates: [], current: current, currentVisible: visible)
        switch decision {
        case .keep: break
        case .pick(let id): host.featureLive(id)
        case .fold: host.featureLive(nil)
        }
        if pick.isSlow != wasSlow { host.liveSpeedChanged() }
    }
}
