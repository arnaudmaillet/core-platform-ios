import QuartzCore
import UIKit

/// What the swipe and the steps tell the heard pill (#2948), from the
/// canvas: the swipe's shown progress (#2931), its release, a step.
enum MapHeardPillCue: Equatable {
    case scrub(Double)
    case scrubEnded(commits: Bool)
    case stepped
}

// The heard pill follows the swipe (#2948, `MapHeardPillMotion`): it rides
// the heard face's live frame while the finger slides, leaves at the
// threshold's tick, comes back under it or on a short release, leaves at a
// step's start and arrives under the new heard face once the step has landed,
// the new person's words already in it.

extension MapsViewController {
    /// The canvas's swipe and steps reach the pill, once (`installMVPPeople`).
    func wireHeardPillMotion() {
        (canvas as? MapboxCanvas)?.onHeardPillCue = { [weak self] cue in self?.heardPillCue(cue) }
        if let pill = mvp.heardPill { wireHeardMenuLift(pill) }
    }

    func heardPillCue(_ cue: MapHeardPillCue) {
        switch cue {
        case .scrub(let progress):
            mvp.pillRider.follow(progress)
            playPill(mvp.pillMotion.scrub(progress))
        case .scrubEnded(let commits):
            let move = mvp.pillMotion.scrubEnded(commits: commits)
            // Short: the pill rewinds with the faces (#2931's 250 ms), riding
            // their frame back to rest.
            if !commits, mvp.pillMotion.phase == .rest { mvp.pillRider.rewind() } else { mvp.pillRider.stop() }
            playPill(move)
        case .stepped:
            mvp.pillRider.stop()
            playPill(mvp.pillMotion.stepStarted())
        }
    }

    /// Plays what the pill's motion answered.
    func playPill(_ move: MapHeardPillMotion.Move, then done: (() -> Void)? = nil) {
        guard let pill = mvp.heardPill else { return }
        #if DEBUG
        switch move {
        case .none, .follow: break
        default: print(String(format: "MAPMVP pill %.3f ", CACurrentMediaTime()) + "\(move) → \(mvp.pillMotion.phase)")
        }
        #endif
        pill.isUserInteractionEnabled = mvp.pillMotion.allowsMenu
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        switch move {
        case .none:
            done?()
        case .follow:
            mvp.pillRider.start { [weak self] progress in self?.ridePill(progress: progress) }
            done?()
        case .settle:
            done?()
        case .leave:
            pill.leave(reduceMotion: reduceMotion) { [weak self] in
                // Left: its ride's scale goes with it, unseen.
                if self?.mvp.pillMotion.phase != .leftAtThreshold { pill.transform = .identity }
                done?()
            }
        case .arrive(let riding):
            if let riding {
                ridePill(progress: riding)
                mvp.pillRider.start { [weak self] progress in self?.ridePill(progress: progress) }
            }
            if riding == nil {
                mvp.pillRider.hold(for: Self.pillHold) { [weak self] progress in self?.ridePill(progress: progress) }
            }
            pill.arrive(reduceMotion: reduceMotion) { [weak self] in
                guard let self else { return }
                pill.isUserInteractionEnabled = mvp.pillMotion.allowsMenu
                if mvp.pillMotion.allowsMenu { openPendingFaceMenu() }
                done?()
            }
        }
    }

    /// How long a pill at rest keeps to its face after it arrives or moves.
    static let pillHold: TimeInterval = 1

    /// One frame of the ride: the pill under the heard face where it is
    /// drawn now, at the swipe's eased progress — no fade. Under Reduce
    /// Motion it follows the face at its own size.
    func ridePill(progress: Double) {
        guard let pill = mvp.heardPill, let mapbox = canvas as? MapboxCanvas,
              let face = mapbox.heardFaceFrame else { return }
        let frame = Self.pillFrame(
            face: mapbox.mapView.convert(face.frame, to: view), size: pill.bounds.size, bounds: view.bounds,
            insets: chromeInsets
        )
        pill.center = CGPoint(x: frame.midX, y: frame.midY)
        let scale = UIAccessibility.isReduceMotionEnabled ? 1 : CGFloat(MapHeardPillMotion.scale(progress: progress))
        pill.transform = CGAffineTransform(scaleX: scale, y: scale)
    }
}

/// The pill's ride (#2948): a display link while the swipe scrubs, and for
/// the rewind of a short release. The progress reaches the pill through the
/// faces' own follow (`MapStepScrub.follow`), so the pill eases in step with
/// the face it rides; its place is read off the face each frame.
@MainActor
final class MapHeardPillRider {
    private var goal = 0.0
    private var value = 0.0
    private var velocity = 0.0
    private var rewinding: (from: Double, start: CFTimeInterval)?
    private var holdUntil: CFTimeInterval?
    private var last: CFTimeInterval?
    private var link: CADisplayLink?
    private var onFrame: ((Double) -> Void)?

    var isRunning: Bool { link != nil }

    /// The swipe's progress now: the ride eases toward it.
    func follow(_ progress: Double) {
        if link == nil, rewinding == nil { value = progress }
        goal = progress
        rewinding = nil
        holdUntil = nil
    }

    func start(_ onFrame: @escaping (Double) -> Void) {
        self.onFrame = onFrame
        guard link == nil else { return }
        let target = MapHeardPillRiderTick(self)
        let link = CADisplayLink(target: target, selector: #selector(MapHeardPillRiderTick.tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
        last = nil
    }

    /// At rest: the pill keeps to its face for `seconds` — the face's
    /// springs settle after an arrival (a heard media grows to its size),
    /// and a pill placed once would be left inside it.
    func hold(for seconds: Double, _ onFrame: @escaping (Double) -> Void) {
        guard rewinding == nil, link == nil || holdUntil != nil else { return }
        value = 0
        goal = 0
        velocity = 0
        holdUntil = CACurrentMediaTime() + seconds
        start(onFrame)
    }

    /// A short release: back to rest in the faces' rewind, then still.
    func rewind() {
        guard link != nil else { return }
        rewinding = (value, CACurrentMediaTime())
    }

    func stop() {
        link?.invalidate()
        link = nil
        rewinding = nil
        holdUntil = nil
        velocity = 0
        value = 0
        goal = 0
    }

    fileprivate func tick(_ now: CFTimeInterval) {
        defer { last = now }
        if let holdUntil {
            onFrame?(0)
            if now >= holdUntil { stop() }
            return
        }
        if let rewinding {
            guard let shown = MapStepScrub.rewound(from: rewinding.from, to: 0, elapsed: now - rewinding.start) else {
                onFrame?(0)
                return stop()
            }
            value = shown
        } else {
            (value, velocity) = MapStepScrub.follow(value: value, velocity: velocity, goal: goal, dt: now - (last ?? now))
        }
        onFrame?(value)
    }
}

/// The link's target, weak: a rider gone stops its link.
private final class MapHeardPillRiderTick: NSObject {
    weak var rider: MapHeardPillRider?
    init(_ rider: MapHeardPillRider) { self.rider = rider }
    @MainActor @objc func tick(_ link: CADisplayLink) {
        guard let rider else { return link.invalidate() }
        rider.tick(link.timestamp)
    }
}
