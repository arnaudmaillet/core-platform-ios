import LaunchArguments
import UIKit

/// How a flight lands on its source: the TRAVEL and the BOUNCE, apart (#2646).
///
/// ⚠️ ONE SPRING ON A FRAME OVERSHOOTS EACH AXIS BY ITS OWN TRAVEL. The return
/// used to fly the card's frame home on the flight's spring (damping 0.82), and
/// a spring overshoots by a share of the distance each value travels, not of
/// the size it lands at. A portrait page (402 × 874) landing on a 48 pt face
/// travels 354 pt across and 826 pt down, so the same 1.1 % overshoot took
/// 3.9 pt off the width and 9.1 pt off the height: sampled at 44.1 × 38.8 on
/// the simulator, the round face read as an oval 1.13 times wider than tall
/// (78 % × 99 % on the owner's device). Every landing on a shape other than
/// the page's had it, less visibly: a portrait page always dipped more in
/// height.
///
/// So the two motions are separated, inside one animation of the flight's
/// duration, timed by the hero's cubic (`HeroTiming`, #3005):
/// - **the travel** (every pose channel: frame, corner, chrome, picture, dim,
///   depth) takes the first `travelShare` of the progress and stops exactly on
///   the landing rect. Nothing passes it: the curve never goes past 1. With no
///   bounce it takes the whole landing and eases into place (`settles`);
/// - **the bounce** takes the rest: a uniform scale of the landed card (and its
///   shadow) around its centre, dipping to `1 - depth` and back to 1. Ring and
///   corners are inside the card, so they follow it, and the drawn shape is
///   the landing's own at every frame from the arrival on.
///
/// Until #3005 the zoom's landing ran its own cubic, fitted to an old
/// spring's rise, `(0.25, 0.35)/(0.05, 1)`: the travel arrived at 0.214 s of
/// 0.42 s, cut off at `arrival` while still moving, and the card then sat
/// still until the hand-off — a burst and a dead stop. It lands on
/// `HeroTiming` now, every leg's one curve.
///
/// ⚠️ A CUBIC, NOT A SPRING, AND KEYFRAMES. Travel and bounce are keyframes of
/// the enclosing animation (duration 0 inherits it), so the tap-back's property
/// animator scrubs, pauses and reverses them with everything else and a caught
/// flight continues them. Keyframes nested in a SPRING animator are not timed
/// by the spring: filmed on the simulator, the travel arrived at 0.32 s instead
/// of 0.21 and the bounce was squeezed into its last 60 ms. Under a cubic the
/// keyframes ride the cubic.
///
/// The text window's close lands the same way, on its own fit
/// (`RevealLanding`, #2653).
///
/// ⚠️ NO DIP SINCE #2934 (the owner's device check, 2026-12-14: on a map
/// face "the card lands on a rect smaller than the face, then the face jumps
/// bigger", read as the wrong card). The dip was the card scaled to 0.92 of
/// its landing — 0.87 on a flung release, measured 0.92 at frame 59 of a
/// scripted grab on the simulator, the face's record 146.7 × 183.3 all
/// along — then back: a size the face never has, at the hand-off. A landing
/// arrives on its source at its size and corner and rests there, as the
/// present arrives on its page (`HeroTiming`) — unless its source asks.
///
/// ⚠️ A SOURCE MAY ASK FOR THE BOUNCE (#3006, the owner 2026-12-17: "a small
/// bounce on the way back, off by default, on for the map's annotations"):
/// `ZoomTransitionSource.zoomLanding` `.bounces` — the map's faces. Shallow,
/// `heroDip` (4.5 %, not #2934's 8 %), and the hand-off waits for the card
/// back at EXACTLY its size: the end of the tap-back's animation, and a
/// tenth of a point for a released grab's settle watch (at a point, a 48 pt
/// face was handed over at 0.98 of its size).
struct ZoomLandingBounce: Equatable, Sendable {
    /// ⚠️ THE ONE CONSTANT. How far a landing dips below its own size, at a
    /// tap: none (#2934) — it was 0.08. Relative to the landing size, never
    /// to the travel, so every source and every page shape lands the same.
    static let dip: CGFloat = 0
    /// The deepest any landing may dip.
    static let deepestDip: CGFloat = 0.13
    /// How far a landing dips under its source's size when the source asks
    /// for a bounce (`HeroLanding.bounces`, #3006): 0.955 of it, 8 pt on the
    /// heard face; a small face dips `bounceMinPoints` instead.
    static let standardHeroDip: CGFloat = 0.045
    /// `standardHeroDip`, or DEBUG's `-hero-landing-dip <depth>` (0…0.13; 0
    /// turns the bounce off), to tune on the device.
    static let heroDip: CGFloat = {
        #if DEBUG
        if let trial = LaunchArgument.heroLandingDip.doubleValue(), (0...0.13).contains(trial) { return CGFloat(trial) }
        #endif
        return standardHeroDip
    }()
    /// The extra dip per unit of spring velocity past a tap-back's own
    /// push-off: none (#2934) — a flick lands like a tap.
    static let dipPerVelocity: CGFloat = 0
    /// A tap-back's push-off, the velocity that earns exactly `dip` (the text
    /// window's, `RevealLanding`). A slower release does not dip less: a grab
    /// let go gently still lands like a tap.
    static let tapVelocity: CGFloat = 0.6
    /// The share of the progress the travel takes when the landing bounces
    /// (and the text window's, `RevealLanding`): the bounce has the rest.
    static let arrival: CGFloat = 0.9
    /// Where in the bounce the dip bottoms out: 36 ms after the arrival.
    static let bottomShare: CGFloat = 0.45
    /// Straight pieces per half of the bounce: a curve to the eye at this size.
    static let stepsPerHalf = 6

