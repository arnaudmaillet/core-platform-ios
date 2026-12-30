import CoreGraphics
import DesignSystem
import Foundation

/// THE ONE PACE OF THE REACTION RAIL (#3088, #3216): every movement of it — the
/// library's growth and its way back, the ♥ under the bubble, the caption it
/// covers — on one family of springs. The bubble's own opening and closing are
/// iOS's (`ReactionPopover`); what goes along with them follows here.
///
/// ⚠️ ITS OWN NUMBERS, NOT A SURFACE'S (`MotionPace`): iOS's own menu's,
/// measured on films of it (2026-12-30, 60 fps), the look the owner asked for.
///
/// - **Opening**: 83 % of the way in 0.1 s, a touch past its place (`bounce`),
///   at rest by 0.3 s.
/// - **Closing**: the page comes back in 0.18 s, as the bubble reaches the ♥.
/// - **`response(for:)`** brings a spring (`ReactionMotion`) to rest at the
///   leg's duration.
/// - **Shares of the way, not of the time**: what fades along a leg fades
///   over a share of the movement (`ReactionPresence`), so a finger driving
///   it, or a release carrying its speed, keeps every part in step.
/// - **Reduce Motion**: UIKit's bubble keeps to it by itself; ours, no bounce
///   and no push of the ♥.
public enum ReactionPace {
    /// From the press to rest; the rail growing into the library too.
    public static let open: TimeInterval = 0.27
    /// How far past its place an opening goes, as a spring's bounce.
    public static let bounce: CGFloat = 0.25
    /// From the tap to home, into the ♥, out of the rail or of the library.
    public static let close: TimeInterval = 0.18
    /// The library folding back into the rail, on a spring.
    public static let fold: TimeInterval = 0.24
    /// iOS's closing, as its own menu ends (the owner, 2026-12-30: « exactement la
    /// même chose que le natif »; both filmed side by side): the glass clears on the
    /// way but stays a drop, narrows to the ♥'s size, and only then goes. The ♥ shows
    /// through it before that. ⚠️ Gone sooner, it goes while still wide; left to
    /// UIKit, a ring of glass stays round the ♥.
    static let glassClears: (after: TimeInterval, over: TimeInterval, to: CGFloat) = (0.03, 0.12, 0.6)
    static let heartComes: TimeInterval = 0.18
    static let lands: TimeInterval = 0.21
    static let glassGoes: TimeInterval = 0.08
    /// The ♥ comes in a little off its place, as pushed by the drop, and goes to it.
    static let heartPushed: CGFloat = 6
    static let heartRises: TimeInterval = 0.25
    /// After a reaction that closes the rail, once its pop has peaked and settled.
    static let reactCloseDelay: TimeInterval = 0.24
    /// The share of the way over which the page's interface fades.
    public static let interfaceSpan: CGFloat = 0.3

    /// The spring's response (Core Animation's perceptual duration) that
    /// brings it 99 % of the way, for good, in `duration`.
    public static func response(for duration: TimeInterval, bounce: CGFloat = 0) -> TimeInterval {
        MotionPace.springDuration(settlingIn: duration, bounce: bounce)
    }
}

/// A spring from `from`, moving at `velocity` (units a
/// second), to `to`: the closed form, so a spring taken over mid-way goes on
/// from where it stands at the speed it had (`value(at:)`, `velocity(at:)`).
struct ReactionSpringCurve: Equatable {
    let from: CGFloat
    let to: CGFloat
    let velocity: CGFloat
    let response: TimeInterval
    /// 0, critically damped; past it, it goes beyond `to` and comes back.
    var bounce: CGFloat = 0

    private var damping: Double { Double(1 - bounce) }
    private var omega: Double { 2 * Double.pi / max(0.001, response) }

    /// `time` seconds in.
    func value(at time: TimeInterval) -> CGFloat {
        let time = max(0, time)
        let offset = Double(from - to)
        if bounce > 0 {
            let swing = omega * (1 - damping * damping).squareRoot()
            let side = (Double(velocity) + damping * omega * offset) / swing
            let wave = offset * cos(swing * time) + side * sin(swing * time)
            return to + CGFloat(wave * exp(-damping * omega * time))
        }
        let slope = Double(velocity) + omega * offset
        return to + CGFloat((offset + slope * time) * exp(-omega * time))
    }

    /// Its speed `time` seconds in.
    func velocity(at time: TimeInterval) -> CGFloat {
        let time = max(0, time)
        let offset = Double(from - to)
        if bounce > 0 {
            let swing = omega * (1 - damping * damping).squareRoot()
            let side = (Double(velocity) + damping * omega * offset) / swing
            let turn = damping * omega * side + swing * offset
            let wave = Double(velocity) * cos(swing * time) - turn * sin(swing * time)
            return CGFloat(wave * exp(-damping * omega * time))
        }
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
/// the rail up. One share drives them all, so an opening turned round is one
/// movement.
///
/// | share of the way | opening (0 → 1) | closing (1 → 0) |
/// |---|---|---|
/// | what gives way under the rail (a caption) | out over the first 30 % | in over the last 30 % |
/// | what dims round it on a media page (#3216) | to 35 %, all along | back to whole, all along |
enum ReactionPresence {
    /// An eased step of `value` (0…1, clamped).
    static func ramp(_ value: CGFloat) -> CGFloat {
        let clamped = min(max(value, 0), 1)
        return clamped * clamped * (3 - 2 * clamped)
    }

    /// What gives way under the rail: 1 shown.
    static func interface(_ presence: CGFloat) -> CGFloat {
        1 - ramp(presence / ReactionPace.interfaceSpan)
    }

    /// How much still shows of what a post draws round its rail (#3216), the
    /// rail up: enough to read where one is, not to look like a control.
    static let dimmed: CGFloat = 0.35

    /// What dims round the rail: 1 whole, `dimmed` once it is up.
    static func surroundings(_ presence: CGFloat) -> CGFloat { 1 - (1 - dimmed) * ramp(presence) }

    /// `from` to `to`, `share` of the way.
    static func mix(_ from: CGRect, _ to: CGRect, _ share: CGFloat) -> CGRect {
        CGRect(
            x: from.minX + (to.minX - from.minX) * share, y: from.minY + (to.minY - from.minY) * share,
            width: from.width + (to.width - from.width) * share, height: from.height + (to.height - from.height) * share
        )
    }
}
