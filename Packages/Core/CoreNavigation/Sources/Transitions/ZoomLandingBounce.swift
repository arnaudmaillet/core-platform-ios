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
/// duration, timed by `curve`:
/// - **the travel** (every pose channel: frame, corner, chrome, picture, dim,
///   depth) takes the first `arrival` of the progress and stops exactly on the
///   landing rect. Nothing passes it: `curve` never goes past 1;
/// - **the bounce** takes the rest: a uniform scale of the landed card (and its
///   shadow) around its centre, dipping to `1 - depth` and back to 1. Ring and
///   corners are inside the card, so they follow it, and the drawn shape is
///   the landing's own at every frame from the arrival on.
///
/// `curve` is fitted to the old spring's rise (within 0.017 of the travel at
/// every instant) and reaches `arrival` at 0.214 s of 0.42 s, the instant that
/// spring first touched the landing, so the card gets home when it always did,
/// and the animation ends, and hands off, when it always did.
///
/// ⚠️ A CUBIC, NOT A SPRING, AND KEYFRAMES. Travel and bounce are keyframes of
/// the enclosing animation (duration 0 inherits it), so the tap-back's property
/// animator scrubs, pauses and reverses them with everything else and a caught
/// flight continues them. Keyframes nested in a SPRING animator are not timed
/// by the spring: filmed on the simulator, the travel arrived at 0.32 s instead
/// of 0.21 and the bounce was squeezed into its last 60 ms. Under a cubic the
/// keyframes ride the cubic, which is what `curve` and `arrival` are fitted to.
///
/// The text window's close lands the same way, on its own fit
/// (`RevealLanding`, #2653).
///
/// ⚠️ NO DIP SINCE #2934 (the owner's device check, 2026-12-14: on a map
/// face "the card lands on a rect smaller than the face, then the face jumps
/// bigger", read as the wrong card). The dip was the card scaled to 0.92 of
/// its landing — 0.87 on a flung release, measured 0.92 at frame 59 of a
/// scripted grab on the simulator, the face's record 146.7 × 183.3 all
/// along — then back: a size the face never has, at the hand-off. Every
/// landing now arrives on its source at its size and corner and rests
/// there, as the present arrives on its page (`ZoomFlight.springDamping`).
/// The split of travel and bounce stays: it is what lands the travel in the
/// target's own shape, and a depth asked for explicitly still draws.
struct ZoomLandingBounce: Equatable, Sendable {
    /// ⚠️ THE ONE CONSTANT. How far a landing dips below its own size, at a
    /// tap: none (#2934) — it was 0.08. Relative to the landing size, never
    /// to the travel, so every source and every page shape lands the same.
    static let dip: CGFloat = 0
    /// The deepest any landing may dip.
    static let deepestDip: CGFloat = 0.13
    /// The extra dip per unit of spring velocity past a tap-back's own
    /// push-off: none (#2934) — a flick lands like a tap.
    static let dipPerVelocity: CGFloat = 0
    /// A tap-back's push-off, the velocity that earns exactly `dip`. A slower
    /// release does not dip less: a grab let go gently still lands like a tap.
    static let tapVelocity: CGFloat = ZoomFlight.springVelocity
    /// The share of the progress the travel takes: `curve` reaches it at
    /// 0.214 s of 0.42 s.
    static let arrival: CGFloat = 0.9
    /// The landing's timing, as cubic control points: fast off the mark and
    /// level by the end, never past 1. The hand's release speed (≤ 3
    /// distances per second, 1.26 of the travel per flight) stays under the
    /// curve's own departure slope (1.4), so it deepens the dip instead.
    static let curve = (CGPoint(x: 0.25, y: 0.35), CGPoint(x: 0.05, y: 1))
    /// Where in the bounce the dip bottoms out: 36 ms after the arrival.
    static let bottomShare: CGFloat = 0.45
    /// Straight pieces per half of the bounce: a curve to the eye at this size.
    static let stepsPerHalf = 6

    /// How far below 1 the landed card dips. Zero: no bounce — the travel
    /// still arrives at `arrival` and the card rests on the landing.
    let depth: CGFloat