    /// How far below 1 the landed card dips. Zero: no bounce.
    let depth: CGFloat
    /// The share of the progress the travel takes: `arrival` (the card then
    /// rests on the landing, or bounces), or the whole landing.
    let travelShare: CGFloat

    /// No bounce, the travel arriving at `arrival` and resting there: the
    /// text window's landing (`RevealLanding`).
    static let none = ZoomLandingBounce(depth: 0)

    /// No bounce, the travel taking the whole landing and easing into place
    /// on the hero's curve (#3005): every zoom hero's landing. Cut off at
    /// `arrival`, the travel reached its target still moving and stopped
    /// dead there.
    static let settles = ZoomLandingBounce(depth: 0, travelShare: 1)

    /// The zoom hero's landing on a source of `size` that asks for `landing`:
    /// for `.bounces`, a bounce `depth` deep (`heroDip`) and at least
    /// `bounceMinPoints`, its travel arriving at `bounceArrival`, over
    /// `bounceStretch` times the hero's duration (`durationScale`); else —
    /// and under Reduce Motion — `settles`.
    ///
    /// ⚠️ TUNED ON THE OWNER'S DEVICE (#3006, 2026-12-18). On the hero's
    /// quick 0.3 s curve, a bounce in the last tenth of the progress was over
    /// in a few frames, and 4.5 % of a 48 pt face is two points, unseen. A
    /// bouncing landing now runs 1.5 times longer, its bounce rides the last
    /// quarter of the curve — the slow tail, so it slows with the landing —
    /// and dips 5 pt at least, whatever the face's size.
    ///
    /// ⚠️ AND THE TRAVEL ARRIVES NO FASTER THAN THE BOUNCE CARRIES IT ON
    /// (#3063, the owner's device, 2026-12-21): `start` is where the card
    /// leaves from, and the travel arrives late enough on the curve
    /// (`carriedArrival`) — `bounceArrival` at the earliest.
    static func landing(
        _ landing: HeroLanding, reducesMotion: Bool, from start: CGRect = .null, onto end: CGRect = .zero,
        depth: CGFloat = ZoomLandingBounce.heroDip
    ) -> ZoomLandingBounce {
        guard landing == .bounces, !reducesMotion, depth > 0 else { return .settles }
        // The same dip TO THE EYE on every face: a share of a 48 pt face is
        // two points, unseen, where the big face dips seven.
        let side = min(end.width, end.height)
        let felt = side > 0 ? max(depth, bounceMinPoints / side) : depth
        let carried = carriedArrival(from: start, onto: end, depth: min(felt, deepestDip))
        return ZoomLandingBounce(depth: felt, travelShare: min(max(bounceArrival, carried), latestArrival))
    }

