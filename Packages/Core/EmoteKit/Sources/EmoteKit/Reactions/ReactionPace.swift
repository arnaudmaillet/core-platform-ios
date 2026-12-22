import CoreGraphics
import Foundation

/// THE ONE PACE OF THE REACTION PREVIEW (#3088, the owner 2026-12-22: « un
/// spring homogène et net, comme TikTok ou Instagram »): every movement of
/// it — the media's copy, the rail, the panel, the page's interface, the
/// backdrop — opening and closing, on one critically damped spring at the
/// app's sheet pace.
///
/// ⚠️ THE NUMBERS ARE `SheetPace`'S (DesignSystem, #3018, PR #3023): open
/// 0.2 s, close 0.16 s, the page's interface over the first 30 % of an
/// opening and the last 30 % of a close. That pull request has not landed;
/// once it has, `open`, `close` and `interfaceSpan` read it, and nothing
/// else here changes. Keep them in this one place.
///
/// - **One spring, no bounce**, its response set so it is 99 % of the way at
///   the leg's duration (`response(for:)`): off its mark at once, 84 % at
///   half, no visible tail. Core Animation's springs (the rail's unfurl, a
///   row's rise) and the overlay's own (`ReactionMotion`) are the same curve.
/// - **Shares of the way, not of the time**: what fades along a leg fades
///   over a share of the movement (`ReactionPresence`), so a finger driving
///   it, or a release carrying its speed, keeps every part in step.
public enum ReactionPace {
    /// From the press to rest.
    public static let open: TimeInterval = 0.2
    /// From the release (or the tap) to home.
    public static let close: TimeInterval = 0.16
    /// The share of the way over which the page's interface fades.
    public static let interfaceSpan: CGFloat = 0.3

    /// A critically damped spring is 99 % of the way at a phase of 6.64.
    static let settledPhase: Double = 6.638

    /// The spring's response (Core Animation's perceptual duration) that
    /// brings it 99 % of the way in `duration`.
    public static func response(for duration: TimeInterval) -> TimeInterval {
        duration * 2 * Double.pi / settledPhase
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
/// the preview up. One share drives them all, so opening, closing and a
/// finger's swipe back are one movement, and every frame of the way back
/// shows the rail or the page's interface — never neither (the owner's
/// recording: the preview home, the rail gone, then the interface popping
/// in).
///
/// | share of the way | opening (0 → 1) | closing (1 → 0) |
/// |---|---|---|
/// | the copy over the page's picture, hiding the page's interface there | in over the first 30 % | out over the last 30 %: the interface comes back as the copy lands |
/// | the rail | in from 5 % to 55 % | out from 55 % to 5 %, rising toward the preview / dropping away |
/// | the blur and the dim | the share itself | the share itself |
enum ReactionPresence {
    /// Where the rail fades, in shares: gone by `railGone`, whole from
    /// `railWhole`. It overlaps the interface's span, so the rail is still
    /// there as the interface starts to show.
    static let railGone: CGFloat = 0.05
    static let railWhole: CGFloat = 0.55
    /// How far below its rest the rail stands at the page: it drops away as
    /// it leaves, and rises into place as it comes.
    static let railDrop: CGFloat = 40

    /// An eased step of `value` (0…1, clamped).
    static func ramp(_ value: CGFloat) -> CGFloat {
        let clamped = min(max(value, 0), 1)
        return clamped * clamped * (3 - 2 * clamped)
    }

    /// The copy's opacity: whole past `interfaceSpan`, fading into the
    /// page's own picture — and the page's interface — under it.
    static func copyAlpha(_ presence: CGFloat) -> CGFloat {
        ramp(presence / ReactionPace.interfaceSpan)
    }

    /// The page's interface, as far as the copy uncovers it: 1 shown.
    static func interface(_ presence: CGFloat) -> CGFloat { 1 - copyAlpha(presence) }

    /// The blur's strength and the dim's opacity.
    static func backdrop(_ presence: CGFloat) -> CGFloat { min(max(presence, 0), 1) }

    static func railAlpha(_ presence: CGFloat) -> CGFloat {
        ramp((presence - railGone) / (railWhole - railGone))
    }

    /// How far below its rest the rail stands.
    static func railOffset(_ presence: CGFloat) -> CGFloat {
        (1 - min(max(presence, 0), 1)) * railDrop
    }

    /// `from` to `to`, `share` of the way.
    static func mix(_ from: CGRect, _ to: CGRect, _ share: CGFloat) -> CGRect {
        CGRect(
            x: from.minX + (to.minX - from.minX) * share, y: from.minY + (to.minY - from.minY) * share,
            width: from.width + (to.width - from.width) * share, height: from.height + (to.height - from.height) * share
        )
    }
}
