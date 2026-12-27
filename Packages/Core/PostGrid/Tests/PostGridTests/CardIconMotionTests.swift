import CoreModels
import DesignSystem
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import PostGrid

/// A card's ☆, ♥ and 💬 (#3179): each moves on its own tap, and stays still
/// for everything else.
@MainActor
struct CardIconMotionTests {
    private let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 370, height: 600))

    private func bind(_ cell: PostGridListRowCell, to id: String, saved: Bool = false) {
        cell.configure(
            with: GalleryPost(
                id: PostID(id), kind: .text, isRepost: false, pages: [], caption: "A note.", publishedAtMS: 0,
                authorID: ProfileID("a"), authorName: "Sofía", authorHandle: "sofia", reactionCount: 160, commentCount: 12
            ),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
        )
        cell.isBookmarked = saved
        cell.onBookmarkTapped = { [weak cell] in cell?.isBookmarked.toggle() }
    }

    private func card(_ id: String = "p", saved: Bool = false) -> PostGridListRowCell {
        let cell = PostGridListRowCell(frame: CGRect(x: 0, y: 0, width: 370, height: 200))
        bind(cell, to: id, saved: saved)
        window.addSubview(cell)
        window.isHidden = false
        window.layoutIfNeeded()
        return cell
    }

    private func symbol(_ cell: PostGridListRowCell) -> String? { cell.bookmarkAction.content.symbol }

    @Test func aTapFillsAndEmptiesIt() {
        let cell = card()
        cell.bookmarkAction.sendActions(for: .primaryActionTriggered)
        #expect(cell.isBookmarked && symbol(cell) == AppSymbol.saved.rawValue, "the state waited")
        #expect(cell.bookmarkAction.debugIconMoves != UIAccessibility.isReduceMotionEnabled)
        for _ in 0 ..< 9 { cell.bookmarkAction.sendActions(for: .primaryActionTriggered) }
        #expect(!cell.isBookmarked && !cell.bookmarkAction.isSelected && symbol(cell) == AppSymbol.save.rawValue)
    }

    /// A saved post's star, tapped first, empties: it starts from what it shows.
    @Test func aSavedStarStartsFull() {
        let cell = card(saved: true)
        cell.bookmarkAction.sendActions(for: .primaryActionTriggered)
        #expect(cell.bookmarkAction.debugIconMoves && !cell.isBookmarked)
    }

    /// A card scrolled past, refreshed, or saved from the bar's star or
    /// another screen makes no icon and moves nothing.
    @Test func aStateFromElsewhereIsStillAndMakesNoIcon() {
        let cell = card()
        cell.isBookmarked = true
        bind(cell, to: "p", saved: true)
        #expect(!cell.bookmarkAction.debugHasIcon && symbol(cell) == AppSymbol.saved.rawValue)
        #expect(cell.bookmarkAction.layer.animationKeys()?.isEmpty != false, "today's cross-fade ran")
    }

    @Test func aReusedCardIsStill() {
        let cell = card()
        cell.bookmarkAction.sendActions(for: .primaryActionTriggered)
        #expect(cell.bookmarkAction.debugIconMoves, "precondition: it moves")
        cell.prepareForReuse()
        #expect(!cell.bookmarkAction.debugIconMoves)
        bind(cell, to: "q", saved: true)
        #expect(!cell.bookmarkAction.debugIconMoves && cell.bookmarkAction.isSelected)
    }

    /// ♥ fills on its tap, in place of the pop. A counter, with no stake to
    /// give, has no motion.
    @Test func theHeartFillsOnItsTap() {
        let cell = card()
        cell.setViewerStake(1)
        #expect(!cell.likesAction.debugHasIcon, "a like from elsewhere made an icon")
        cell.setViewerStake(0)
        cell.onStake = { [weak cell] _ in cell?.setViewerStake(1) }
        cell.likesAction.sendActions(for: .primaryActionTriggered)
        #expect(cell.likesAction.debugIconMoves && cell.likesAction.isSelected && cell.likesAction.iconAnswersTap)
        cell.onStake = nil
        #expect(!cell.likesAction.debugHasIcon)
    }

    /// 💬 moves only where the comments open over the card itself.
    @Test func theCommentsIconMovesOnlyOnTheCardsOwnPage() {
        let cell = card()
        cell.onCommentsTapped = {}
        cell.commentsAction.sendActions(for: .primaryActionTriggered)
        #expect(!cell.commentsAction.debugIconMoves, "in a list the tap opens the post")
        cell.animatesCommentsIcon(true)
        cell.commentsAction.sendActions(for: .primaryActionTriggered)
        #expect(cell.commentsAction.debugIconMoves)
    }
}