    /// The latest a bouncing travel may arrive: the bounce keeps a share.
    static let latestArrival: CGFloat = 0.99

    /// The progress at which a travel from `start` onto `end` must arrive so
    /// that no edge of the card arrives faster than the bounce then carries it
    /// on: the card flows into the dip instead of stopping in one frame. 0
    /// without a start.
    ///
    /// ⚠️ THE TRAVEL IS LINEAR IN THE PROGRESS, so it arrives at the speed of
    /// the hero's curve at `travelShare`, which at 0.75 is still quick (#3063,
    /// the owner's 60 fps film: a heard face's close dropped ~50 pt of height
    /// in the frame before it reached the face, then stopped — read as the
    /// face appearing in one frame, a size and a crop too big). The dip's
    /// edges leave the arrival at `depth × half × π/2 / bottomShare` per unit
    /// of the bounce's span, an edge's travel at `travel / travelShare`: they
    /// are equal at `ratio / (1 + ratio)`. Both ride the same curve, so equal
    /// in progress is equal on the screen, whatever the hand's velocity.
    static func carriedArrival(from start: CGRect, onto end: CGRect, depth: CGFloat) -> CGFloat {
        guard !start.isNull, depth > 0, end.width > 0, end.height > 0 else { return 0 }
        let leaving = depth * CGFloat.pi / 2 / bottomShare
        let edges: [(travel: CGFloat, half: CGFloat)] = [
            (abs(start.minX - end.minX), end.width / 2), (abs(start.maxX - end.maxX), end.width / 2),
            (abs(start.minY - end.minY), end.height / 2), (abs(start.maxY - end.maxY), end.height / 2)
        ]
        let ratio = edges.map { $0.travel / ($0.half * leaving) }.max() ?? 0
        return ratio / (1 + ratio)
    }

    /// The least a bouncing landing dips, in points.
    static let bounceMinPoints: CGFloat = {
        #if DEBUG
        if let trial = LaunchArgument.heroBounceMinPoints.doubleValue(), (0...20).contains(trial) { return CGFloat(trial) }
        #endif
        return 5
    }()

    /// The progress a BOUNCING zoom landing's travel takes at the earliest:
    /// the bounce rides the rest, the curve's slow tail, so it slows with the
    /// landing. A long travel arrives later (`carriedArrival`, #3063).
    static let bounceArrival: CGFloat = {
        #if DEBUG
        if let trial = LaunchArgument.heroBounceShare.doubleValue(), (0.5...0.95).contains(trial) { return CGFloat(trial) }
        #endif
        return 0.75
    }()

    /// How much longer than `HeroTiming.duration` a bouncing landing runs, so
    /// the bounce has time at the landing's own pace.
    static let bounceStretch: Double = {
        #if DEBUG
        if let trial = LaunchArgument.heroBounceStretch.doubleValue(), (1...3).contains(trial) { return trial }
        #endif
        return 1.5
    }()

    /// The landing animator's duration factor: stretched only when it bounces.
    var durationScale: Double { depth > 0 && travelShare < 1 ? Self.bounceStretch : 1 }

    init(depth: CGFloat, travelShare: CGFloat = ZoomLandingBounce.arrival) {
        self.depth = min(max(depth, 0), Self.deepestDip)
        self.travelShare = min(max(travelShare, 0.5), 1)
    }

    /// The bounce a landing seeded with `springVelocity` earns. Reduce Motion
    /// gets none.
    init(springVelocity: CGFloat, reducesMotion: Bool) {
        guard !reducesMotion else { self.init(depth: 0); return }
        let extra = max(springVelocity - Self.tapVelocity, 0) * Self.dipPerVelocity
        self.init(depth: Self.dip + extra)
    }

    /// Timing parameters for a landing curve: a transition's own fit to its
    /// old spring (`RevealLanding.curve`, #2653). The zoom hero lands on
    /// `HeroTiming`.
    @MainActor static func timing(_ curve: (CGPoint, CGPoint)) -> UICubicTimingParameters {
        UICubicTimingParameters(controlPoint1: curve.0, controlPoint2: curve.1)
    }

