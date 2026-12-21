import CoreGraphics
import CoreModels
import MediaCore
import MediaCoreFixtures
import PostGrid
import Testing
import UIKit
@testable import Feed
@testable import ThreadKit

/// Records the `limit` each ranked page was asked with.
private actor LimitLog: CommentsProviding {
    private(set) var limits: [Int?] = []

    func loadComments(for postID: PostID) async throws -> [CommentEntry] { [] }
    func loadCommentsPage(
        for postID: PostID, after pageToken: String?, order: CommentSortOrder, limit: Int?
    ) async throws -> CommentPage {
        limits.append(limit)
        return CommentPage(entries: [], nextPageToken: pageToken == nil ? "next" : nil)
    }
    func addComment(
        _ body: String, to postID: PostID, parentID: String?, commentID: String
    ) async throws -> CommentEntry {
        throw CancellationError()
    }
}

/// **A text page opens locked (#2844, the owner 2026-12-11).** Its comments
/// do not scroll until the reader asks for more; a vertical swipe turns the
/// post; a long post is capped at half the page with "… See more"; the first
/// request asks for one screenful. Pure, but for the card, laid out in a
/// window (`TextPageCardCell`).
@MainActor
struct TextPageScrollLockTests {
    // MARK: - The lock

    /// Locked at the arrival, and VoiceOver never locked out.
    @Test func aPageArrivesLockedAndVoiceOverReadsOn() {
        let lock = TextPageScrollLock()
        #expect(lock.isLocked && !lock.unfoldsPost)
        #expect(lock.holdsList(voiceOverRunning: false))
        #expect(!lock.holdsList(voiceOverRunning: true), "VoiceOver was locked out of the list")
    }

    /// ⚠️ EACH OF THE THREE TAPS UNLOCKS: "N more comments", "… See more" (the
    /// post unfolds too) and "View N more replies"; so does a page opened on
    /// a comment, which lands mid-list (the owner 2026-12-11).
    @Test(arguments: [TextPageScrollLock.Unlock.moreComments, .seeMore, .moreReplies, .landing])
    func eachTapUnlocks(_ reason: TextPageScrollLock.Unlock) {
        var lock = TextPageScrollLock()
        lock.unlock(reason)
        #expect(!lock.isLocked, "\(reason) left the list locked")
        #expect(!lock.holdsList(voiceOverRunning: false))
        #expect(lock.unfoldsPost == (reason == .seeMore), "\(reason): the post unfolded \(lock.unfoldsPost)")
    }

    /// ⚠️ EVERY ARRIVAL LOCKS AGAIN, the post folded again.
    @Test func everyArrivalLocksAgain() {
        var lock = TextPageScrollLock()
        lock.unlock(.seeMore)
        lock.unlock(.moreComments)
        lock.arrive()
        #expect(lock.isLocked && !lock.unfoldsPost)
        #expect(lock == TextPageScrollLock())
    }

    // MARK: - The drag, locked

    private let up = CGPoint(x: 0, y: -600)
    private let down = CGPoint(x: 0, y: 600)

