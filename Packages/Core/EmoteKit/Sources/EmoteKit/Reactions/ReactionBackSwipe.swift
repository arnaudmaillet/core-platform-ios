import CoreGraphics
import Foundation

/// The swipe down back to the post (#3088, the owner): the finger drives the
/// way home — the preview onto the page's media, the rail away, the page's
/// interface back — and the release finishes it or springs it back. With the
/// full panel up, the same swipe first closes the panel, in step with the
/// finger, then carries on home. Pure, so the tests read it without a
/// finger.
///
/// | The finger | Here |
/// |---|---|
/// | the panel up: its top edge follows the finger down onto the rail | `panelTravel`, the card's top's way down: `shares(from:translation:)` closes the panel first |
/// | then the way home | `postTravel`: a quarter of the window's height |
/// | back up | the same way back, up to the preview at rest (a close caught mid-way goes back up) |
/// | let go past halfway, or flicked down | `release`: finished (the panel closed, or home) |
/// | let go short of halfway, or flicked back up | sprung back |
public struct ReactionBackSwipe: Equatable, Sendable {
    /// Where the swipe stands: the panel's share (1 up, 0 the rail) and the
    /// preview's presence (1 up, 0 home).
    public struct Shares: Equatable, Sendable {
        public var panel: CGFloat
        public var presence: CGFloat

        public init(panel: CGFloat, presence: CGFloat) {
            self.panel = panel
            self.presence = presence
        }
    }

    /// The share of the window's height the finger travels home.
    public static let postShare: CGFloat = 0.25
    /// A flick finishes or springs back whatever the share, from this speed
    /// (points a second)…
    public static let flickVelocity: CGFloat = 600
    /// …once the finger has travelled this far, so a wobble decides nothing.
    public static let flickMinimumTravel: CGFloat = 10

    /// The finger's travel that closes the panel (0: none up).
    public let panelTravel: CGFloat
    /// The finger's travel from the preview up to home.
    public let postTravel: CGFloat

    public init(panelTravel: CGFloat, dimension: CGFloat) {
        self.panelTravel = max(0, panelTravel)
        postTravel = max(1, dimension * Self.postShare)
    }

    /// The shares once the finger has moved `translation` points down from
    /// where the swipe caught `start` (negative: back up).
    public func shares(from start: Shares, translation: CGFloat) -> Shares {
        var leftover = translation
        if start.panel > 0, panelTravel > 0 {
            let panel = start.panel - translation / panelTravel
            guard panel <= 0 else { return Shares(panel: min(1, panel), presence: start.presence) }
            leftover = translation - start.panel * panelTravel
        }
        let presence = start.presence - leftover / postTravel
        return Shares(panel: 0, presence: min(max(presence, 0), 1))
    }

    /// Where the release sends `shares`, the finger `travel` points down
    /// from where it began, moving `velocity` points a second down.
    public func release(_ shares: Shares, travel: CGFloat, velocity: CGFloat) -> Shares {
        let flicked = abs(travel) >= Self.flickMinimumTravel
        let down = flicked && velocity >= Self.flickVelocity
        let up = flicked && velocity <= -Self.flickVelocity
        if shares.panel > 0 {
            let closes = down || (shares.panel < 0.5 && !up)
            return Shares(panel: closes ? 0 : 1, presence: 1)
        }
        let home = down || (shares.presence < 0.5 && !up)
        return Shares(panel: 0, presence: home ? 0 : 1)
    }

    /// The finger's `velocity` (points a second down) as the speed of the
    /// share it drives, which falls as the finger goes down.
    public func shareVelocity(_ velocity: CGFloat, panel: Bool) -> CGFloat {
        -velocity / (panel ? max(1, panelTravel) : postTravel)
    }
}
