import CoreGraphics
import Foundation

/// The pull from the reaction rail into the full emote panel (#3078),
/// measured frame by frame on the owner's Telegram recording (2026-12-21,
/// 3×, 440 pt, 60 fps) and read in Telegram's code (`ReactionContextNode`):
/// pure, so the tests read it without a finger.
///
/// | Telegram | Here |
/// |---|---|
/// | the content under the rail follows the finger down, as an overscrolled scroll view does | `offset(forTravel:)`: UIScrollView's rubber band |
/// | the platter's bottom follows the content, its top kept; the chevron becomes a pill, the emotes stay centred (half the stretch) | the stretch is the offset (`ReactionRailLayout`'s stretched frames) |
/// | everything goes back when the finger goes back | a function of the travel alone, both ways |
/// | the card grows the moment the stretch reaches 29.7 pt (the last stretched frame, 2.85 s) | `threshold`, checked while the finger moves |
/// | lifted short of it, it springs back | `opensOnRelease(travel:velocity:)` false: `ReactionPanelGrowth.springBackResponse` |
///
/// Ours differs in one place: the ♥ stands right under the rail's tail,
/// where Telegram's message had ~75 pt to travel before it met the rail, so
/// the stretch starts at once.
public struct ReactionPanelPull: Equatable, Sendable {
    /// The stretch at which the card grows (Telegram's 29.7 pt).
    public static let threshold: CGFloat = 30
    /// UIScrollView's rubber-band constant: the content resists as an
    /// overscrolled list does (Telegram's context menu is one).
    public static let resistance: CGFloat = 0.55
    /// A quick downward flick at release opens the panel short of the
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

    /// How far the content — and the rail's bottom — follows a finger
    /// `travel` points down: `(1 − 1 / (travel × c / d + 1)) × d`, 0 for no
    /// travel or an upward one.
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

    /// At the release (`velocity` downward, points per second): the panel
    /// opens past the threshold or on a quick downward flick; otherwise the
    /// rail springs back.
    public func opensOnRelease(travel: CGFloat, velocity: CGFloat) -> Bool {
        crossesThreshold(travel: travel)
            || (travel >= Self.flickMinimumTravel && velocity >= Self.flickVelocity)
    }
}

/// The rail growing into the card (#3078), Telegram's timeline from the
/// threshold (frames 2.87 → 3.25 s), and where the card stands.
///
/// | Telegram (from the threshold) | Here |
/// |---|---|
/// | one critically damped spring for the card and every row: 90 % at 0.18 s, settled ~0.33 s (card 76 → 300 pt) | `response` |
/// | the search row slides in above the emotes | the post's section title, revealed by the card's top edge, fading in (`headerDelay`, `headerFade`) |
/// | the chevron fades out (0.2 s, its code), the 8th emote comes in at its place (~0.075 s) | `chevronFade`, `extraEmoteDelay` |
/// | the next rows scale up from small and fade in, top to bottom: the 2nd at ~0.10 s, then every ~0.045 s | `rowDelay(_:)`, `rowFromScale` |
/// | the category bar last (+0.16 s), sliding 7 pt as it fades in | the section bar (`barDelay`, `barFade`, `barSlide`) |
/// | a tap outside: the card fades, the blur lifts, the content returns (0.17–0.18 s) | `ReactionRailUnfurl.closeDuration` |
///
/// **Where it stands** (the issue: our ♥ sits low, unlike a message in mid
/// chat): the card keeps the rail's left edge and width, and its first row
/// stays where the rail's emotes are — its top grows up by the title above
/// them. It grows down from there; once its bottom would pass the bottom
/// safe area less 16 pt, it grows up instead, the first row moving up with
/// it, so the whole panel always fits; it is never taller than the room
/// under the top safe area.
public enum ReactionPanelGrowth {
    public static let response: TimeInterval = 0.29
    /// Released short of the threshold: the rail and the ♥ spring back
    /// (Telegram's `.spring` of 0.4 s).
    public static let springBackResponse: TimeInterval = 0.4
    public static let headerDelay: TimeInterval = 0.02
    public static let headerFade: TimeInterval = 0.12
    public static let chevronFade: TimeInterval = 0.2
    public static let extraEmoteDelay: TimeInterval = 0.05
    /// The tail fades as the card grows over it.
    public static let tailFade: TimeInterval = 0.1
    public static let firstRowDelay: TimeInterval = 0.1
    public static let rowStagger: TimeInterval = 0.045
    public static let rowFromScale: CGFloat = 0.3
    /// A row's own scale-up and fade.
    public static let rowResponse: TimeInterval = 0.2
    public static let rowFade: TimeInterval = 0.1
    public static let barDelay: TimeInterval = 0.16
    public static let barFade: TimeInterval = 0.15
    public static let barSlide: CGFloat = 7
    /// The card's margins: above its bottom safe area, under its top one.
    public static let bottomMargin: CGFloat = 16
    public static let topMargin: CGFloat = 8
    /// The ♥, pushed under the card, this far below its bottom edge.
    public static let liftGap: CGFloat = 4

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
