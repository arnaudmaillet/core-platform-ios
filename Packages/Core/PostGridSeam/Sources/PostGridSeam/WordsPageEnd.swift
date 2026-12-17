import CoreGraphics
import UIKit

/// Where a page of words draws a post's card, as the page answers when a
/// hero flight is built (#2985): what the live twin of a list row lands on at
/// an opening, and leaves from at a close (`SnapFeedHeroOrigin.words`).
///
/// Asked at every staging, never kept: a close leaves from the card wherever
/// the page has scrolled it by then — partly or wholly off screen, which the
/// twin answers by fading through the ground rather than flying words from a
/// place nobody can see.
@MainActor
public struct WordsPageEnd {
    /// The card's rect in the page's space, its whole height.
    public let cardFrame: CGRect
    /// The page's size: the window's size at the page end.
    public let pageSize: CGSize
    /// The lines the page caps the post at ("… See more", #2844); nil when
    /// it shows the post whole.
    public let captionLines: Int?
    /// The cap's affordance.
    public let revealTitle: String
    /// The page's card itself, so its emotes play through the flight with
    /// the twin's and take over on the same frame (#2986). Weak.
    public weak var cardView: UIView?

    public init(cardFrame: CGRect, pageSize: CGSize, captionLines: Int?, revealTitle: String, cardView: UIView? = nil) {
        self.cardFrame = cardFrame
        self.pageSize = pageSize
        self.captionLines = captionLines
        self.revealTitle = revealTitle
        self.cardView = cardView
    }

    /// Whether any of the card is on the page's screen: a card scrolled away
    /// shares nothing the eye can follow.
    public var cardIsOnScreen: Bool {
        cardFrame.intersects(CGRect(origin: .zero, size: pageSize))
    }
}