    /// ⚠️ LOCKED, A VERTICAL SWIPE TURNS THE POST, wherever the list stands
    /// and however long it runs under the toolbar: up the next post, down the
    /// previous; the first post keeps its close; a sideways drag is the tabs'.
    @Test func lockedAVerticalSwipeTurnsThePostBothWays() {
        func turn(
            _ velocity: CGPoint, atTop: Bool = true, isMoving: Bool = false, pagesBack: Bool = true
        ) -> TextPageTurn? {
            TextPageDragRule.turn(
                locked: true, fits: false, atTop: atTop, atBottom: false, isMoving: isMoving,
                velocity: velocity, translation: .zero, pagesBack: pagesBack
            )
        }
        #expect(turn(up) == .next, "a locked list kept a swipe up")
        #expect(turn(down) == .previous, "a locked list kept a swipe down")
        #expect(turn(up, atTop: false) == .next)
        #expect(turn(down, atTop: false) == .previous, "a locked list resting off its top kept a swipe down")
        #expect(turn(up, isMoving: true) == .next, "a locked list caught moving kept the swipe")
        #expect(turn(down, pagesBack: false) == nil, "the first post went back instead of keeping its close")
        #expect(turn(CGPoint(x: 600, y: -100)) == nil, "a sideways drag turned the post")
        // Unlocked, the same list keeps a swipe that starts mid-list.
        #expect(TextPageDragRule.turn(
            locked: false, fits: false, atTop: false, atBottom: false, isMoving: false,
            velocity: up, translation: .zero, pagesBack: true
        ) == nil)
    }

    /// ⚠️ A PAGE OPENED ON ITS OWN CLOSES ON A SWIPE UP: locked, the swipe up
    /// is the feed's `.next` — at the end of a one-post feed, its close — and
    /// the page yields the drag to it though its list runs on under the
    /// toolbar (`yieldsUpwardDrag`, `CommentPanelRoomTests`).
    @Test func aLockedSwipeUpIsTheFeedsEvenAtTheEndOfItsSource() {
        let turn = TextPageDragRule.turn(
            locked: true, fits: false, atTop: true, atBottom: false, isMoving: false,
            velocity: up, translation: .zero, pagesBack: false
        )
        #expect(turn == .next)
    }

    // MARK: - The arrow

    /// ⚠️ THE ↑↓ CANNOT BE USED WHILE LOCKED, though the list runs past its
    /// room — and so it is out of the bar (#3020).
    @Test func theArrowIsGreyedWhileLocked() {
        let locked = TextPageToolbarRule.arrow(offset: -100, top: -100, tail: 900, locked: true)
        #expect(locked.arrow == .down && !locked.enabled)
        let unlocked = TextPageToolbarRule.arrow(offset: -100, top: -100, tail: 900, locked: false)
        #expect(unlocked.arrow == .down && unlocked.enabled)
    }

    // MARK: - The opening's cut

    /// ⚠️ THE THREADS RUN ON TO THE PAGE'S END: the fewest whose rows reach
    /// it, the one crossing it included; every thread when they stop short;
    /// never zero.
    @Test func theOpeningRunsOnToThePagesEnd() {
        let heights: [CGFloat] = [100, 100, 100, 100, 100]
        #expect(PopularCommentsCut.threads(reaching: 450, lead: 120, threadHeights: heights) == 4)
        #expect(PopularCommentsCut.threads(reaching: 420, lead: 120, threadHeights: heights) == 3)
        #expect(PopularCommentsCut.threads(reaching: 2000, lead: 120, threadHeights: heights) == 5)
        #expect(PopularCommentsCut.threads(reaching: 100, lead: 300, threadHeights: heights) == 1)
        #expect(PopularCommentsCut.threads(reaching: 100, lead: 0, threadHeights: []) == 0)
    }

    // MARK: - The first request's size

    /// ⚠️ ONE SCREENFUL, A LITTLE MORE: about 15 on an iPhone Pro Max, about
    /// 22 on a 13" iPad, below the top bar to the screen's end.
    @Test func theFirstRequestFillsTheScreenWithAMargin() {
        // iPhone 17 Pro Max: 956 pt, 62 status + 54 bar.
        let proMax = TextPageOpening.firstPageLimit(visibleHeight: 956 - 62 - TextPageOpening.topBarHeight)
        #expect((14...16).contains(proMax), "Pro Max: \(proMax)")
        // iPad Pro 13": 1376 pt, 24 status + 54 bar.
        let iPad = TextPageOpening.firstPageLimit(visibleHeight: 1376 - 24 - TextPageOpening.topBarHeight)
        #expect((21...24).contains(iPad), "13\" iPad: \(iPad)")
        // An SE asks for fewer; the margin never goes.
        let se = TextPageOpening.firstPageLimit(visibleHeight: 667 - 20 - TextPageOpening.topBarHeight)
        #expect(se < proMax && se >= 8, "SE: \(se)")
    }

    /// The arithmetic: the screen less the smallest post, in the smallest
    /// rows, rounded up — the last row on screen counts — then one more.
    @Test func theLimitIsTheSmallestRowsInTheScreenPlusAMargin() {
        #expect(TextPageOpening.firstPageLimit(visibleHeight: 620, smallestPost: 100, smallestRow: 50) == 11 + 1)
        #expect(TextPageOpening.firstPageLimit(visibleHeight: 2100, smallestPost: 100, smallestRow: 50) == 40 + 1)
        // No room at all still asks for a row and its margin.
        #expect(TextPageOpening.firstPageLimit(visibleHeight: 0, smallestPost: 100, smallestRow: 50) == 1 + 1)
        // Taller rows, fewer comments.
        #expect(TextPageOpening.firstPageLimit(visibleHeight: 800, smallestRow: 80)
                < TextPageOpening.firstPageLimit(visibleHeight: 800, smallestRow: 40))
    }

    /// Popular's first page asks for the page's limit as it leaves; the
    /// next pages are the source's own size.
    @Test func popularsFirstPageAsksForTheLimitAndTheNextOnesForTheSources() async {
        let provider = LimitLog()
        let stream = RankedCommentsStream()
        stream.firstPageLimit = { 15 }
        stream.loadFirst(postID: PostID("p"), from: provider)
        for _ in 0..<400 where !stream.hasAnswered { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(stream.hasAnswered)
        stream.loadMore(postID: PostID("p"), from: provider)
        for _ in 0..<400 where await provider.limits.count < 2 { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(await provider.limits == [15, nil])
    }

    // MARK: - The long post

    /// A post within half the page shows whole: no cap.
    @Test func aPostWithinHalfThePageShowsWhole() {
        #expect(TextPagePostCap.captionLines(cardHeight: 300, captionLines: 8, lineHeight: 20, limit: 350) == nil)
        #expect(TextPagePostCap.captionLines(cardHeight: 350, captionLines: 8, lineHeight: 20, limit: 350) == nil)
    }

    /// ⚠️ PAST HALF THE PAGE, CUT ON A WHOLE LINE: the most lines that keep
    /// the card within the cap — one more would pass it — and never none.
    @Test func aLongPostIsCutOnAWholeLineAtHalfThePage() throws {
        // 30 lines of 20 pt over 100 pt of band and closing line: 700 pt.
        let cap = TextPagePostCap.captionLines(cardHeight: 700, captionLines: 30, lineHeight: 20, limit: 410)
        let lines = try #require(cap)
        #expect(lines == 15)
        #expect(100 + CGFloat(lines) * 20 <= 410)
        #expect(100 + CGFloat(lines + 1) * 20 > 410)
        #expect(TextPagePostCap.captionLines(cardHeight: 700, captionLines: 30, lineHeight: 20, limit: 50) == 1)
    }

    /// The card, laid out: a long post at half the page stands within it, its
    /// words ending on "… See more"; a tap unfolds it in place and says so.
    @Test func theCardCapsALongPostAndUnfoldsItOnSeeMore() throws {
        let long = (1...60).map { "Line \($0) of a long text post that runs on." }.joined(separator: " ")
        let post = GalleryPost(
            id: PostID("long"), kind: .text, isRepost: false, thumbnailURL: nil, caption: long, publishedAtMS: 0,
            authorName: "Ava Moreau", authorAvatarURL: nil
        )
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.isHidden = false
        defer { window.isHidden = true }
        let cell = TextPageCardCell(frame: CGRect(x: 0, y: 0, width: 370, height: 200))
        window.addSubview(cell)
        defer { cell.removeFromSuperview() }
        let pipeline = ImagePipeline(fetcher: PlaceholderImageFetcher())

        cell.configure(with: post, imagePipeline: pipeline, fold: nil)
        let whole = cell.height(atWidth: 370)
        var unfolds = 0
        let limit: CGFloat = 330
        cell.configure(with: post, imagePipeline: pipeline, fold: TextPageCardCell.Fold(limit: limit, unfolded: false) {
            unfolds += 1
        })
        let capped = cell.height(atWidth: 370)
        #expect(capped < whole, "the long post was not capped: \(capped) of \(whole)")
        let card = cell.card
        #expect(card.debugShowsMoreAffordance, "no See more on a capped post")
        let text = try #require(card.debugCaptionText)
        #expect(text.hasSuffix("\u{2026} See more"), "the cut ends \(text.suffix(20))")
        // The row is the card, the air and the hairline under it.
        let cardHeight = capped - TextPageCardCell.ruleGap - TextPageCardCell.afterRule
        #expect(cardHeight <= limit + 1, "the card stands \(cardHeight) past its cap of \(limit)")

        #expect(card.debugTapShowMore())
        #expect(unfolds == 1, "the page did not hear the unfold")
        #expect(cell.height(atWidth: 370) >= whole - 1, "the post did not unfold whole")
    }
}
