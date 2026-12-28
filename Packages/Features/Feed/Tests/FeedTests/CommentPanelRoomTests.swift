import CoreModels
import DesignSystem
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Feed
@testable import ThreadKit

private final class NoPostFeed: FeedProviding, @unchecked Sendable {
    func cachedFirstPage() async -> [FeedEntry]? { nil }
    func loadFirstPage() async throws -> FeedPage { FeedPage(entries: [], nextPageToken: nil, isCold: false) }
    func loadPage(afterToken token: String) async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPost(_ id: PostID) async throws -> FeedEntry {
        try await Task.sleep(for: .seconds(3600))
        throw CancellationError()
    }
}

private func comment(_ index: Int) -> CommentEntry {
    CommentEntry(
        id: "c\(index)", authorID: ProfileID("other"), authorName: "Ava Moreau", authorHandle: "ava",
        body: index % 3 == 0 ? "Comment \(index), long enough to take a second line in the row at this width"
            : "Comment \(index)",
        createdAt: Date(timeIntervalSinceNow: -Double(index) * 60)
    )
}

/// `count` comments newest first, in pages of `pageSize`, Recent's and
/// Popular's alike. The pages asked for are counted, and Recent's older
/// pages can be made to fail.
private actor PagedComments: CommentsProviding {
    let all: [CommentEntry]
    let pageSize: Int
    private(set) var rankedPagesAsked = 0
    private(set) var olderPagesAsked = 0
    private var failsOlderPages = false

    init(count: Int, pageSize: Int) {
        all = (0..<count).map(comment)
        self.pageSize = pageSize
    }

    func setFailsOlderPages(_ fails: Bool) { failsOlderPages = fails }

    private func page(after token: String?) -> CommentPage {
        let start = token.flatMap(Int.init) ?? 0
        let end = min(all.count, start + pageSize)
        return CommentPage(entries: Array(all[start..<end]), nextPageToken: end < all.count ? "\(end)" : nil)
    }

    func loadComments(for postID: PostID) async throws -> [CommentEntry] { Array(all.prefix(pageSize)) }
    func loadCommentsPage(for postID: PostID, after pageToken: String?) async throws -> CommentPage {
        if pageToken != nil {
            olderPagesAsked += 1
            if failsOlderPages { throw CommentsError.transport(message: "offline") }
        }
        return page(after: pageToken)
    }
    func loadCommentsPage(for postID: PostID, after pageToken: String?, order: CommentSortOrder) async throws -> CommentPage {
        guard order == .popular else { return try await loadCommentsPage(for: postID, after: pageToken) }
        rankedPagesAsked += 1
        return page(after: pageToken)
    }
    func addComment(_ body: String, to postID: PostID, parentID: String?, commentID: String) async throws -> CommentEntry {
        comment(999)
    }
}

/// **The comments panel read in its room (#2298).** Popular shows the caption
/// and the whole threads that fit between the bar and the composer; Recent
/// loads its older pages only when asked, without moving the list.
///
/// - **On a text page in its feed (#2844)** the list opens locked, its
///   threads running on under the toolbar to the page's end; the screen's
///   toolbar loads the comments into the same list and unlocks it, and a
///   drag that starts at the stream's end turns the page
///   (`TextPageDragRuleTests`, `TextPageScrollLockTests` for the rules).
/// - **In the comments sheet**, Popular ends on "See all n comments", which
///   turns to Recent, and Recent starts on its "Earlier comments" row.
@MainActor
@Suite(.serialized)
struct CommentPanelRoomTests {
    // MARK: - The cut, pure

    /// Everything fits and the server holds no more: every thread, no "See
    /// all", nothing to scroll.
    @Test func whatFitsWholeShowsWholeWithoutSeeAll() {
        let cut = PopularCommentsCut(
            threadHeights: [100, 100, 100, 100], room: 500, lead: 80, seeAllHeight: 40, sourceHasMore: false
        )
        #expect(cut == PopularCommentsCut(threadHeights: [100, 100, 100, 100], room: 500, lead: 80, seeAllHeight: 40, sourceHasMore: false))
        #expect(cut.shownThreads == 4)
        #expect(!cut.showsSeeAll)
    }

    /// More than fits: the whole threads that fit beside "See all", which
    /// stands last — never a thread cut in half.
    @Test func moreThanFitsKeepsRoomForSeeAll() {
        let cut = PopularCommentsCut(
            threadHeights: [100, 100, 100, 100, 100], room: 500, lead: 80, seeAllHeight: 40, sourceHasMore: false
        )
        // 80 + 40 + 3 × 100 = 420; a fourth would reach 520.
        #expect(cut.shownThreads == 3)
        #expect(cut.showsSeeAll)
        // A tall thread stops the cut: the ones after it wait behind "See all".
        let tall = PopularCommentsCut(
            threadHeights: [100, 400, 50], room: 500, lead: 80, seeAllHeight: 40, sourceHasMore: false
        )
        #expect(tall.shownThreads == 1)
        #expect(tall.showsSeeAll)
    }

    /// A server with another ranked page: "See all" even when what is held
    /// fits.
    @Test func moreOnTheServerEndsOnSeeAll() {
        let cut = PopularCommentsCut(threadHeights: [100, 100], room: 500, lead: 80, seeAllHeight: 40, sourceHasMore: true)
        #expect(cut.shownThreads == 2)
        #expect(cut.showsSeeAll)
    }

    /// ⚠️ NEVER ZERO: a caption taller than the room still has its first
    /// thread under it — the one case where the page scrolls (the caption is
    /// never truncated) — then "See all" when there is more.
    @Test func aCaptionTallerThanTheRoomStillShowsTheFirstThread() {
        let more = PopularCommentsCut(threadHeights: [100, 100, 100], room: 500, lead: 900, seeAllHeight: 40, sourceHasMore: false)
        #expect(more.shownThreads == 1)
        #expect(more.showsSeeAll)
        let alone = PopularCommentsCut(threadHeights: [700], room: 500, lead: 80, seeAllHeight: 40, sourceHasMore: false)
        #expect(alone.shownThreads == 1, "a thread taller than the room shows, whole")
        #expect(!alone.showsSeeAll, "nothing more to see")
        let none = PopularCommentsCut(threadHeights: [], room: 500, lead: 80, seeAllHeight: 40, sourceHasMore: true)
        #expect(none.shownThreads == 0 && !none.showsSeeAll)
    }

    /// The room is the device's and the text size's: an SE's holds fewer
    /// threads than a Pro Max's, and a larger text size (taller rows, a
    /// taller caption, a taller "See all") fewer again.
    @Test(arguments: [(room: CGFloat(520), scale: CGFloat(1)), (room: 740, scale: 1), (room: 520, scale: 1.35), (room: 740, scale: 1.35)])
    func theCutIsMeasuredPerRoomAndTextSize(_ terms: (room: CGFloat, scale: CGFloat)) {
        let heights: [CGFloat] = [64, 88, 64, 112, 64, 88, 64, 64, 88, 64, 112, 64, 64, 88].map { $0 * terms.scale }
        let lead = 72 * terms.scale, seeAll = 36 * terms.scale
        let cut = PopularCommentsCut(threadHeights: heights, room: terms.room, lead: lead, seeAllHeight: seeAll, sourceHasMore: false)
        let shown = lead + heights.prefix(cut.shownThreads).reduce(0, +) + (cut.showsSeeAll ? seeAll : 0)
        #expect(shown <= terms.room + PopularCommentsCut.tolerance, "\(terms): \(shown) in a room of \(terms.room)")
        #expect(cut.showsSeeAll && cut.shownThreads < heights.count)
        let next = heights[cut.shownThreads]
        #expect(shown + next > terms.room, "\(terms): the next thread (\(next)) would have fit")
    }

