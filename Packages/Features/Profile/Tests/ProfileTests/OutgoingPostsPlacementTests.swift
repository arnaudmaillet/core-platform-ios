import CoreStorage
import PostGrid
import ProfileData
import Testing
import UIKit
import UploadInterface
@testable import PostSurfaces
@testable import Profile

/// The card of the posts on their way stands above the author's own Posts
/// (#3107), and on no other page.
@MainActor
struct OutgoingPostsPlacementTests {
    private final class Card: UIView, OutgoingPostsCard {
        var onHeightChange: (() -> Void)?
        var wanted: CGFloat = 0 { didSet { onHeightChange?() } }
        func height(forWidth width: CGFloat) -> CGFloat { wanted }
    }

    private func makePager() -> (pager: ProfileGalleryPagerView, window: UIWindow) {
        let pager = ProfileGalleryPagerView(
            tabs: ProfileTab.postTabsForTests, presence: SectionPresenceStore(scope: StorageScope()),
            makePage: TestGridPages.pageMaker()
        )
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        pager.frame = window.bounds
        window.addSubview(pager)
        window.isHidden = false
        window.layoutIfNeeded()
        return (pager, window)
    }

    private func page(_ pager: ProfileGalleryPagerView) throws -> PostGridPageView {
        try #require(pager.builtPage(for: .format(.activity)) as? PostGridPageView)
    }

    @Test func theCardScrollsWithTheAuthorsPosts() throws {
        let (pager, window) = makePager()
        defer { window.isHidden = true }
        let card = Card()
        pager.outgoingPosts = card
        #expect(card.window == nil, "it takes room with nothing to show")

        card.wanted = 80
        window.layoutIfNeeded()

        let page = try page(pager)
        #expect(card.isDescendant(of: page))
        #expect(abs(card.bounds.height - 80) < 0.5 && abs(card.bounds.width - 390) < 0.5)

        card.wanted = 0
        window.layoutIfNeeded()
        #expect(card.window == nil || card.superview?.isHidden == true || card.bounds.height == 0)
    }

    /// Somebody's very first post: their page has nothing else to show.
    @Test func theCardShowsOnAnEmptyProfile() throws {
        let (pager, window) = makePager()
        defer { window.isHidden = true }
        let page = try page(pager)
        page.show(.status(PostGridPageStatus(symbolName: nil, title: "No posts yet")))
        let card = Card()
        pager.outgoingPosts = card

        card.wanted = 80
        window.layoutIfNeeded()

        #expect(card.isDescendant(of: page), "a first post goes out with nothing to say so")

        // The page's words stand under the card, never over it (#3115): a
        // card of several rows had them drawn across it.
        page.setHostedInsets(top: 380, bottom: 90)
        card.wanted = 200
        window.layoutIfNeeded()
        let words = try #require(page.debugStatusFrame)
        let cardBottom = card.convert(card.bounds, to: page).maxY
        #expect(words.minY >= cardBottom - 0.5, "the words start at \(words.minY), over the card's \(cardBottom)")
    }
}
