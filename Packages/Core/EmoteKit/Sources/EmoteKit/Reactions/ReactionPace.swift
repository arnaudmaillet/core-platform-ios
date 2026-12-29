import CoreGraphics
import DesignSystem
import Foundation

/// THE ONE PACE OF THE REACTION RAIL (#3088, the owner 2026-12-22: « un
/// spring homogène et net, comme TikTok ou Instagram »): every movement of
/// it — the rail, the library, the ♥ it carries, the caption it covers —
/// opening and closing, on one critically damped spring at the app's sheet
/// pace.
///
/// ⚠️ THE NUMBERS ARE A SURFACE'S (`MotionPace`, #3140), the sheets' own:
/// open 0.2 s, close 0.16 s. What is the rail's alone is `interfaceSpan`: the
/// page's caption over the first 30 % of an opening and the last 30 % of a close.
///
/// - **One spring, no bounce**, its response set so it is 99 % of the way at
///   the leg's duration (`response(for:)`): off its mark at once, 84 % at
///   half, no visible tail. Core Animation's springs (the rail's unfurl) and
///   the overlay's own (`ReactionMotion`) are the same curve.
/// - **Shares of the way, not of the time**: what fades along a leg fades
///   over a share of the movement (`ReactionPresence`), so a finger driving
///   it, or a release carrying its speed, keeps every part in step.
public enum ReactionPace {
    /// From the press to rest.
    public static let open: TimeInterval = MotionPace.duration(of: .surface, .arriving)
    /// From the release (or the tap) to home.
    public static let close: TimeInterval = MotionPace.duration(of: .surface, .leaving)
    /// The share of the way over which the page's interface fades.
    public static let interfaceSpan: CGFloat = 0.3

    /// The spring's response (Core Animation's perceptual duration) that
    /// brings it 99 % of the way in `duration`.
    public static func response(for duration: TimeInterval) -> TimeInterval {
        MotionPace.springDuration(settlingIn: duration)
    }

    public static var openResponse: TimeInterval { response(for: open) }
    public static var closeResponse: TimeInterval { response(for: close) }
}

/// A critically damped spring from `from`, moving at `velocity` (units a
/// second), to `to`: the closed form, so a spring taken over mid-way goes on
/// from where it stands at the speed it had (`value(at:)`, `velocity(at:)`).
struct ReactionSpringCurve: Equatable, Sendable {
    let from: CGFloat
    let to: CGFloat
    let velocity: CGFloat
    let response: TimeInterval

    private var omega: Double { 2 * Double.pi / max(0.001, response) }

    /// `time` seconds in.
    func value(at time: TimeInterval) -> CGFloat {
        let time = max(0, time)
        let offset = Double(from - to)
        let slope = Double(velocity) + omega * offset
        return to + CGFloat((offset + slope * time) * exp(-omega * time))
    }

    /// Its speed `time` seconds in.
    func velocity(at time: TimeInterval) -> CGFloat {
        let time = max(0, time)
        let offset = Double(from - to)
        let slope = Double(velocity) + omega * offset
        return CGFloat((slope - omega * (offset + slope * time)) * exp(-omega * time))
    }

    /// Close enough to rest to be put there: under a 250th of a share, and
    /// all but still.
    func isSettled(at time: TimeInterval) -> Bool {
        abs(value(at: time) - to) < 0.004 && abs(velocity(at: time)) * CGFloat(response) < 0.02
    }
}

/// What the overlay shows at `presence` (#3088): 0 the post on its page, 1
/// the rail up. One share drives them all, so opening, closing and a finger's
/// swipe back are one movement, and every frame shows the rail or what it
/// covers — never neither.
///
/// | share of the way | opening (0 → 1) | closing (1 → 0) |
/// |---|---|---|
/// | what gives way under the rail (a caption) | out over the first 30 % | in over the last 30 % |
/// | the rail | in from 5 % to 55 % | out from 55 % to 5 % |
enum ReactionPresence {
    /// Where the rail fades, in shares: gone by `railGone`, whole from
    /// `railWhole`. It overlaps the caption's span, so the rail is still
    /// there as the caption starts to show.
    static let railGone: CGFloat = 0.05
    static let railWhole: CGFloat = 0.55
    /// Closed from the library, one movement folds it and takes the rail home:
    /// the share of it, at its end, over which the presence goes. The card is
    /// the rail again, or nearly, by the time it fades.
    static let leavingSpan: CGFloat = 0.25
    /// How far the rail slides along with the finger that sends it home.
    static let railSlide: CGFloat = 40

    /// An eased step of `value` (0…1, clamped).
    static func ramp(_ value: CGFloat) -> CGFloat {
        let clamped = min(max(value, 0), 1)
        return clamped * clamped * (3 - 2 * clamped)
    }

    /// What gives way under the rail: 1 shown.
    static func interface(_ presence: CGFloat) -> CGFloat {
        1 - ramp(presence / ReactionPace.interfaceSpan)
    }

    /// The presence, `left` of the way still to go from the library to the
    /// page.
    static func leaving(_ left: CGFloat) -> CGFloat { min(max(left / leavingSpan, 0), 1) }

    static func railAlpha(_ presence: CGFloat) -> CGFloat {
        ramp((presence - railGone) / (railWhole - railGone))
    }

    /// How far the rail has slid at `presence` under a finger that caught it
    /// at `start`: from where it stood, so the catch never jumps.
    static func railSlid(_ presence: CGFloat, from start: CGFloat) -> CGFloat {
        max(0, start - presence) * railSlide
    }

    /// `from` to `to`, `share` of the way.
    static func mix(_ from: CGRect, _ to: CGRect, _ share: CGFloat) -> CGRect {
        CGRect(
            x: from.minX + (to.minX - from.minX) * share, y: from.minY + (to.minY - from.minY) * share,
            width: from.width + (to.width - from.width) * share, height: from.height + (to.height - from.height) * share
        )
    }
}
