import CoreGraphics
import Foundation

/// The pull from the reaction rail into the full emote panel (#3078),
/// measured frame by frame on the owner's Telegram recording (2026-12-21,
/// 3×, 440 pt, 60 fps) and read in Telegram's code (`ReactionContextNode`):
/// pure, so the tests read it without a finger. Ours runs UP (#3088, the
/// owner: the chevron points up): `travel` is the finger's way up, and the
/// rail stretches up from its bottom, the preview above following.
///
/// | Telegram | Here |
/// |---|---|
/// | the content under the rail follows the finger down, as an overscrolled scroll view does | the preview over the rail follows it up: `offset(forTravel:)`, UIScrollView's rubber band |
/// | the platter's bottom follows the content, its top kept; the chevron becomes a pill, the emotes stay centred (half the stretch) | its top follows, its bottom kept; the stretch is the offset (`ReactionRailLayout`'s stretched frames) |
/// | everything goes back when the finger goes back | a function of the travel alone, both ways |
/// | the card grows the moment the stretch reaches 29.7 pt (the last stretched frame, 2.85 s) | `threshold`, checked while the finger moves |
/// | lifted short of it, it springs back | `opensOnRelease(travel:velocity:)` false: the pace's spring (`ReactionPace.open`) |
///
/// Ours differs in one place: the preview stands right over the rail's
/// tail, where Telegram's message had ~75 pt to travel before it met the
/// rail, so the stretch starts at once.
public struct ReactionPanelPull: Equatable, Sendable {
    /// The stretch at which the card grows (Telegram's 29.7 pt).
    public static let threshold: CGFloat = 30
    /// UIScrollView's rubber-band constant: the content resists as an
    /// overscrolled list does (Telegram's context menu is one).
    public static let resistance: CGFloat = 0.55
    /// A quick upward flick at release opens the panel short of the
    /// threshold (the issue), from this speed (points per second)…
    public static let flickVelocity: CGFloat = 800
    /// …once the finger has travelled this far, so a wobble opens nothing.
    public static let flickMinimumTravel: CGFloat = 10

    /// The rubber band's dimension: the window's height, a full-screen
    /// list's.
    public let dimension: CGFloat

    public init(dimension: CGFloat) {
        self.dimension = max(1, dimension)
    }

    /// How far the content — and the rail's top — follows a finger `travel`
    /// points up: `(1 − 1 / (travel × c / d + 1)) × d`, 0 for no travel or a
    /// downward one.
    public func offset(forTravel travel: CGFloat) -> CGFloat {
        guard travel > 0 else { return 0 }
        return (1 - 1 / (travel * Self.resistance / dimension + 1)) * dimension
    }

    /// The travel that gives `offset` (the inverse): a pull taken over
    /// mid-spring continues from where the rail stands.
    public func travel(forOffset offset: CGFloat) -> CGFloat {
        guard offset > 0 else { return 0 }
        guard offset < dimension else { return .greatestFiniteMagnitude }
        return (1 / (1 - offset / dimension) - 1) * dimension / Self.resistance
    }

    /// The finger's travel at the threshold (≈ 56 pt on a 956 pt screen).
    public var thresholdTravel: CGFloat { travel(forOffset: Self.threshold) }

    /// The card grows: the stretch has reached the threshold.
    public func crossesThreshold(travel: CGFloat) -> Bool {
        offset(forTravel: travel) >= Self.threshold
    }

    /// At the release (`velocity` upward, points per second): the panel
    /// opens past the threshold or on a quick upward flick; otherwise the
    /// rail springs back.
    public func opensOnRelease(travel: CGFloat, velocity: CGFloat) -> Bool {
        crossesThreshold(travel: travel)
            || (travel >= Self.flickMinimumTravel && velocity >= Self.flickVelocity)
    }
}

/// The rail growing into the card (#3078), Telegram's order from the
/// threshold (frames 2.87 → 3.25 s), on the preview's one pace (#3088,
/// `ReactionPace`: Telegram's 0.33 s brought into the opening's 0.2 s, its
/// steps in proportion), and where the card stands.
///
/// | Telegram (from the threshold) | Here |
/// |---|---|
/// | one critically damped spring for the card and every row: 90 % at 0.18 s, settled ~0.33 s (card 76 → 300 pt) | the pace's spring, 99 % at 0.2 s (`response`) |
/// | the search row slides in above the emotes | the post's section title, revealed by the card's top edge, fading in (`headerDelay`, `headerFade`) |
/// | the chevron fades out (0.2 s, its code), the 8th emote comes in at its place (~0.075 s) | `chevronFade`, `extraEmoteDelay` |
/// | the next rows scale up from small and fade in, top to bottom: the 2nd at ~0.10 s, then every ~0.045 s | `rowDelay(_:)`, `rowFromScale` |
/// | the category bar last (+0.16 s), sliding 7 pt as it fades in | the section bar (`barDelay`, `barFade`, `barSlide`) |
/// | a tap outside: the card fades, the blur lifts, the content returns (0.17–0.18 s) | the close's pace, 0.16 s (`ReactionPace.close`) |
///
/// **Where it stands** (the issue: our rail sits low, unlike Telegram's in
/// mid chat): the card keeps the rail's left edge and width — the screen's
/// since #3086 — and its first row stays where the rail's emotes are: its
/// top grows up by the title above them. It grows down from there; once its
/// bottom would pass the bottom safe area less 16 pt, it grows up instead,
/// the first row moving up with it, so the whole panel always fits; it is
/// never taller than the room under the top safe area.
public enum ReactionPanelGrowth {
    /// The card's spring: the pace's.
    public static var response: TimeInterval { ReactionPace.openResponse }
    public static let headerDelay: TimeInterval = 0.01
    public static let headerFade: TimeInterval = 0.08
    public static let chevronFade: TimeInterval = 0.12
    public static let extraEmoteDelay: TimeInterval = 0.03
    /// The tail fades as the card grows over it: gone by this share of the
    /// growth.
    public static let tailFadeShare: CGFloat = 0.3
    public static let firstRowDelay: TimeInterval = 0.05
    public static let rowStagger: TimeInterval = 0.025
    public static let rowFromScale: CGFloat = 0.3
    /// A row's own scale-up and fade: the pace's spring.
    public static var rowResponse: TimeInterval { ReactionPace.openResponse * 0.7 }
    public static let rowFade: TimeInterval = 0.07
    public static let barDelay: TimeInterval = 0.09
    public static let barFade: TimeInterval = 0.1
    public static let barSlide: CGFloat = 7
    /// The card's margins: above its bottom safe area, under its top one.
    public static let bottomMargin: CGFloat = 16
    public static let topMargin: CGFloat = 8

    /// When row `row` below the first (1, 2, …) starts coming in.
    public static func rowDelay(_ row: Int) -> TimeInterval {
        firstRowDelay + rowStagger * Double(max(0, row - 1))
    }

    /// The card, in the window: the first row kept at `row` (the rail's
    /// emotes, window space) `rowOffset` under the card's top, `height`
    /// tall at most, inside `bounds` between the safe areas.
    public static func cardFrame(
        row: CGRect, rowOffset: CGFloat, height: CGFloat, in bounds: CGRect, safeTop: CGFloat, safeBottom: CGFloat
    ) -> CGRect {
        let lowest = bounds.maxY - safeBottom - bottomMargin
        let highest = bounds.minY + safeTop + topMargin
        let fitted = max(0, min(height, lowest - highest))
        let top = max(highest, min(row.minY - rowOffset, lowest - fitted))
        return CGRect(x: row.minX, y: top, width: row.width, height: fitted)
    }
}