    @Test func theFewerTheRoomTheFewerTheThreads() {
        let heights: [CGFloat] = Array(repeating: 80, count: 20)
        func shown(_ room: CGFloat, _ scale: CGFloat) -> Int {
            PopularCommentsCut(
                threadHeights: heights.map { $0 * scale }, room: room, lead: 72 * scale, seeAllHeight: 36 * scale,
                sourceHasMore: false
            ).shownThreads
        }
        #expect(shown(520, 1) < shown(740, 1), "an SE's room holds fewer than a Pro Max's")
        #expect(shown(740, 1.35) < shown(740, 1), "a larger text size holds fewer")
    }

    /// Threads: a top-level comment starts one; its replies and folds follow.
    @Test func threadsStartAtEachTopLevelComment() {
        let items = ["A", "a1", "a2", "B", "C", "c1"]
        let threads = PopularCommentsCut.threads(of: items) { $0.first?.isUppercase == true }
        #expect(threads == [["A", "a1", "a2"], ["B"], ["C", "c1"]])
        #expect(PopularCommentsCut.threads(of: ["x1", "A"]) { $0.first?.isUppercase == true } == [["x1"], ["A"]])
    }

    // MARK: - On a panel

    private static let looks = 3_000

    private func settle(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<Self.looks where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    private func settle(_ condition: () async -> Bool) async -> Bool {
        for _ in 0..<Self.looks where !(await condition()) {
            try? await Task.sleep(for: .milliseconds(10))
        }
        return await condition()
    }

    nonisolated private static let proMax = CGSize(width: 440, height: 956)
    nonisolated private static let pro = CGSize(width: 402, height: 874)
    nonisolated private static let se = CGSize(width: 375, height: 667)

    /// Where a panel reads its comments.
    private enum Room {
        /// A text page in its vertical feed (#2844): cut to the room, loaded
        /// from the screen's toolbar.
        case feed
        /// The comments sheet's: cut to the room, "See all" and "Earlier
        /// comments" in the list (#2298).
        case sheet
        /// Off the feed (the published text post's sheet): nothing cut.
        case none
    }

    /// What the feed was asked to do by the page.
    private final class FeedLog {
        var turns: [TextPageTurn] = []
        var drives: [CommentsInputBar.PageSwipePhase] = []
        var offers: Set<TextPageTurn> = [.next, .previous]
        var pagesBack = false
    }

    /// The feed around a text page, recording what it is asked.
    private func feedPage(_ log: FeedLog) -> PostDetailViewController.FeedPage {
        PostDetailViewController.FeedPage(
            drive: { phase, _, _ in log.drives.append(phase) },
            pagesBack: { log.pagesBack },
            turn: { turn in
                guard log.offers.contains(turn) else { return false }
                log.turns.append(turn)
                return true
            },
            homeIndicator: { 0 }
        )
    }

    /// A panel in `room`, in a window of `size`.
    private func panel(
        _ provider: PagedComments, size: CGSize = Self.pro, caption: String = "A text post", room: Room = .feed,
        log: FeedLog = FeedLog()
    ) -> (PostDetailViewController, UIWindow) {
        let controller = PostDetailViewController(
            viewModel: PostDetailViewModel(postID: PostID("p"), repository: NoPostFeed(), commentsProvider: provider),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
        )
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = controller
        window.isHidden = false
        controller.setEngagedInsets(top: 100, bottomInset: 34)
        switch room {
        case .feed: controller.joinFeed(feedPage(log))
        case .sheet: controller.cutStreamsToRoom()
        case .none: break
        }
        controller.seedCaption(caption, timestamp: "2h", authorName: "Ava Moreau")
        return (controller, window)
    }

    /// Loaded, and laid out in its page.
    private static func laidOut(_ stream: CommentStream) -> Bool {
        stream.collectionView.layoutIfNeeded()
        return stream.commentsLoaded && stream.collectionView.bounds.height > 0
            && stream.collectionView.contentSize.height > 0
    }

    /// A text page's Popular, cut to its room at last.
    private static func cut(_ stream: CommentStream) -> Bool {
        laidOut(stream) && stream.cutThreads.held > 0
    }

    private static func topLevelCount(_ items: [StreamItem]) -> Int {
        items.filter { if case .comment = $0 { true } else { false } }.count
    }

    /// Whether a row ends past the room, under the toolbar, read from the rows
    /// themselves. ⚠️ NOT `streamFitsItsRoom`: it reads the content size, which
    /// a loading page's sixteen bones fill well past the room; read before it
    /// follows the comments, a page that hides nothing would be picked.
    private static func hidesARow(_ stream: CommentStream) -> Bool {
        let view = stream.collectionView
        view.layoutIfNeeded()
        let end = view.contentOffset.y + view.bounds.height - view.adjustedContentInset.bottom
        return stream.debugItems.indices.contains { item in
            guard let row = view.layoutAttributesForItem(at: IndexPath(item: item, section: 0)) else { return false }
            return row.frame.maxY > end + 0.5
        }
    }

    /// The rows' height as laid out: the content less its section's insets.
    private static func rowsHeight(_ stream: CommentStream, _ controller: PostDetailViewController) -> CGFloat {
        stream.collectionView.layoutIfNeeded()
        return stream.collectionView.contentSize.height - controller.streamSectionVerticalInsets
    }

    /// The cell showing `item`, laid out.
    private static func cell(for item: StreamItem, in stream: CommentStream) -> UICollectionViewCell? {
        let view = stream.collectionView
        view.layoutIfNeeded()
        for section in 0..<view.numberOfSections {
            for index in 0..<view.numberOfItems(inSection: section) {
                let path = IndexPath(item: index, section: section)
                guard let link = view.cellForItem(at: path) as? CommentStreamLinkCell, link.content != nil else { continue }
                let wanted = item == .seeAll ? "comments.seeAll" : "comments.earlier"
                if link.content?.identifier == wanted { return link }
            }
        }
        return nil
    }

    /// Where `item` stands on screen in `stream`, nil when it is not in it.
    private static func screenY(of item: StreamItem, in stream: CommentStream) -> CGFloat? {
        let view = stream.collectionView
        view.layoutIfNeeded()
        guard let index = stream.debugItems.firstIndex(of: item) else { return nil }
        // One section with the day pills off (no thread chrome here).
        let path = IndexPath(item: index, section: 0)
        return view.layoutAttributesForItem(at: path).map { $0.frame.minY - view.contentOffset.y }
    }

    /// The `index`th top-level comment of `stream`.
    private static func topLevelItem(_ index: Int, in stream: CommentStream) -> StreamItem? {
        let items = stream.debugItems.filter { item in
            guard case .comment(let id) = item else { return false }
            return stream.streamModels[id]?.parentID == nil
        }
        return items.indices.contains(index) ? items[index] : nil
    }

    // MARK: The text page opens locked (#2844 § 1, the owner 2026-12-11)

    /// ⚠️ A TEXT PAGE OPENS LOCKED, ITS THREADS RUNNING ON TO THE PAGE'S END:
    /// the card and the most popular threads, past the room between the bar
    /// and the toolbar to the page's foot, under the toolbar, no "See all" —
    /// and nothing scrolls: a swipe up is the next post, the ↑↓ greyed. On a
    /// Pro Max, a Pro and an SE.
    @Test(arguments: [Self.proMax, Self.pro, Self.se])
    func aTextPageOpensLockedWithItsThreadsRunningOnToThePagesEnd(_ size: CGSize) async {
        let (controller, window) = panel(PagedComments(count: 40, pageSize: 40), size: size)
        defer { window.isHidden = true }
        let stream = controller.popular
        #expect(await settle { Self.cut(stream) })
        let items = stream.debugItems
        #expect(items.first == .caption, "\(size): the caption leads")
        let shown = Self.topLevelCount(items)
        #expect(shown > 0 && shown < 40, "\(size): \(shown) threads")
        #expect(!items.contains(.seeAll), "\(size): a text page ends on See all")
        let reach = stream.debugCutRoom + (controller.engagedStreamInsets?.bottom ?? 0)
        #expect(await settle { Self.rowsHeight(stream, controller) >= reach - 1 },
                "\(size): \(Self.rowsHeight(stream, controller)) of rows short of the page's end at \(reach)")
        #expect(!stream.streamFitsItsRoom, "\(size): nothing runs on under the toolbar")
        #expect(controller.textPage.holdsList, "\(size): the page opened unlocked")
        #expect(stream.streamIsAtTop && !stream.streamIsAtBottom)
        let up = stream.debugBeginDrag(velocity: CGPoint(x: 0, y: -600))
        #expect(up == .next, "\(size): a locked list kept a swipe up")
        controller.syncTextPageToolbar()
        #expect(!controller.textPage.toolbarState.arrowEnabled, "\(size): the arrow is live on a locked list")
        #expect(controller.textPage.toolbarState.moreEnabled, "\(size): the read item cannot unlock the list")
    }