    /// `curve` at `time` (0…1 of the duration): the progress the keyframes
    /// are at (`HeroTiming.progress`).
    static func progress(atTime time: CGFloat, curve: (CGPoint, CGPoint)) -> CGFloat {
        HeroTiming.progress(atTime: time, curve: curve)
    }

    /// How far home the travel is at the landing's `progress`: 1 from
    /// `travelShare` on.
    func travel(atProgress progress: CGFloat) -> CGFloat {
        min(max(progress / travelShare, 0), 1)
    }

    /// The uniform scale of the landed card at `progress`: 1 until the
    /// arrival, `1 - depth` at the bottom, 1 again at the end. What the
    /// keyframes draw, in straight pieces.
    func scale(atProgress progress: CGFloat) -> CGFloat {
        guard depth > 0, travelShare < 1, progress > travelShare else { return 1 }
        return 1 - depth * Self.shape(min((progress - travelShare) / (1 - travelShare), 1))
    }

    /// The bounce's profile over its own span, 0 → 1 → 0: leaving the arrival
    /// still moving (a sine's quarter, so the card carries on into its
    /// socket), level at the bottom, back to rest at the end (a cosine's half).
    static func shape(_ share: CGFloat) -> CGFloat {
        if share <= bottomShare {
            return sin(.pi / 2 * share / bottomShare)
        }
        return (1 + cos(.pi * (share - bottomShare) / (1 - bottomShare))) / 2
    }

    struct Keyframe: Equatable, Sendable {
        let start: Double
        let duration: Double
        let scale: CGFloat
    }

    /// The bounce as keyframes of the landing animation: each one ends on the
    /// scale `scale(atProgress:)` gives at its end. Empty without a bounce.
    var keyframes: [Keyframe] {
        guard depth > 0, travelShare < 1 else { return [] }
        let span = 1 - travelShare
        let bottom = Self.bottomShare
        let marks = (0...Self.stepsPerHalf).map { bottom * CGFloat($0) / CGFloat(Self.stepsPerHalf) }
            + (1...Self.stepsPerHalf).map { bottom + (1 - bottom) * CGFloat($0) / CGFloat(Self.stepsPerHalf) }
        return zip(marks, marks.dropFirst()).map { from, to in
            Keyframe(
                start: Double(travelShare + span * from),
                duration: Double(span * (to - from)),
                scale: 1 - depth * Self.shape(to)
            )
        }
    }

    /// The landing's keyframes, from inside its animation block: `travel` over
    /// the first `travelShare` of the progress, then `scale` handed each bounce
    /// keyframe's uniform scale to draw. The zoom card (`ZoomFlight.land`) and
    /// the text window (`RevealLanding.land`, #2653) both land through it.
    @MainActor
    func land(travel: @escaping () -> Void, scale apply: @escaping (CGFloat) -> Void) {
        let keyframes = keyframes
        UIView.animateKeyframes(withDuration: 0, delay: 0, options: [.calculationModeLinear]) {
            UIView.addKeyframe(
                withRelativeStartTime: 0, relativeDuration: Double(travelShare), animations: travel
            )
            for key in keyframes {
                UIView.addKeyframe(withRelativeStartTime: key.start, relativeDuration: key.duration) {
                    apply(key.scale)
                }
            }
        }
    }
}

extension ZoomFlight {
    /// The landing, from inside its animation block — the tap-back's property
    /// animator, a released grab's, a caught flight's continuation, all timed
    /// by `HeroTiming`: `travel` poses the landed state over the first
    /// `travelShare` of the progress, and the card and its shadow dip and
    /// come back over the rest, if it bounces.
    ///
    /// The scale rides `transform`, which no pose writes; the grab's give
    /// (`GrabDeformation`) is additive in the render tree and composes with it.
    /// It ends at identity, so the hold over the landing and the hand-off see
    /// the card exactly at the landing rect.
    func land(with bounce: ZoomLandingBounce, travel: @escaping () -> Void) {
        let card = card, shadow = shadow
        bounce.land(travel: travel) { scale in
            let transform = CGAffineTransform(scaleX: scale, y: scale)
            card.transform = transform
            shadow.transform = transform
        }
    }
}
