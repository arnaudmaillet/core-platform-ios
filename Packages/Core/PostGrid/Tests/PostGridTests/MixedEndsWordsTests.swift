import CoreModels
import DesignSystem
import Foundation
import MediaCore
import MediaCoreFixtures
import Testing
import Transitions
import UIKit
@testable import PostGrid

/// The words of a close whose two ends differ (#2987): the text page's card
/// as the departing operand — a twin of the card ON SCREEN, riding the
/// window as it shrinks — and the row's twin standing on its list's ground.
@MainActor
struct MixedEndsWordsTests {
    private static let caption = Array(repeating: "a page's words, live", count: 8).joined(separator: " ")
    private let width: CGFloat = 394
    private let page = CGSize(width: 402, height: 874)
    private let pipeline = ImagePipeline(fetcher: PlaceholderImageFetcher())

    private func post() -> GalleryPost {
        var post = GalleryPost(
            id: PostID("text-2"), kind: .text, isRepost: false, thumbnailURL: nil,
            caption: Self.caption, publishedAtMS: 0,
            authorID: ProfileID("prof-2"), authorName: "Grace Hopper", authorHandle: "grace"
        )
        post.reactionCount = 40
        post.commentCount = 2
        return post
    }

    // MARK: - The page's card, read off as drawn

    /// A twin of the card on screen wears what the card draws — its "...",
    /// its controls and saved star, its heart's stake, its date, its marks —
    /// so the close's first frame is the card's.
    @Test func aRowsSceneryIsReadOffWhatItDraws() {
        let drawn = PostGridRowScenery(
            showsAuthorMenu: true, showsAuthorIdentity: true,
            actions: .init(repost: false, bookmark: true, share: true, saved: true, stake: 3),
            ageText: "2h", authorMark: .none, authorFollow: .none
        )
        let row = PostGridListRowCell(frame: CGRect(x: 0, y: 0, width: width, height: 200))
        row.configure(with: post(), imagePipeline: pipeline, captionExpanded: true)
        drawn.dress(row)

        let read = PostGridRowScenery(drawnBy: row)
        #expect(read.showsAuthorMenu)
        #expect(read.showsAuthorIdentity)
        #expect(read.actions == drawn.actions)
        #expect(read.ageText == "2h")
        #expect(read.authorMark == drawn.authorMark)
        #expect(read.authorFollow == drawn.authorFollow)
    }

    /// A row whose heart does not stake reads as a plain counter, and one
    /// with no "..." reads as none: nothing appears in the first frame.
    @Test func aPlainRowReadsAsPlain() {
        let row = PostGridListRowCell(frame: CGRect(x: 0, y: 0, width: width, height: 200))
        row.configure(with: post(), imagePipeline: pipeline, captionExpanded: true)
        let read = PostGridRowScenery(drawnBy: row)
        #expect(read.actions.stake == nil)
        #expect(!read.showsAuthorMenu)
    }

    // MARK: - The departing card rides the window

    /// Both ends the page's: the card is scaled with the window from where
    /// the page draws it, never re-laid out — the page shrinking into the
    /// landing, whatever the landing's shape.
    @Test func thePagesCardRidesTheWindowScaled() {
        let end = PostGridWordsFlightCard.End(
            origin: CGPoint(x: 4, y: 132), windowSize: page, captionLines: nil, revealTitle: "See more"
        )
        let card = PostGridWordsFlightCard(
            post: post(), width: width, imagePipeline: pipeline, scenery: PostGridRowScenery(),
            tile: end, page: end, pageCardIsOnScreen: true
        )
        let window = UIView(frame: CGRect(origin: .zero, size: page))
        window.addSubview(card)
        card.zoomCardDidEnterPageWindow()
        let laidOut = card.bounds.size

        card.setZoomContentBlend(0)
        #expect(close(card.frame.origin, CGPoint(x: 4, y: 132)))
        #expect(close(card.frame.size, laidOut))

        // A tile a third of the page wide: the card, a third, where the page
        // drew it — at any progress, its two ends being one.
        window.bounds.size = CGSize(width: page.width / 3, height: page.width / 3)
        for share: CGFloat in [0, 0.5, 1] {
            card.setZoomContentBlend(share)
            #expect(close(card.frame.origin, CGPoint(x: 4.0 / 3, y: 44)), "at \(share): \(card.frame)")
            #expect(close(card.frame.size, CGSize(width: laidOut.width / 3, height: laidOut.height / 3)))
        }
        #expect(card.bounds.size == laidOut, "the flight resized the words")
    }

    /// The row's twin stands on its list's ground: what a close from a page
    /// of another kind gives its window (`zoomContentGround`).
    @Test func theRowsTwinCarriesItsListsGround() {
        let end = PostGridWordsFlightCard.End(
            origin: .zero, windowSize: page, captionLines: nil, revealTitle: "See more"
        )
        let twin = PostGridWordsFlightCard(
            post: post(), width: width, imagePipeline: pipeline, scenery: PostGridRowScenery(),
            tile: end, page: end, pageCardIsOnScreen: true
        )
        #expect(twin.zoomContentGround == nil, "no ground is guessed")
        twin.ground = .systemIndigo
        #expect(twin.zoomContentGround == .systemIndigo)
    }

    private func close(_ lhs: CGPoint, _ rhs: CGPoint) -> Bool {
        abs(lhs.x - rhs.x) < 0.5 && abs(lhs.y - rhs.y) < 0.5
    }

    private func close(_ lhs: CGSize, _ rhs: CGSize) -> Bool {
        abs(lhs.width - rhs.width) < 0.5 && abs(lhs.height - rhs.height) < 0.5
    }
}