    static let none = ZoomLandingBounce(depth: 0)

    init(depth: CGFloat) {
        self.depth = min(max(depth, 0), Self.deepestDip)
    }

    /// The bounce a landing seeded with `springVelocity` earns. Reduce Motion
    /// gets none.
    init(springVelocity: CGFloat, reducesMotion: Bool) {
        guard !reducesMotion else { self.init(depth: 0); return }
        let extra = max(springVelocity - Self.tapVelocity, 0) * Self.dipPerVelocity
        self.init(depth: Self.dip + extra)
    }

    /// The landing's timing parameters, for every driver that lands.
    @MainActor static var timing: UICubicTimingParameters { timing(curve) }

    /// Timing parameters for a landing curve: `curve`, or a transition's own
    /// fit to its old spring (`RevealLanding.curve`, #2653).
    @MainActor static func timing(_ curve: (CGPoint, CGPoint)) -> UICubicTimingParameters {
        UICubicTimingParameters(controlPoint1: curve.0, controlPoint2: curve.1)
    }

    /// `curve` at `time` (0…1 of the duration): the progress the keyframes
    /// are at. What the timing parameters draw, for the tests and the notes.
    static func progress(atTime time: CGFloat, curve: (CGPoint, CGPoint) = ZoomLandingBounce.curve) -> CGFloat {
        let (first, second) = curve
        func point(_ share: CGFloat, _ near: CGFloat, _ far: CGFloat) -> CGFloat {
            let rest = 1 - share
            return 3 * rest * rest * share * near + 3 * rest * share * share * far + share * share * share
        }
        var low: CGFloat = 0, high: CGFloat = 1
        for _ in 0..<48 {
            let mid = (low + high) / 2
            if point(mid, first.x, second.x) < min(max(time, 0), 1) { low = mid } else { high = mid }
        }
        return point((low + high) / 2, first.y, second.y)
    }

    /// How far home the travel is at the landing's `progress`: 1 from the
    /// arrival on.
    func travel(atProgress progress: CGFloat) -> CGFloat {
        min(max(progress / Self.arrival, 0), 1)
    }

    /// The uniform scale of the landed card at `progress`: 1 until the
    /// arrival, `1 - depth` at the bottom, 1 again at the end. What the
    /// keyframes draw, in straight pieces.
    func scale(atProgress progress: CGFloat) -> CGFloat {
        guard depth > 0, progress > Self.arrival else { return 1 }
        return 1 - depth * Self.shape(min((progress - Self.arrival) / (1 - Self.arrival), 1))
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
        guard depth > 0 else { return [] }
        let span = 1 - Self.arrival
        let bottom = Self.bottomShare
        let marks = (0...Self.stepsPerHalf).map { bottom * CGFloat($0) / CGFloat(Self.stepsPerHalf) }
            + (1...Self.stepsPerHalf).map { bottom + (1 - bottom) * CGFloat($0) / CGFloat(Self.stepsPerHalf) }
        return zip(marks, marks.dropFirst()).map { from, to in
            Keyframe(
                start: Double(Self.arrival + span * from),
                duration: Double(span * (to - from)),
                scale: 1 - depth * Self.shape(to)
            )
        }
    }

    /// The landing's keyframes, from inside its animation block: `travel` over
    /// the first `arrival` of the progress, then `scale` handed each bounce
    /// keyframe's uniform scale to draw. The zoom card (`ZoomFlight.land`) and
    /// the text window (`RevealLanding.land`, #2653) both land through it.
    @MainActor
    func land(travel: @escaping () -> Void, scale apply: @escaping (CGFloat) -> Void) {
        let keyframes = keyframes
        UIView.animateKeyframes(withDuration: 0, delay: 0, options: [.calculationModeLinear]) {
            UIView.addKeyframe(
                withRelativeStartTime: 0, relativeDuration: Double(Self.arrival), animations: travel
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
    /// by `ZoomLandingBounce.timing`: `travel` poses the landed state over the
    /// first `arrival` of the progress, and the card and its shadow dip and
    /// come back over the rest.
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