    /// The opening's request is sized on the smallest row a comment can be
    /// (`TextPageOpening`): never taller than a one-line comment really
    /// stands, or the screen would not fill.
    @Test func theOpeningsSmallestRowIsNoTallerThanAOneLineComment() async throws {
        let (controller, window) = panel(PagedComments(count: 6, pageSize: 40), size: Self.proMax)
        defer { window.isHidden = true }
        let stream = controller.popular
        #expect(await settle { Self.laidOut(stream) && Self.topLevelCount(stream.debugItems) == 6 })
        let index = try #require(stream.debugItems.firstIndex(of: .comment("c1")), "no one-line comment")
        let row = try #require(stream.collectionView.layoutAttributesForItem(at: IndexPath(item: index, section: 0)))
        #expect(row.frame.height >= TextPageOpening.smallestCommentRow - 0.5,
                "a one-line comment stands \(row.frame.height), counted \(TextPageOpening.smallestCommentRow)")
    }

    /// ⚠️ EVERY ARRIVAL LOCKS AGAIN, AT THE TOP: the threads the toolbar
    /// appended let go, the list back at its top.
    @Test func everyArrivalLocksThePageAgainAtItsTop() async {
        let (controller, window) = panel(PagedComments(count: 40, pageSize: 40))
        defer { window.isHidden = true }
        let stream = controller.popular
        #expect(await settle { Self.cut(stream) })
        let opening = Self.topLevelCount(stream.debugItems)
        controller.textPage.loadMore()
        #expect(!controller.textPage.holdsList, "the centre left the list locked")
        #expect(Self.topLevelCount(stream.debugItems) > opening)
        stream.debugScroll(to: stream.debugTailOffset, userScroll: true)

        controller.textPage.arrive()
        #expect(controller.textPage.holdsList, "the arrival left the list unlocked")
        #expect(Self.topLevelCount(stream.debugItems) == opening, "the appended threads stayed")
        #expect(stream.streamIsAtTop, "the page arrived off its top")
    }

    /// ⚠️ AN ARRIVAL ON A PAGE THAT DRAWS ITS CARD (the device crash of
    /// 2026-12-11): the card is reconfigured once, never listed twice — UIKit
    /// aborts on a duplicate identifier.
    @Test func anArrivalOnAPageWithItsCardReconfiguresTheCardOnce() async {
        let (controller, window) = panel(PagedComments(count: 40, pageSize: 40))
        defer { window.isHidden = true }
        controller.captionCard = TextPageCaptionCard(bind: { _ in })
        let stream = controller.popular
        #expect(await settle { Self.cut(stream) && stream.debugItems.contains(.caption) })
        controller.textPage.loadMore()
        controller.textPage.arrive()
        #expect(controller.textPage.holdsList)
        #expect(stream.debugItems.filter { $0 == .caption }.count == 1)
    }

    /// ⚠️ LOCKED, THE PAGE'S DRAGS ARE THE SCREEN'S: the first post's close
    /// down, and up the close of a page opened on its own (#628) — though
    /// the list runs on under the toolbar. Unlocked mid-list, they are the
    /// list's.
    @Test func aLockedPageYieldsItsDragsToTheScreensCloses() async {
        let (controller, window) = panel(PagedComments(count: 40, pageSize: 40))
        defer { window.isHidden = true }
        let stream = controller.popular
        #expect(await settle { Self.cut(stream) })
        #expect(!stream.streamIsAtBottom)
        #expect(controller.yieldsUpwardDrag, "a locked page kept a swipe up from its close")
        #expect(controller.yieldsDownwardDrag)
        controller.textPage.loadMore()
        let top = -stream.collectionView.adjustedContentInset.top
        stream.debugScroll(to: (top + stream.debugTailOffset) / 2, userScroll: true)
        #expect(!controller.yieldsUpwardDrag && !controller.yieldsDownwardDrag, "mid-list, the screen took a drag")
    }

    /// ⚠️ A PAGE HOLDING EVERY COMMENT, MORE THAN ITS ROOM SHOWS, STILL
    /// UNLOCKS: the centre ("All n comments") stays live while locked, and
    /// its tap unlocks onto the first thread the toolbar hid.
    @Test func aLockedPageHoldingEverythingUnlocksOntoTheHiddenThreads() async throws {
        var found: (PostDetailViewController, UIWindow)?
        for count in 4...12 where found == nil {
            let made = panel(PagedComments(count: count, pageSize: 40), size: Self.se)
            let stream = made.0.popular
            if await settle({ Self.laidOut(stream) && Self.topLevelCount(stream.debugItems) == count }),
               Self.hidesARow(stream) {
                found = made
            } else {
                made.1.isHidden = true
            }
        }
        let (controller, window) = try #require(found, "no count fills an SE past its room")
        defer { window.isHidden = true }
        let stream = controller.popular
        controller.syncTextPageToolbar()
        #expect(controller.textPage.toolbarState.moreEnabled, "a locked page with hidden rows has no way in")
        #expect((controller.textPage.toolbarState.moreCount ?? 0) > 0, "the hidden comments are counted as none")
        controller.textPage.loadMore()
        #expect(!controller.textPage.holdsList)
        #expect(stream.debugGentleTargets.last.map { $0 > -stream.collectionView.adjustedContentInset.top } == true,
                "the list did not head for the hidden threads")
    }

    /// A Pro Max holds more threads than an SE.
    @Test func aLargerRoomHoldsMoreThreads() async {
        func shown(_ size: CGSize) async -> Int {
            let (controller, window) = panel(PagedComments(count: 40, pageSize: 40), size: size)
            defer { window.isHidden = true }
            let stream = controller.popular
            _ = await settle { Self.cut(stream) }
            return Self.topLevelCount(stream.debugItems)
        }
        let large = await shown(Self.proMax)
        let small = await shown(Self.se)
        #expect(large > small, "Pro Max \(large), SE \(small)")
    }

    /// When it all fits: every comment, nothing to load, the stream no
    /// taller than its room.
    @Test func aPopularThatFitsShowsEverything() async {
        let (controller, window) = panel(PagedComments(count: 3, pageSize: 40))
        defer { window.isHidden = true }
        let stream = controller.popular
        #expect(await settle { Self.laidOut(stream) && Self.topLevelCount(stream.debugItems) == 3 })
        #expect(!stream.debugItems.contains(.seeAll))
        #expect(stream.streamIsAtTop && stream.streamIsAtBottom, "a stream that fits is at both edges")
        #expect(stream.streamFitsItsRoom, "a stream that fits scrolls")
        controller.seedCommentCount(3)
        controller.syncTextPageToolbar()
        #expect(controller.textPage.toolbarState.moreCount == 0)
        #expect(!controller.textPage.toolbarState.showsMore, "everything is shown and the read item stays")
        #expect(!controller.textPage.toolbarState.arrowEnabled, "the arrow is live on a list that fits")
    }

    /// ⚠️ NO COMPOSER BAR ON A TEXT PAGE: the screen's toolbar stands in its
    /// place. The sheet's composer stays.
    @Test func aTextPageHasNoComposerBar() {
        let (page, pageWindow) = panel(PagedComments(count: 3, pageSize: 40))
        defer { pageWindow.isHidden = true }
        #expect(page.composeBar.isHidden, "a text page kept its composer bar")
        let (sheet, sheetWindow) = panel(PagedComments(count: 3, pageSize: 40), room: .sheet)
        defer { sheetWindow.isHidden = true }
        #expect(!sheet.composeBar.isHidden, "the sheet lost its composer")
    }

    /// ⚠️ THE PAGE CARRIES ITS OWN SOFT EDGE (#2844, the owner's second
    /// check): UIKit's soft scroll edge stands on a pocket at the page's own
    /// foot, as tall as the toolbar's zone, so it slides with the page; the
    /// streams wear it, the one on screen under the pocket.
    @Test func aTextPageWearsItsOwnSoftEdgeAtItsFoot() async {
        let (controller, window) = panel(PagedComments(count: 40, pageSize: 40))
        defer { window.isHidden = true }
        #expect(await settle { Self.cut(controller.popular) })
        controller.view.layoutIfNeeded()
        let edge = controller.bottomEdge
        let pocket = controller.engagedLayout.pagePocket
        #expect(edge.isWorn && edge.isShown, "the page wears no soft edge")
        #expect(edge.pocket === pocket, "the edge stands on \(String(describing: edge.pocket))")
        #expect(pocket.superview === controller.view, "the pocket is not the page's")
        #expect(edge.scrollView === controller.stream.collectionView)
        let zone = (controller.engagedStreamInsets?.bottom ?? 0) - controller.engagedFooterClearance
        #expect(abs(pocket.frame.maxY - controller.view.bounds.maxY) < 0.5, "the pocket is off the page's foot")
        #expect(abs(pocket.frame.height - zone) < 0.5, "the pocket is \(pocket.frame.height) tall, the zone \(zone)")
        #expect(controller.popular.collectionView.bottomEdgeEffect.style == .soft)
    }

    // MARK: The toolbar's loads (#2844 § 3, § 5)

    /// ⚠️ THE READ ITEM APPENDS IN PLACE AND LANDS ON THE FIRST NEW COMMENT:
    /// about ten threads more, below; the rows on screen stay where they
    /// were, then the list scrolls to the first new thread. The count follows
    /// the comments left.
    @Test func appendKeepsThePlaceAndLandsOnTheFirstNewComment() async throws {
        let (controller, window) = panel(PagedComments(count: 40, pageSize: 40))
        defer { window.isHidden = true }
        controller.seedCommentCount(40)
        let stream = controller.popular
        #expect(await settle { Self.cut(stream) })
        let before = Self.topLevelCount(stream.debugItems)
        controller.syncTextPageToolbar()
        #expect(controller.textPage.toolbarState.moreCount == Int64(40 - before))
        let firstComment = try #require(Self.topLevelItem(0, in: stream))
        let firstY = try #require(Self.screenY(of: firstComment, in: stream))

        controller.textPage.loadMore()
        #expect(Self.topLevelCount(stream.debugItems) == before + TextPageToolbarRule.threadsPerLoad)
        let kept = try #require(Self.screenY(of: firstComment, in: stream))
        #expect(abs(kept - firstY) < 1, "the append moved the list: \(firstY) → \(kept)")
        let left = 40 - before - TextPageToolbarRule.threadsPerLoad
        #expect(controller.textPage.toolbarState.moreCount == Int64(left))

        let firstNew = try #require(Self.topLevelItem(before, in: stream))
        let view = stream.collectionView
        func target() -> CGFloat? {
            view.layoutIfNeeded()
            guard let index = stream.debugItems.firstIndex(of: firstNew),
                  let frame = view.layoutAttributesForItem(at: IndexPath(item: index, section: 0))?.frame
            else { return nil }
            return TextPageToolbarRule.landingOffset(
                rowMinY: frame.minY, topInset: view.adjustedContentInset.top, tail: stream.debugTailOffset,
                breath: Spacing.sm
            )
        }
        // The landing animates on screen; a test host runs none to its end.
        let landing = try #require(stream.debugGentleTargets.last, "the list did not head for the new comments")
        let expected = try #require(target())
        #expect(abs(landing - expected) < 1, "the list headed for \(landing), the first new comment is at \(expected)")
        #expect(!stream.streamFitsItsRoom, "the list does not scroll after a load")
        #expect(!controller.textPage.holdsList, "the centre left the list locked")
    }

    /// ⚠️ RECENT PREPENDS WITHOUT MOVING: the centre adds the older page
    /// above, and the row on screen stays where it was; no "Earlier
    /// comments" row on a text page.
    @Test func recentPrependsTheOlderPageWithoutMovingTheList() async throws {
        let provider = PagedComments(count: 30, pageSize: 12)
        let (controller, window) = panel(provider)
        defer { window.isHidden = true }
        controller.showStream(.recent, animated: false)
        let stream = controller.recent
        #expect(await settle { Self.laidOut(stream) && stream.debugCommentCount == 12 })
        #expect(!stream.debugItems.contains(.earlier), "a text page shows Earlier comments")
        let view = stream.collectionView
        stream.debugScroll(to: -view.adjustedContentInset.top, userScroll: true)
        let firstComment = try #require(stream.debugItems.first { if case .comment = $0 { true } else { false } })
        // The room above a short stream follows its rows' own sizing a turn
        // later (`followContentSizeSoon`): read before, it is out of date.
        stream.syncBottomAnchor()
        let before = try #require(Self.screenY(of: firstComment, in: stream))
        controller.textPage.loadMore()
        #expect(await settle { stream.debugCommentCount == 24 })
        _ = await settle { Self.screenY(of: firstComment, in: stream).map { abs($0 - before) < 1 } ?? false }
        let after = try #require(Self.screenY(of: firstComment, in: stream))
        #expect(abs(after - before) < 1, "the list moved: \(before) → \(after)")
        #expect(await provider.olderPagesAsked == 1)
    }

    /// The next ranked page is asked for ahead, so the tap is instant: as
    /// soon as what is held runs short of another tap's worth — once the
    /// reader reads on. Locked, the page holds the screenful it asked for.
    @Test func aTextPageAsksForTheNextRankedPageAheadOnceUnlocked() async {
        let provider = PagedComments(count: 60, pageSize: 12)
        let (controller, window) = panel(provider)
        defer { window.isHidden = true }
        #expect(await settle { Self.cut(controller.popular) })
        #expect(await provider.rankedPagesAsked == 1, "a locked page asked for a page ahead")
        controller.textPage.loadMore()
        #expect(await settle { await provider.rankedPagesAsked >= 2 }, "no page asked for ahead")
    }

    // MARK: The drag at the end turns the page (#2844 § 1, § 2)

    /// ⚠️ A STREAM THAT FITS TURNS ON ANY VERTICAL DRAG: up to the next post;
    /// down to the previous where the feed has one, the first post's close
    /// otherwise.
    @Test func aStreamThatFitsTurnsOnAnyVerticalDrag() async {
        let log = FeedLog()
        let (controller, window) = panel(PagedComments(count: 3, pageSize: 40), log: log)
        defer { window.isHidden = true }
        let stream = controller.popular
        #expect(await settle { Self.laidOut(stream) && Self.topLevelCount(stream.debugItems) == 3 })
        #expect(stream.streamFitsItsRoom)
        #expect(stream.debugBeginDrag(velocity: CGPoint(x: 0, y: -600)) == .next)
        #expect(stream.debugBeginDrag(velocity: CGPoint(x: 0, y: 600)) == nil, "the first post went back")
        log.pagesBack = true
        #expect(stream.debugBeginDrag(velocity: CGPoint(x: 0, y: 600)) == .previous)
        #expect(stream.debugBeginDrag(velocity: CGPoint(x: 600, y: 100)) == nil, "a sideways drag turned the page")
    }

    /// ⚠️ ONCE THE LIST SCROLLS, ONLY A DRAG THAT STARTS AT AN END TURNS: at
    /// the bottom up to the next post, at the top down to the previous; a
    /// drag mid-list, or one that caught a fling at the end, stays the list's.
    @Test func onceTheListScrollsOnlyADragStartedAtAnEndTurns() async throws {
        let log = FeedLog()
        log.pagesBack = true
        let (controller, window) = panel(PagedComments(count: 40, pageSize: 40), log: log)
        defer { window.isHidden = true }
        let stream = controller.popular
        #expect(await settle { Self.cut(stream) })
        controller.textPage.loadMore()
        #expect(await settle { !stream.streamFitsItsRoom })
        let view = stream.collectionView
        let top = -view.adjustedContentInset.top
        let up = CGPoint(x: 0, y: -600), down = CGPoint(x: 0, y: 600)
        stream.debugScroll(to: stream.debugTailOffset, userScroll: true)
        #expect(stream.debugBeginDrag(velocity: up) == .next, "a drag starting at the end stayed on the post")
        #expect(stream.debugBeginDrag(velocity: up, isMoving: true) == nil, "a fling reaching the end turned the page")
        #expect(stream.debugBeginDrag(velocity: down) == nil, "a drag down from the end left the list")
        stream.debugScroll(to: (top + stream.debugTailOffset) / 2, userScroll: true)
        #expect(stream.debugBeginDrag(velocity: up) == nil, "a drag mid-list turned the page")
        #expect(stream.debugBeginDrag(velocity: down) == nil, "a drag mid-list turned the page")
        stream.debugScroll(to: top, userScroll: true)
        #expect(stream.debugBeginDrag(velocity: down) == .previous)
        #expect(stream.debugBeginDrag(velocity: up) == nil)
    }

    /// The arrow follows the reader once the list scrolls: ↓ in its upper
    /// part, ↑ once down.
    @Test func theArrowFollowsTheReader() async throws {
        let (controller, window) = panel(PagedComments(count: 40, pageSize: 40))
        defer { window.isHidden = true }
        let stream = controller.popular
        #expect(await settle { Self.cut(stream) })
        controller.syncTextPageToolbar()
        #expect(!controller.textPage.toolbarState.arrowEnabled, "the arrow is live on a locked list")
        controller.textPage.loadMore()
        #expect(await settle { !stream.streamFitsItsRoom })
        let view = stream.collectionView
        stream.debugScroll(to: -view.adjustedContentInset.top, userScroll: true)
        controller.syncTextPageToolbar()
        #expect(controller.textPage.toolbarState.arrow == .down && controller.textPage.toolbarState.arrowEnabled)
        stream.debugScroll(to: stream.debugTailOffset, userScroll: true)
        controller.syncTextPageToolbar()
        #expect(controller.textPage.toolbarState.arrow == .up)
        controller.textPage.jump()
        // The scroll animates on screen; a test host runs none to its end.
        #expect(stream.debugGentleTargets.last == -view.adjustedContentInset.top, "the arrow did not head for the top")
    }

    /// VoiceOver: the page offers "Next post" and "Previous post" — the
    /// feed's own page change — and says so when there is nowhere to go.
    @Test func voiceOverOffersTheNextAndThePreviousPost() throws {
        let log = FeedLog()
        let (controller, window) = panel(PagedComments(count: 3, pageSize: 40), log: log)
        defer { window.isHidden = true }
        let actions = try #require(controller.view.accessibilityCustomActions)
        #expect(actions.map(\.name) == ["Next post", "Previous post"])
        #expect(actions[0].actionHandler?(actions[0]) == true)
        #expect(actions[1].actionHandler?(actions[1]) == true)
        #expect(log.turns == [.next, .previous])
        log.offers = [.next]
        #expect(actions[1].actionHandler?(actions[1]) == false, "the first post went back")
        #expect(log.turns == [.next, .previous])
    }

    // MARK: The comments sheet keeps its links (#2298)

    /// ⚠️ THE SHEET'S POPULAR FITS ITS ROOM, whole threads only, "See all"
    /// last — on a Pro Max, a Pro and an SE, measured against the device's
    /// own room.
    @Test(arguments: [Self.proMax, Self.pro, Self.se])
    func popularShowsTheWholeThreadsThatFitThenSeeAll(_ size: CGSize) async {
        let (controller, window) = panel(PagedComments(count: 40, pageSize: 40), size: size, room: .sheet)
        defer { window.isHidden = true }
        let stream = controller.popular
        #expect(await settle { Self.laidOut(stream) && stream.debugItems.last == .seeAll })
        let items = stream.debugItems
        #expect(items.first == .caption, "\(size): the caption leads")
        let shown = Self.topLevelCount(items)
        #expect(shown > 0 && shown < 40, "\(size): \(shown) threads")
        #expect(items.filter { $0 == .seeAll }.count == 1)
        // The rows realise their own heights a turn later.
        #expect(await settle { Self.rowsHeight(stream, controller) <= stream.debugCutRoom + 1 },
                "\(size): \(Self.rowsHeight(stream, controller)) of rows in a room of \(stream.debugCutRoom)")
        // Nothing paged: the room is filled by Popular's first page alone.
        try? await Task.sleep(for: .milliseconds(200))
        #expect(stream.debugCommentCount == 40)
    }

    /// ⚠️ LONG WORDS TAKE HALF THE ROOM (#3174) AND POPULAR NEVER SHOWS ZERO:
    /// the post cut at half, the whole threads that fit under it, "See all".
    @Test(arguments: [Self.pro, Self.se])
    func aLongPostLeavesHalfTheRoomToItsComments(_ size: CGSize) async {
        let caption = Array(
            repeating: "A caption that goes on and on about the light over the harbour at dawn.", count: 40
        ).joined(separator: " ")
        let (controller, window) = panel(
            PagedComments(count: 20, pageSize: 20), size: size, caption: caption, room: .sheet
        )
        defer { window.isHidden = true }
        let stream = controller.popular
        #expect(await settle { Self.laidOut(stream) && stream.debugItems.last == .seeAll })
        let items = stream.debugItems
        #expect(items.first == .caption)
        #expect(Self.topLevelCount(items) >= 1, "\(size): \(items)")
        #expect(await settle { Self.rowsHeight(stream, controller) <= stream.debugCutRoom + 1 },
                "\(size): \(Self.rowsHeight(stream, controller)) of rows in a room of \(stream.debugCutRoom)")
    }

    /// The sheet's Popular is not paged: its first ranked page only.
    @Test func popularAsksForItsFirstPageOnly() async {
        let provider = PagedComments(count: 60, pageSize: 12)
        let (controller, window) = panel(provider, room: .sheet)
        defer { window.isHidden = true }
        let stream = controller.popular
        #expect(await settle { Self.laidOut(stream) && stream.debugItems.last == .seeAll })
        // Scrolled to its end, nothing more is asked.
        let view = stream.collectionView
        stream.debugScroll(to: max(-view.adjustedContentInset.top,
                                   view.contentSize.height + view.adjustedContentInset.bottom - view.bounds.height),
                           userScroll: true)
        view.layoutIfNeeded()
        try? await Task.sleep(for: .milliseconds(300))
        #expect(await provider.rankedPagesAsked == 1)
    }

    /// "See all n comments" turns to Recent, and says the post's count.
    @Test func seeAllTurnsToRecent() async throws {
        let (controller, window) = panel(PagedComments(count: 40, pageSize: 40), room: .sheet)
        defer { window.isHidden = true }
        controller.seedCommentCount(40)
        let stream = controller.popular
        #expect(await settle { Self.laidOut(stream) && stream.debugItems.last == .seeAll })
        // The last row, brought on screen.
        let view = stream.collectionView
        view.contentOffset.y = max(-view.adjustedContentInset.top,
                                   view.contentSize.height + view.adjustedContentInset.bottom - view.bounds.height)
        let cell = try #require(await settleCell(.seeAll, in: stream))
        #expect(cell.content?.title == "See all 40 comments")
        _ = cell.accessibilityActivate()
        #expect(await settle { controller.visibleStreamKind == .recent })
    }

    private func settleCell(_ item: StreamItem, in stream: CommentStream) async -> CommentStreamLinkCell? {
        _ = await settle { Self.cell(for: item, in: stream) != nil }
        return Self.cell(for: item, in: stream) as? CommentStreamLinkCell
    }

    /// The sheet's Recent in its room: its newest page, "Earlier comments" at
    /// its top; older pages only on the row's tap — never by themselves as
    /// the reader scrolls up — and once all is in, the row goes and the
    /// caption is the top.
    @Test func recentLoadsOlderPagesOnlyOnTheRowsTap() async throws {
        let provider = PagedComments(count: 30, pageSize: 12)
        let (controller, window) = panel(provider, room: .sheet)
        defer { window.isHidden = true }
        controller.showStream(.recent, animated: false)
        let stream = controller.recent
        #expect(await settle { Self.laidOut(stream) && stream.debugItems.first == .earlier })
        #expect(!stream.debugItems.contains(.caption), "the caption waits above the older pages")
        // Up to the top: nothing loads by itself.
        stream.debugScroll(to: -stream.collectionView.adjustedContentInset.top, userScroll: true)
        stream.collectionView.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(300))
        #expect(await provider.olderPagesAsked == 0)
        #expect(stream.debugCommentCount == 12)

        for loaded in [24, 30] {
            stream.debugScroll(to: -stream.collectionView.adjustedContentInset.top, userScroll: true)
            let row = try #require(await settleCell(.earlier, in: stream), "no Earlier comments row")
            _ = row.accessibilityActivate()
            #expect(await settle { stream.debugCommentCount == loaded }, "\(stream.debugCommentCount) loaded")
        }
        #expect(await provider.olderPagesAsked == 2)
        #expect(await settle { stream.debugItems.first == .caption }, "the caption is the top once all is in")
        #expect(!stream.debugItems.contains(.earlier))
    }

    /// ⚠️ THE SHEET'S OLDER PAGE LANDS WITHOUT MOVING THE LIST: the row on
    /// screen under "Earlier comments" stays where it was.
    @Test func anOlderPageLandsWithoutMovingTheList() async throws {
        let provider = PagedComments(count: 30, pageSize: 12)
        let (controller, window) = panel(provider, room: .sheet)
        defer { window.isHidden = true }
        controller.showStream(.recent, animated: false)
        let stream = controller.recent
        #expect(await settle { Self.laidOut(stream) && stream.debugItems.first == .earlier })
        let view = stream.collectionView
        stream.debugScroll(to: -view.adjustedContentInset.top, userScroll: true)
        let row = try #require(await settleCell(.earlier, in: stream))
        // The first comment under the row, and where it stands on screen.
        let firstComment = try #require(stream.debugItems.first { if case .comment = $0 { true } else { false } })
        let before = try #require(Self.screenY(of: firstComment, in: stream))
        _ = row.accessibilityActivate()
        #expect(await settle { stream.debugCommentCount == 24 })
        // The hold refines over a few layout passes (the rows realised at the
        // new offset settle their heights): read once it has stayed.
        _ = await settle { Self.screenY(of: firstComment, in: stream).map { abs($0 - before) < 1 } ?? false }
        let after = try #require(Self.screenY(of: firstComment, in: stream))
        #expect(abs(after - before) < 1, "the list moved: \(before) → \(after)")
    }

    /// A failed older page: a retry in place, on the same row.
    @Test func aFailedOlderPageOffersARetryInPlace() async throws {
        let provider = PagedComments(count: 30, pageSize: 12)
        await provider.setFailsOlderPages(true)
        let (controller, window) = panel(provider, room: .sheet)
        defer { window.isHidden = true }
        controller.showStream(.recent, animated: false)
        let stream = controller.recent
        #expect(await settle { Self.laidOut(stream) && stream.debugItems.first == .earlier })
        stream.debugScroll(to: -stream.collectionView.adjustedContentInset.top, userScroll: true)
        let row = try #require(await settleCell(.earlier, in: stream))
        _ = row.accessibilityActivate()
        #expect(await settle { (Self.cell(for: .earlier, in: stream) as? CommentStreamLinkCell)?.content?.state == .failed })
        #expect(stream.debugCommentCount == 12)
        await provider.setFailsOlderPages(false)
        let retry = try #require(await settleCell(.earlier, in: stream))
        _ = retry.accessibilityActivate()
        #expect(await settle { stream.debugCommentCount == 24 })
    }

    /// The comments sheet reads in its room too: Popular cut, "See all".
    @Test func theSheetCutsPopularToItsRoom() async {
        let detail = PostDetailViewController(
            viewModel: PostDetailViewModel(postID: PostID("p"), repository: NoPostFeed(), commentsProvider: PagedComments(count: 40, pageSize: 40)),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
        )
        detail.seedCaption("A post", timestamp: "2h", authorName: "Ava Moreau")
        SnapCommentsSheetViewController.prepare(detail, commentCount: 40)
        let content = SnapCommentsSheetViewController(panel: detail, walletBadge: nil, onWalletTap: nil)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: Self.pro.width, height: 520))
        window.rootViewController = content
        window.isHidden = false
        defer { window.isHidden = true }
        content.composerBottomInset = 34
        content.loadViewIfNeeded()
        content.view.layoutIfNeeded()
        content.applyPanelInsets()
        let stream = detail.popular
        #expect(await settle { Self.laidOut(stream) && stream.debugItems.last == .seeAll })
        #expect(await settle { Self.rowsHeight(stream, detail) <= stream.debugCutRoom + 1 })
    }

    /// Off the vertical feed (the published text post's sheet), nothing is
    /// cut, and Recent pages as before.
    @Test func withoutAFeedAroundNothingIsCut() async {
        let (controller, window) = panel(PagedComments(count: 40, pageSize: 40), room: .none)
        defer { window.isHidden = true }
        #expect(await settle { Self.laidOut(controller.popular) && Self.topLevelCount(controller.popular.debugItems) == 40 })
        #expect(!controller.popular.debugItems.contains(.seeAll))
        #expect(!controller.recent.debugItems.contains(.earlier))
        #expect(controller.view.accessibilityCustomActions?.isEmpty ?? true)
    }

    // MARK: - The stream links (#2349)

    /// ⚠️ "SEE ALL N COMMENTS" AND "EARLIER COMMENTS" ARE THE BRAND'S TEXT
    /// BUTTON: the primary as text, `subheadline` semibold, the chevron in the
    /// same ink, on the comments' text column, a 44 pt target — in every
    /// state (the loader and the retry keep their place).
    @Test func theStreamLinksAreTheBrandsTextButton() {
        let width: CGFloat = 402
        let contents: [CommentStreamLinkCell.Content] = [
            .init(title: "See all 40 comments", symbol: "core.chevron.right", identifier: "comments.seeAll"),
            .init(title: "12 earlier comments", symbol: "core.chevron.up", identifier: "comments.earlier", placement: .top),
            .init(title: "12 earlier comments", symbol: "core.chevron.up", state: .loading, identifier: "comments.earlier", placement: .top),
            .init(title: "12 earlier comments", symbol: "core.chevron.up", state: .failed, identifier: "comments.earlier", placement: .top),
        ]
        let font = UIFont.scaledFont(forTextStyle: .subheadline, weight: .semibold)
        var heights: [CGFloat] = []
        for content in contents {
            let cell = CommentStreamLinkCell(frame: CGRect(x: 0, y: 0, width: width, height: 100))
            let height = CommentStreamLinkCell.height(of: content, width: width, sizing: cell)
            heights.append(height)
            cell.frame.size.height = height
            cell.layoutIfNeeded()
            let label = cell.debugLabel
            #expect(label.font.fontName == font.fontName && label.font.pointSize == font.pointSize,
                    "\(content.state): \(label.font as UIFont)")
            #expect(label.textColor == Palette.brandText, "\(content.state): not the primary as text")
            #expect(cell.debugChevron.tintColor == Palette.brandText, "\(content.state): the chevron's ink")
            let x = label.convert(label.bounds, to: cell.contentView).minX
            #expect(abs(x - CommentRowView.replyIndent) < 0.5, "\(content.state): off the text column at \(x)")
            let air = content.placement == .top ? CommentStreamLinkCell.threadAir : 0
            #expect(height - air >= CommentStreamLinkCell.minimumTarget, "\(content.state): a \(height - air) pt target")
        }
        #expect(heights[0] == CommentStreamLinkCell.minimumTarget, "See all: the target alone, the thread's own air above it")
        #expect(heights[1] == CommentStreamLinkCell.minimumTarget + Spacing.lg, "Earlier: 16 pt of air before the threads")
        #expect(Set(heights.dropFirst()).count == 1, "the row's height moved with its state: \(heights)")
    }

    /// The thread folds stay as they were: grey footnote — a fold opens
    /// inside a thread, the stream links lead out of what is shown.
    @Test func theThreadFoldsAreUnchanged() throws {
        func label(in view: UIView) -> UILabel? {
            if let label = view as? UILabel { return label }
            return view.subviews.lazy.compactMap { label(in: $0) }.first
        }
        for kind in [CommentThreadToggleRow.Kind.expand(hidden: 3), .collapse] {
            let fold = CommentThreadToggleRow(kind: kind, parentID: "p")
            let text = try #require(label(in: fold))
            let footnote = UIFont.appFont(forTextStyle: .footnote)
            #expect(text.font.fontName == footnote.fontName && text.font.pointSize == footnote.pointSize)
            #expect(text.textColor == .secondaryLabel)
        }
    }

    // MARK: - The rows' height

    /// ⚠️ A REUSED ROW MEASURES ITS BODY AT ITS REAL WIDTH: laid out wide
    /// once, then asked again at the row's width, a two-line comment is two
    /// lines tall — it kept a one-line height, its end under an ellipsis.
    @Test func aReusedRowMeasuresItsBodyAtItsWidth() {
        let cell = ThreadRowCell(frame: CGRect(x: 0, y: 0, width: 900, height: 80))
        let model = CommentDisplayModel(entry: CommentEntry(
            id: "x", authorID: ProfileID("p"), authorName: "Zed Aldrin", authorHandle: "zed",
            body: "The pacing on that last cut is genuinely perfect.", createdAt: Date()
        ))
        cell.row.configure(with: model)
        cell.contentView.layoutIfNeeded()
        let attributes = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: 0, section: 0))
        attributes.frame = CGRect(x: 0, y: 0, width: 370, height: 44)
        let fitted = cell.preferredLayoutAttributesFitting(attributes).frame.height
        let oneLine = UIFont.appFont(forTextStyle: .body).lineHeight
        #expect(fitted > 70, "the two-line body measured \(fitted)")
        // ⚠️ AND DRAWN WHOLE where it lands (the owner's device, 2026-11-02):
        // laid out at the measured frame, the body is two lines — never one
        // line under an ellipsis in a row two lines tall.
        cell.frame = CGRect(x: 0, y: 0, width: 370, height: fitted)
        cell.setNeedsLayout()
        cell.layoutIfNeeded()
        let label = cell.row.bodyTextLabel
        #expect(label.bounds.height > oneLine * 1.5, "the body drew \(label.bounds.height) in a row of \(fitted)")
        #expect(abs(label.preferredMaxLayoutWidth - label.bounds.width) < 1,
                "the body was told \(label.preferredMaxLayoutWidth) for a width of \(label.bounds.width)")
    }

    /// The body's width comes from the row's: less the indent, the disc and
    /// the gap — never the label's frame from a previous pass.
    @Test func theBodyWidthIsTheRowsLessItsColumn() {
        #expect(CommentRowView.bodyWidth(rowWidth: 370, indent: 0, avatar: 39) == 370 - 39 - Spacing.sm)
        #expect(CommentRowView.bodyWidth(rowWidth: 370, indent: 47, avatar: 39) == 370 - 47 - 39 - Spacing.sm)
    }

    // MARK: - The hidden stream (#2855)

    /// A text page in its feed, its post drawn as its card and its count known
    /// before its view loads — as the feed builds one ahead: it opens on Popular.
    private func textPage(_ provider: PagedComments, comments: Int64) -> (PostDetailViewController, UIWindow) {
        let controller = PostDetailViewController(
            viewModel: PostDetailViewModel(postID: PostID("p"), repository: NoPostFeed(), commentsProvider: provider),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
        )
        controller.captionCard = TextPageCaptionCard(standsOnTextPage: true) { _ in }
        controller.seedCommentCount(comments)
        let window = UIWindow(frame: CGRect(origin: .zero, size: Self.pro))
        window.rootViewController = controller
        window.isHidden = false
        controller.setEngagedInsets(top: 100, bottomInset: 34)
        controller.joinFeed(feedPage(FeedLog()))
        controller.seedCaption("A text post", timestamp: "2h", authorName: "Ava Moreau")
        return (controller, window)
    }

    /// ⚠️ RECENT, HIDDEN BESIDE POPULAR, DRAWS NOTHING UNTIL SHOWN: its first
    /// page arrives and is counted, and nothing is applied or laid out — the
    /// 0.4–1.5 s that the feed's staged builds spent on it.
    @Test func aTextPagesHiddenRecentDrawsNothingUntilShown() async {
        let (controller, window) = textPage(PagedComments(count: 30, pageSize: 20), comments: 30)
        defer { window.isHidden = true }
        #expect(controller.visibleStreamKind == .popular, "the premise: the page opens on Popular")
        #expect(await settle { controller.commentCount == 20 }, "Recent's page never arrived")
        #expect(await settle { controller.popular.commentsLoaded })

        let recent = controller.recent
        #expect(recent.debugApplyCount == 0, "the hidden stream applied \(recent.debugApplyCount) times")
        #expect(!recent.commentsLoaded, "the hidden stream rendered its comments")
        #expect(recent.debugHoldsHiddenWork, "the hidden stream holds nothing for its showing")
        #expect(recent.collectionView.numberOfSections == 0 || recent.collectionView.numberOfItems(inSection: 0) == 0)
    }

    /// The tab's switch draws it at once, from what it held: no bones, nothing asked.
    @Test func switchingToRecentDrawsItAtOnceFromWhatItHeld() async {
        let provider = PagedComments(count: 30, pageSize: 20)
        let (controller, window) = textPage(provider, comments: 30)
        defer { window.isHidden = true }
        #expect(await settle { controller.commentCount == 20 })

        controller.showStream(.recent, animated: false)

        let recent = controller.recent
        #expect(controller.visibleStreamKind == .recent)
        #expect(recent.commentsLoaded, "the switch showed Recent without its comments")
        #expect(recent.debugCommentCount == 20)
        #expect(recent.debugSkeletonRowCount == 0, "the switch showed bones over held comments")
        #expect(!recent.debugHoldsHiddenWork)
        // Shown once, it holds nothing again: back on Popular, it keeps up.
        controller.showStream(.popular, animated: false)
        recent.applyStream(animated: false)
        #expect(!recent.debugHoldsHiddenWork, "a stream shown once held its work again")
    }

    /// A notification's landing on Recent (#2715) still lands: the page opens
    /// on Recent, which draws and finds the first unseen comment.
    @Test func theUnseenLandingStillLandsOnRecent() async {
        let (controller, window) = textPage(PagedComments(count: 30, pageSize: 20), comments: 30)
        defer { window.isHidden = true }
        #expect(await settle { controller.commentCount == 20 })

        controller.landOnUnseenComments(newCommenters: 1)

        #expect(controller.visibleStreamKind == .recent, "the landing did not open on Recent")
        #expect(controller.recent.commentsLoaded, "Recent had nothing to land on")
        #expect(controller.unseenLanding == nil, "the landing never found its comment")
    }

    /// ⚠️ THE PANEL MOUNTED OVER ITS STAND-IN REPLAYS NOTHING (the owner's
    /// device, 2026-12-12): the rows the stand-in drew stay as they are, and
    /// only those that take the place of its bones rise in.
    @Test func thePanelOverItsStandInRevealsOnlyWhatReplacedItsBones() async throws {
        let (controller, window) = textPage(PagedComments(count: 30, pageSize: 20), comments: 30)
        defer { window.isHidden = true }
        let stream = controller.popular
        #expect(await settle { Self.cut(stream) })
        let visible = stream.collectionView.indexPathsForVisibleItems.sorted().compactMap { path -> String? in
            guard case .comment(let id) = stream.streamDataSource.itemIdentifier(for: path) else { return nil }
            return id
        }
        try #require(visible.count > 2, "the premise: rows on screen")

        controller.revealRowsPastStandIn(drawn: Set(visible))
        #expect(stream.debugRevealedRows.isEmpty, "rows the stand-in drew arrived again: \(stream.debugRevealedRows)")
        #expect(stream.debugPlayedArrivals.isEmpty)

        let drawn = Set(visible.prefix(2))
        controller.revealRowsPastStandIn(drawn: drawn)
        #expect(!stream.debugRevealedRows.isEmpty, "the rows over its bones never rose in")
        #expect(stream.debugRevealedRows.allSatisfy { !drawn.contains($0) })
    }

    /// The comments sheet (a media post's) and any panel that does not draw
    /// the post as its card keep both streams drawn as before.
    @Test func aPanelWithoutTheCardHoldsNothing() async {
        let controller = PostDetailViewController(
            viewModel: PostDetailViewModel(
                postID: PostID("p"), repository: NoPostFeed(), commentsProvider: PagedComments(count: 30, pageSize: 20)
            ),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
        )
        controller.seedCommentCount(30)
        let window = UIWindow(frame: CGRect(origin: .zero, size: Self.pro))
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true }
        #expect(controller.visibleStreamKind == .popular)
        #expect(await settle { controller.recent.commentsLoaded }, "the sheet's Recent waited to be shown")
        #expect(controller.recent.debugApplyCount > 0)
    }
}
