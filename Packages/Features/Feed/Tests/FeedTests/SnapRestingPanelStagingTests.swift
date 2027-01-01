import CoreModels
import CoreStorage
import EntityStore
import FeedInterface
import MediaCore
import MediaCoreFixtures
import MediaPlayback
import PostGridSeam
import Testing
import TestSupport
import ThreadKit
import UIKit
@testable import Feed
@testable import PostSurfaces

/// A text page's panel is built OFF THE GESTURE (#2855, the owner
/// 2026-12-11: a tap or a swipe never waits on layout).
///
/// - the settle, `willDisplay`, the release of a drag, the ceiling and a
///   drive's frames only ASK; the quiet turns after them build, one stage
///   each (`SnapRestingPanelStaging`);
/// - a panel built ahead is only re-parented at its mount;
/// - a page not built yet shows its stand-in, which its panel replaces once
///   the screen is quiet, and never stays;
/// - and every page whose post has arrived can be reached: the readiness
///   gate that stranded the viewer twice is gone.
///
/// The turns and the quiet signal are the test's own (`Turns`): nothing here
/// waits on the run loop.
@MainActor
struct SnapRestingPanelStagingTests {
    private func model(_ id: String, media: URL?) -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID(id), authorID: ProfileID("a"), authorName: "A", metaText: "",
            avatarURL: nil, caption: "caption", mediaURL: media, mediaKind: .image,
            thumbnailURL: nil, audioText: nil, likeCount: 0
        )
    }

    private func media(_ id: String) -> FeedItemDisplayModel {
        model(id, media: URL(string: "https://example.test/\(id).jpg"))
    }

    private func text(_ id: String) -> FeedItemDisplayModel { model(id, media: nil) }

    /// A panel that counts its own layouts.
    @MainActor
    final class CountingPanel: UIViewController {
        private(set) var layouts = 0
        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            layouts += 1
        }
    }

    /// Every panel built, per post, through the factory the app uses.
    @MainActor
    final class Panels {
        private(set) var byPost: [PostID: [UIViewController]] = [:]
        let makesDetail: Bool
        init(makesDetail: Bool = false) { self.makesDetail = makesDetail }
        func make(_ id: PostID) -> UIViewController {
            let panel: UIViewController = makesDetail
                ? PostDetailViewController(
                    viewModel: PostDetailViewModel(postID: id, repository: MuteProvider()),
                    imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
                )
                : CountingPanel()
            byPost[id, default: []].append(panel)
            return panel
        }
        func count(_ id: String) -> Int { byPost[PostID(id)]?.count ?? 0 }
        func last(_ id: String) -> UIViewController? { byPost[PostID(id)]?.last }
    }

    /// The staging's turns and its quiet signal, the test's own.
    @MainActor
    final class Turns {
        var pending: [@MainActor () -> Void] = []
        var quiet = true
        /// One turn, if one was asked.
        @discardableResult
        func runOne() -> Bool {
            guard !pending.isEmpty else { return false }
            pending.removeFirst()()
            return true
        }
        /// Every turn asked, and the ones they ask in turn, up to `limit`.
        func runAll(limit: Int = 50) {
            for _ in 0..<limit where runOne() {}
        }
    }

    private func feed(
        _ models: [FeedItemDisplayModel], panels: Panels?, turns: Turns
    ) -> SnapFeedViewController {
        let controller = SnapFeedViewController(
            viewModel: FeedViewModel(repository: MuteProvider(), unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            makeCommentsPanelContent: panels.map { panels in { id in panels.make(id) } },
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewer: { nil }
        )
        controller.debugPanelStaging.schedule = { turns.pending.append($0) }
        controller.debugPanelStaging.isQuiet = { turns.quiet }
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        controller.seedProjection(models)
        controller.view.layoutIfNeeded()
        controller.beginAppearanceTransition(true, animated: false)
        controller.endAppearanceTransition()
        return controller
    }

    private func pager(of feed: SnapFeedViewController) throws -> UICollectionView {
        try #require(feed.view.subviews.compactMap { $0 as? UICollectionView }.first)
    }

    /// The settle on page `index`, as a swipe's deceleration ends it.
    private func settle(_ feed: SnapFeedViewController, on index: Int) throws {
        let collection = try pager(of: feed)
        collection.setContentOffset(CGPoint(x: 0, y: collection.bounds.height * CGFloat(index)), animated: false)
        collection.layoutIfNeeded()
        feed.scrollViewDidEndDecelerating(collection)
    }

    // MARK: - Built off the gesture

    /// ⚠️ THE SETTLE ONLY ASKS: the page ahead is built on the turns after
    /// it, one stage per turn, never in the settle's own turn — where a panel
    /// built (67–70 ms) held the next swipe.
    @Test func theSettleOnlyAsksAndEachTurnTakesOneStage() {
        let panels = Panels()
        let turns = Turns()
        // A media page first: its own panel is not one of the stages read.
        let feed = feed([media("a"), text("b"), text("c")], panels: panels, turns: turns)

        #expect(panels.count("b") == 0, "the page ahead was built in the settle's turn")
        #expect(!turns.pending.isEmpty, "the settle asked no turn")

        var stages: [String] = []
        for expected in ["make b", "load b", "join b", "finish b"] {
            turns.runOne()
            stages = feed.debugPanelStaging.debugStages
            #expect(stages.last == expected, "one turn took \(stages)")
        }
        #expect(stages == ["make b", "load b", "join b", "finish b"])
        #expect(feed.debugHasRestingPanel(at: 1), "the page ahead was not built")
        #expect(panels.count("b") == 1)
    }

    /// ⚠️ NOTHING IS BUILT IN A GESTURE'S TURN, whatever the gesture asks:
    /// `willDisplay`, the release of a drag, the ceiling, a drive's frames
    /// and the settle — while the screen is busy, the turns build nothing
    /// either; once it is quiet, they do.
    @Test func noGestureHookBuildsAndABusyScreenWaits() throws {
        let panels = Panels()
        let turns = Turns()
        turns.quiet = false
        let feed = feed([text("a"), text("b"), text("c")], panels: panels, turns: turns)
        let collection = try pager(of: feed)
        let page = collection.bounds.height

        feed.debugWillDisplayCell(at: 1)
        var target = CGPoint(x: 0, y: 2 * page)
        feed.scrollViewWillEndDragging(collection, withVelocity: CGPoint(x: 0, y: 3), targetContentOffset: &target)
        _ = feed.debugReachableCeiling()
        try settle(feed, on: 0)
        feed.debugDrivePageSwipe(steps: 6, distance: 200)
        turns.runAll()

        #expect(panels.count("b") == 0 && panels.count("c") == 0, "a gesture's turn built a panel")
        #expect(feed.debugPanelStaging.debugStages.isEmpty, "a busy turn took a stage")

        turns.quiet = true
        feed.debugRunStagedPanels()
        #expect(panels.count("b") == 1, "the quiet turns never built the page ahead")
    }

    // MARK: - The mount is a re-parent

    /// ⚠️ A PANEL BUILT AHEAD IS ONLY RE-PARENTED: no stream applied again,
    /// no layout of its own, at the moment its page scrolls in.
    @Test func aPrebuiltPageMountsWithoutApplyingOrLayingOut() throws {
        let panels = Panels(makesDetail: true)
        let turns = Turns()
        let feed = feed([text("a"), text("b")], panels: panels, turns: turns)
        turns.runAll()
        let detail = try #require(panels.last("b") as? PostDetailViewController)
        let applies = applyCount(of: detail)
        #expect(applies > 0, "the premise: the stage applied its streams")

        feed.debugWillDisplayCell(at: 1)

        #expect(feed.debugPreviewRestingID == PostID("b"), "the page scrolling in mounted nothing")
        #expect(applyCount(of: detail) == applies, "the mount applied a stream again")
        let mount = try #require(feed.debugPanelStaging.debugMounts.last)
        #expect(mount.id == PostID("b") && mount.prebuilt, "the mount prepared the panel itself")
        #expect(detail.parent === feed && detail.view.superview != nil)
    }

    private func applyCount(of detail: PostDetailViewController) -> Int {
        var total = 0
        for stream in detail.streams { total += stream.debugApplyCount }
        return total
    }

    /// The same for a bare panel: its layouts are counted, and the mount adds
    /// none.
    @Test func aPrebuiltBarePanelIsNotLaidOutAgainAtItsMount() throws {
        let panels = Panels()
        let turns = Turns()
        let feed = feed([text("a"), text("b")], panels: panels, turns: turns)
        turns.runAll()
        let panel = try #require(panels.last("b") as? CountingPanel)
        let layouts = panel.layouts

        feed.debugWillDisplayCell(at: 1)

        #expect(panel.view.superview != nil, "the panel was not mounted")
        #expect(panel.layouts == layouts, "the mount laid the panel out \(panel.layouts - layouts) times")
        #expect(panels.count("b") == 1, "the mount built a second panel")
    }

    // MARK: - The stand-in

    /// ⚠️ A PAGE NOT BUILT IN TIME SHOWS ITS STAND-IN, NEVER A BLOCKED
    /// SWIPE: the stand-in holds no pager, and its panel replaces it on the
    /// quiet turns after the settle — engaged, the pager held then.
    @Test func aPageNotBuiltShowsItsStandInAndItsPanelReplacesIt() throws {
        let panels = Panels()
        let turns = Turns()
        turns.quiet = false
        let feed = feed([media("a"), text("b"), media("c")], panels: panels, turns: turns)

        feed.debugWillDisplayCell(at: 1)
        #expect(feed.debugStoodInIDs == [PostID("b")], "the page scrolled in with nothing")
        #expect(feed.debugPostsShowingComments.contains(PostID("b")), "the stand-in is not on screen")
        #expect(panels.count("b") == 0)

        try settle(feed, on: 1)
        #expect(feed.debugPagerIsLocked == false, "a stand-in held the pager: the swipe waits on a build")
        #expect(feed.debugStoodInIDs == [PostID("b")])

        turns.quiet = true
        turns.runAll()

        #expect(feed.debugStoodInIDs.isEmpty, "the stand-in stayed")
        #expect(feed.debugRestingCommentsID == PostID("b"), "the panel did not replace its stand-in")
        #expect(feed.debugPagerIsLocked, "the settled text page's panel did not take the pager")
        #expect(panels.count("b") == 1)
    }

    /// ⚠️ BONES NEVER REPLACE BONES (#2855, the owner's device check): a
    /// panel mounted before its comments land keeps the stand-in over it, and
    /// the stand-in goes once the panel's rows are in.
    @Test func aStandInStaysOverAPanelOnItsBonesUntilItsRowsLand() async throws {
        let panels = Panels(makesDetail: true)
        let turns = Turns()
        turns.quiet = false
        let feed = feed([media("a"), text("b"), media("c")], panels: panels, turns: turns)
        feed.debugWillDisplayCell(at: 1)
        try settle(feed, on: 1)
        turns.quiet = true
        turns.runAll()

        let detail = try #require(panels.last("b") as? PostDetailViewController)
        try #require(!detail.stream.commentsLoaded, "the premise: the panel is on its bones")
        #expect(feed.debugStoodInIDs.isEmpty, "the staging still counts the stand-in")
        #expect(Self.standIns(in: feed.view) == 1, "the stand-in left a panel on its bones")

        detail.stream.renderCommentsNow(.loaded([]))
        #expect(await TestSupport.settle { Self.standIns(in: feed.view) == 0 }, "the stand-in outlived the panel's rows")
    }

    private static func standIns(in view: UIView) -> Int {
        (view is RestingCommentsPlaceholderView ? 1 : 0) + view.subviews.reduce(0) { $0 + standIns(in: $1) }
    }

    /// ⚠️ THE ARRIVING PAGE TAKES THE NEXT SWIPE AT ONCE (#2855, the owner's
    /// device check: one swipe in three did not count). A text page's drive
    /// committing to a media page frees the pager there and then — not at
    /// its spring's end — so the swipe that follows is the pager's.
    @Test func aDriveOntoAMediaPageFreesThePagerAtItsCommit() throws {
        let turns = Turns()
        let feed = feed([text("a"), media("b"), media("c")], panels: Panels(), turns: turns)
        feed.debugWillDisplayCell(at: 0)
        try settle(feed, on: 0)
        turns.runAll()
        try #require(feed.debugPagerIsLocked, "the premise: the text page holds the pager")

        feed.pagerDrive.drivePageSwipe(.began, translation: 0, velocity: 0)
        feed.pagerDrive.drivePageSwipe(.changed, translation: -500, velocity: -3000)
        feed.pagerDrive.drivePageSwipe(.ended, translation: -500, velocity: -3000)
        #expect(!feed.debugPagerIsLocked, "the media page arriving keeps the pager locked through the spring")
    }

    /// ⚠️ A PAGE SHOWING ITS STAND-IN IS THE PAGER'S (#2855, the owner's
    /// device check: 12 swipes over 4 s on such a page, none taken). Settled,
    /// unbuilt — the staging never quiet while the reader swipes — a touch on
    /// it is not claimed by its comments container, and the pager is free.
    @Test func aSwipeOnAPageShowingItsStandInIsThePagers() throws {
        let turns = Turns()
        turns.quiet = false
        let feed = feed([media("a"), text("b"), media("c")], panels: Panels(), turns: turns)
        feed.debugWillDisplayCell(at: 1)
        try settle(feed, on: 1)
        try #require(feed.debugStoodInIDs == [PostID("b")], "the premise: b stands in")

        let pager = try pager(of: feed)
        let point = CGPoint(x: pager.bounds.midX, y: pager.bounds.height * 1.5)
        let hit = try #require(pager.hitTest(point, with: nil))
        #expect(!SnapFeedCollectionView.claimsTouches(hit), "\(type(of: hit)) took the swipe from the pager")
        #expect(!feed.debugPagerIsLocked, "a stand-in held the pager")
    }

    /// A text page's drive from page `from`, released a page `step` away
    /// (1 forward, -1 back), its settle stepped by the test
    /// (`SnapPagerSettle`).
    private func drive(
        _ shape: [FeedItemDisplayModel], from: Int = 0, step: Int = 1, turns: Turns = Turns()
    ) throws -> (SnapFeedViewController, UICollectionView, SnapPagerSettle) {
        let feed = feed(shape, panels: Panels(), turns: turns)
        feed.debugWillDisplayCell(at: from)
        try settle(feed, on: from)
        turns.runAll()
        let pager = try pager(of: feed)
        try #require(feed.commentsEngagedID == shape[from].id, "the premise: the text page is engaged")
        let motion = feed.pagerDrive.settleMotion
        motion.stepsItself = false
        let travel = CGFloat(-300 * step)
        feed.pagerDrive.drivePageSwipe(.began, translation: 0, velocity: 0)
        feed.pagerDrive.drivePageSwipe(.changed, translation: travel, velocity: travel * 10)
        feed.pagerDrive.drivePageSwipe(.ended, translation: travel, velocity: travel * 10)
        return (feed, pager, motion)
    }

    /// ⚠️ A TEXT PAGE'S ROWS DO NOT MOVE ONCE ITS PAGE LANDS (#2855, the
    /// owner's device check: "the comments shift slightly at the end of the
    /// swipe"). The drive's settle never carries the page past its target —
    /// a spring cut while overshooting jumped back when it was removed — and
    /// its last frame is exactly on the page.
    @Test func aDriveLandsOnItsPageWithoutOvershoot() throws {
        let (feed, pager, motion) = try drive([text("a"), text("b"), media("c")])
        let start = try #require(motion.startTime, "nothing settles the page")
        let duration = try #require(motion.timing).duration
        let page = pager.bounds.height
        var shown: [CGFloat] = [pager.contentOffset.y]
        for frame in 1...24 {
            motion.step(at: start + duration * Double(frame) / 20)
            shown.append(pager.contentOffset.y)
        }
        #expect(zip(shown, shown.dropFirst()).allSatisfy { $0 <= $1 }, "the settle went back: \(shown)")
        #expect(shown.allSatisfy { $0 <= page }, "the settle passed the page: \(shown)")
        #expect(pager.contentOffset.y == page, "the drive did not land on the page")
        #expect(!motion.isRunning)
        withExtendedLifetime(feed) {}
    }

    /// ⚠️ THE PAGE BEING LEFT SLIDES AWAY WITH THE DRIVE (#2864): the settle
    /// set the target offset inside an animation, and the collection view
    /// recycled the leaving page on the first frame — black under pixels
    /// still sliding. Half-way through the settle, both pages are cells on
    /// the pager, the offset between them: text to text, to a media page and
    /// back to one, forward and back.
    @Test(arguments: [
        ("text → text", 0, 1), ("text → media", 1, 1), ("text ← text", 2, -1), ("media ← text", 3, -1),
    ])
    func thePageLeftSlidesAwayWithTheDrive(_ name: String, shapeIndex: Int, step: Int) throws {
        let shapes = [
            [text("a"), text("b"), media("c")],
            [text("a"), media("b"), media("c")],
            [text("a"), text("b"), media("c")],
            [media("a"), text("b"), media("c")],
        ]
        let from = step > 0 ? 0 : 1
        let (feed, pager, motion) = try drive(shapes[shapeIndex], from: from, step: step)
        let start = try #require(motion.startTime, "nothing settles the page")
        let duration = try #require(motion.timing).duration
        let page = pager.bounds.height
        let leaving = CGFloat(from) * page
        let arriving = CGFloat(from + step) * page

        motion.step(at: start + duration / 2)
        pager.layoutIfNeeded()

        let offset = pager.contentOffset.y
        #expect(offset > min(leaving, arriving) && offset < max(leaving, arriving),
                "\(name): the offset is not between the two pages: \(offset)")
        let shown = Set(pager.indexPathsForVisibleItems.map(\.item))
        #expect(shown.isSuperset(of: [from, from + step]), "\(name): a page is gone mid-settle: \(shown.sorted())")
        let left = pager.cellForItem(at: IndexPath(item: from, section: 0))
        #expect(left?.isHidden == false, "\(name): the page left is not drawn")
        motion.step(at: start + duration)
        #expect(pager.contentOffset.y == arriving, "\(name): the drive did not land on its page")
        withExtendedLifetime(feed) {}
    }

    /// A stand-in whose page leaves before its panel comes goes with it: the
    /// cell is bare for the next post it shows.
    @Test func aStandInLeavesWithItsCell() throws {
        let panels = Panels()
        let turns = Turns()
        turns.quiet = false
        let feed = feed([media("a"), text("b"), media("c")], panels: panels, turns: turns)
        feed.debugWillDisplayCell(at: 1)
        #expect(feed.debugStoodInIDs == [PostID("b")])

        feed.debugLeaveCell(at: 1)

        #expect(feed.debugStoodInIDs.isEmpty, "the stand-in outlived its cell")
        #expect(!feed.debugPostsShowingComments.contains(PostID("b")))
    }

    /// The stand-in is the text page's layout (#2704, #2844): the post as
    /// its card, capped at half the page's room.
    @Test func theStandInDrawsThePostAsItsCard() throws {
        let long = FeedItemDisplayModel(
            id: PostID("b"), authorID: ProfileID("a"), authorName: "A", metaText: "", avatarURL: nil,
            caption: String(repeating: "A long post that runs on and on. ", count: 80), mediaURL: nil,
            mediaKind: .image, thumbnailURL: nil, audioText: nil, likeCount: 0
        )
        let card = RestingCommentsPlaceholderView.TextCard(voice: nil, embed: nil, bind: nil, streamBottom: 100)
        let standIn = RestingCommentsPlaceholderView(
            model: long, imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()), safeAreaTop: 59,
            textCard: card
        )
        standIn.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        standIn.layoutIfNeeded()

        let height = try #require(standIn.debugCardHeight)
        #expect(height > 0, "no card stands in for the post")
        let room = CGFloat(844) - SnapCommentsLayout.commentsTopInset(topInset: 59) - 100
        #expect(height < room / 2 + 120, "the card was not capped at half the page: \(height)")
    }

    // MARK: - The swap is invisible (the owner's device, 2026-12-12)

    private func counted(_ id: String, comments: Int64) -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID(id), authorID: ProfileID("p"), authorName: "Ava", metaText: "", avatarURL: nil,
            caption: "words", mediaURL: nil, mediaKind: .image, thumbnailURL: nil, audioText: nil, likeCount: 3,
            timestampText: "28 weeks", cardMetrics: PostCardMetrics(reactions: 3, comments: comments)
        )
    }

    /// ⚠️ THE STAND-IN'S CARD IS THE PANEL'S: drawn from the post the source
    /// holds, as the panel's card projects it — its handle, its date (never
    /// the feed's "28 weeks") — with the count the feed knows.
    @Test func theStandInsCardIsThePanelsDateAndCount() throws {
        let turns = Turns()
        turns.quiet = false
        let feed = feed([media("a"), counted("b", comments: 2)], panels: Panels(), turns: turns)
        feed.viewModel.entities.mergeCounts([PostID("b"): PostCounts(shares: 164)], tier: .recent, freshness: .fresh)
        feed.debugWillDisplayCell(at: 1)

        let standIn = try #require(feed.debugPanelStaging.standIns[PostID("b")]?.placeholder)
        let drawn = try #require(standIn.debugCardPost)
        let held = try #require(MuteProvider().peekPost(PostID("b")))
        let panels = GalleryPost(entry: held)
        #expect(drawn.publishedAtMS == panels.publishedAtMS, "the stand-in dates its card otherwise")
        #expect(drawn.authorHandle == panels.authorHandle)
        #expect(drawn.commentCount == 2, "the stand-in's card has no count")
        #expect(drawn.shareCount == 164, "↗ opened on a stand-in's number, then jumped (#3253)")
    }

    /// Its toolbar's read item is the panel's: the rule the stream follows, on
    /// the comments the stand-in shows — here two bones for a post of two.
    @Test func theStandInsToolbarSaysWhatThePanelsWill() throws {
        let turns = Turns()
        turns.quiet = false
        let feed = feed([media("a"), counted("b", comments: 2)], panels: Panels(), turns: turns)
        feed.debugWillDisplayCell(at: 1)
        try settle(feed, on: 1)

        let state = try #require(feed.standInToolbarState(for: PostID("b")))
        #expect(state.moreCount == 0, "the stand-in's toolbar counts \(String(describing: state.moreCount))")
        #expect(!state.showsMore)
    }

    /// The rows a stand-in drew are its held comments, as they show.
    @Test func theStandInNamesTheRowsItDrew() {
        let held = (0..<3).map { index in
            CommentEntry(
                id: "c\(index)", authorID: ProfileID("o"), authorName: "Olu", authorHandle: "olu",
                body: "Comment \(index)", createdAt: Date(timeIntervalSince1970: 1_780_000_000)
            )
        }
        let standIn = RestingCommentsPlaceholderView(
            model: counted("b", comments: 3), imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            safeAreaTop: 59, heldComments: held
        )
        standIn.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        standIn.layoutIfNeeded()
        #expect(standIn.drawnCommentIDs == ["c0", "c1", "c2"])
    }

    private func standIn(holding count: Int) -> RestingCommentsPlaceholderView {
        let held = (0..<count).map { heldComment("c\($0)") }
        return standIn(holding: held)
    }

    private func heldComment(_ id: String, replyTo parent: String? = nil) -> CommentEntry {
        CommentEntry(
            id: id, authorID: ProfileID("o"), authorName: "Olu", authorHandle: "olu", body: "Comment \(id)",
            createdAt: Date(timeIntervalSince1970: 1_780_000_000), parentID: parent
        )
    }

    private func standIn(holding held: [CommentEntry]) -> RestingCommentsPlaceholderView {
        let view = RestingCommentsPlaceholderView(
            model: counted("b", comments: Int64(held.count)),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()), safeAreaTop: 59, heldComments: held,
            textCard: .init(streamBottom: 86, edgeZone: 94)
        )
        view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        return view
    }

    /// ⚠️ THE FOOT'S BLUR COMES WITH THE PAGE (the owner's iPhone,
    /// 2026-12-26): it is a scroll view's edge, and the stand-in had none, so
    /// a pushed text page got its blur in one frame, once its panel was in.
    /// The same soft edge, on a pocket over the toolbar's zone, from the
    /// moment it is on a window, over comments that run on past the foot.
    @Test func theStandInWearsThePagesSoftEdge() throws {
        let standIn = standIn(holding: 20)
        #expect(!standIn.debugEdge.isWorn, "an edge touched before a window")
        let window = UIWindow(frame: standIn.frame)
        defer { window.isHidden = true }
        window.addSubview(standIn)
        window.isHidden = false
        window.layoutIfNeeded()

        let edge = standIn.debugEdge
        #expect(edge.isWorn && edge.isShown, "the stand-in wears no soft edge")
        let pocket = try #require(edge.pocket), scroll = try #require(edge.scrollView)
        #expect(scroll.topEdgeEffect.isHidden, "the system's edge under the page's header")
        #expect(pocket.frame == CGRect(x: 0, y: 844 - 94, width: 390, height: 94))
        #expect(scroll.bottomEdgeEffect.style == .soft && !scroll.bottomEdgeEffect.isHidden)
        #expect(scroll.frame == standIn.bounds && scroll.contentOffset == .zero)
        #expect(scroll.contentSize.height > scroll.bounds.height, "nothing runs under the foot")
        #expect(!scroll.scrollsToTop, "it would take the status bar's tap from the list")
    }

    /// The count left to read is the panel's: the rows drawn past the page's
    /// end are not counted, the replies under a fold are.
    @Test func theStandInCountsItsCommentsAsThePanel() {
        let many = standIn(holding: 40)
        many.layoutIfNeeded()
        #expect(many.shownCommentCount > 1)
        #expect(many.shownCommentCount < many.drawnCommentIDs.count, "rows past the end are counted")

        let folded = standIn(holding: [heldComment("a")] + (0..<6).map { heldComment("r\($0)", replyTo: "a") })
        folded.layoutIfNeeded()
        #expect(folded.drawnCommentIDs.count < 7, "the premise: replies are under a fold")
        #expect(folded.shownCommentCount == 7, "the folded replies are not counted")
    }

    /// ⚠️ THE BAR IS THE PAGE'S FROM ITS SETTLE: a settled page standing in
    /// wears the sort and the bell its panel will, so the panel's lock
    /// hands the bar the very same items — nothing fades in at the swap.
    @Test func theBarIsThePagesFromItsSettleSoTheSwapChangesNothing() throws {
        let panels = Panels(makesDetail: true)
        let turns = Turns()
        turns.quiet = false
        let feed = feed([media("a"), counted("b", comments: 30)], panels: panels, turns: turns)
        feed.debugWillDisplayCell(at: 1)
        try settle(feed, on: 1)
        feed.debugLeaveCell(at: 0)
        #expect(feed.debugStoodInIDs == [PostID("b")], "the premise: b stands in")
        #expect(feed.isCommentSortAvailable, "a page standing in offered no sort")
        let leading = feed.navigationItem.leftBarButtonItems ?? []
        let trailing = feed.navigationItem.rightBarButtonItems ?? []
        #expect(!leading.isEmpty)

        turns.quiet = true
        turns.runAll()

        #expect(feed.debugRestingCommentsID == PostID("b"), "the panel never replaced its stand-in")
        #expect((feed.navigationItem.leftBarButtonItems ?? []).elementsEqual(leading, by: ===), "the sort changed at the swap")
        #expect((feed.navigationItem.rightBarButtonItems ?? []).elementsEqual(trailing, by: ===), "the bell changed at the swap")
    }

    // MARK: - The opening (#2855, part 6)

    /// ⚠️ NOTHING IS BUILT IN THE TURN THAT OPENS THE FEED: its first layout
    /// — inside the map's tap, the push, the flight — stands the first text
    /// page in, and its panel is built on the quiet turns after.
    @Test func theOpeningPageStandsInAndIsBuiltOnceQuiet() {
        let panels = Panels()
        let turns = Turns()
        turns.quiet = false
        let feed = feed([text("a"), text("b")], panels: panels, turns: turns)

        #expect(panels.count("a") == 0, "the opening built its first panel in its own turn")
        #expect(feed.debugStoodInIDs.contains(PostID("a")), "the opening page showed nothing")
        #expect(feed.debugPagerIsLocked == false, "a stand-in held the pager")

        turns.quiet = true
        turns.runAll()
        #expect(panels.count("a") == 1)
        #expect(feed.debugRestingCommentsID == PostID("a"), "the opening page never got its panel")
        #expect(feed.debugPagerIsLocked, "the opening text page's panel did not take the pager")
        #expect(!feed.debugStoodInIDs.contains(PostID("a")))
    }

    /// ⚠️ A COLD TEXT OPENING'S LOADING PAGE IS A WHOLE PANEL: drawn on the
    /// first quiet turn after the push, never in the tap's turn.
    @Test func aColdTextOpeningDrawsItsLoadingPageAfterTheTapsTurn() {
        let turns = Turns()
        let panels = Panels()
        let controller = SnapFeedViewController(
            viewModel: FeedViewModel(repository: MuteProvider(), unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            makeCommentsPanelContent: { id in panels.make(id) },
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewer: { nil }
        )
        controller.debugPanelStaging.schedule = { turns.pending.append($0) }
        controller.debugPanelStaging.isQuiet = { turns.quiet }
        controller.armLoadingPage(for: PostID("a"))
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)

        SnapFeedAssembly.groundColdOpening(controller, opening: .text)

        #expect(!controller.debugShowsLoadingPage, "the loading page was built in the tap's turn")
        #expect(panels.count("a") == 0)
        turns.runAll()
        #expect(controller.debugShowsLoadingPage, "the landing never drew the loading page")
    }

    // MARK: - Every page can be reached

    /// ⚠️ A PAGE WHOSE POST HAS ARRIVED IS REACHABLE, BUILT OR NOT. The gate
    /// that made an unbuilt text page read as the feed's end is gone, and
    /// nothing is ever built here: every shape pages to its end with the
    /// staging held busy throughout.
    @Test(arguments: [
        ["text", "text", "text", "text"],
        ["text", "media", "text", "media"],
        ["media", "text", "text", "media"],
        ["media", "media", "text", "text"],
    ])
    func everyPageIsReachableWithNothingBuilt(shape: [String]) throws {
        let panels = Panels()
        let turns = Turns()
        turns.quiet = false
        let models = shape.enumerated().map { index, kind in kind == "text" ? text("p\(index)") : media("p\(index)") }
        let feed = feed(models, panels: panels, turns: turns)

        for index in 0..<(shape.count - 1) {
            #expect(feed.debugReachableCeiling() == shape.count - 1,
                    Comment(rawValue: "page \(index) of \(shape) could not reach the end"))
            if shape[index + 1] == "text" { feed.debugWillDisplayCell(at: index + 1) }
            try settle(feed, on: index + 1)
            feed.debugLeaveCell(at: index)
        }
        #expect(feed.activePostID == PostID("p\(shape.count - 1)"))
    }

    /// ⚠️ THE FIRST STRANDING: a page mounted as a PREVIEW (its warm spent)
    /// read as not ready, and two text posts in a row could not be paged
    /// through.
    @Test func aPageShownAsAPreviewIsReachable() throws {
        let panels = Panels()
        let turns = Turns()
        let feed = feed([text("a"), text("b"), text("c")], panels: panels, turns: turns)
        turns.runAll()
        feed.debugWillDisplayCell(at: 1)
        #expect(feed.debugPreviewRestingID == PostID("b"), "the premise: b is a preview")

        #expect(feed.debugReachableCeiling() == 2, "the preview's page stopped the pager")
    }

    /// ⚠️ THE SECOND: a surface with no panel factory had every text post
    /// unreachable.
    @Test func textPagesAreReachableWhereNoPanelCanBeBuilt() throws {
        let turns = Turns()
        let feed = feed([media("a"), text("b"), text("c")], panels: nil, turns: turns)
        turns.runAll()

        #expect(feed.debugReachableCeiling() == 2)
        #expect(feed.debugStoodInIDs.isEmpty, "a stand-in for a panel that can never come")
    }

    /// A release toward a page not built is not clamped short of it.
    @Test func aReleaseTowardAnUnbuiltPageIsNotClamped() throws {
        let turns = Turns()
        turns.quiet = false
        let feed = feed([media("a"), text("b"), text("c")], panels: Panels(), turns: turns)
        let collection = try #require(try pager(of: feed) as? SnapFeedCollectionView)

        // The pager's own settle (#3052): it goes to the page ahead, one per swipe.
        feed.scrollViewWillBeginDragging(collection)
        var held = CGPoint(x: 0, y: collection.bounds.height)
        feed.scrollViewWillEndDragging(collection, withVelocity: CGPoint(x: 0, y: 4), targetContentOffset: &held)
        feed.scrollViewDidEndDragging(collection, willDecelerate: false)
        #expect(feed.sharpSettle?.target == 1, "the settle stopped short of a page whose panel was not built")

        // UIKit's paging (`-snap-sharp-settle-off`).
        collection.settleSharply(false)
        var target = CGPoint(x: 0, y: collection.bounds.height * 2)
        feed.scrollViewWillEndDragging(collection, withVelocity: CGPoint(x: 0, y: 4), targetContentOffset: &target)

        #expect(target.y == collection.bounds.height * 2, "the release stopped at a page whose panel was not built")
    }

    // MARK: - ±1, at most three

    /// The panels kept are the settled page's ±1 — three at most — and a
    /// panel half built for a page that left the window is let go.
    @Test func thePanelsKeptAreTheWindowAndAHalfBuiltOneLeavesWithIt() throws {
        let panels = Panels()
        let turns = Turns()
        let models = (0..<6).map { text("p\($0)") }
        let feed = feed(models, panels: panels, turns: turns)
        for index in 1...3 {
            turns.runAll()
            try settle(feed, on: index)
            feed.debugLeaveCell(at: index - 1)
        }
        turns.runAll()
        let kept = Set(feed.restingWarm.keys)
        #expect(kept.isSubset(of: [PostID("p2"), PostID("p3"), PostID("p4")]), "kept outside ±1: \(kept)")
        #expect(feed.restingWarm.keys.count <= 3)

        // p5 half built, then the viewer jumps back to p0.
        try settle(feed, on: 4)
        turns.runOne()
        #expect(feed.debugPanelStaging.debugBuilding?.id == PostID("p5"), "the premise: p5 is being built")
        try settle(feed, on: 0)
        #expect(feed.debugPanelStaging.debugBuilding == nil, "a panel half built outside the window was kept")
    }

    // MARK: - #2844's arrival

    /// ⚠️ EVERY ARRIVAL LOCKS THE PAGE AGAIN AT ITS TOP (#2844): a page the
    /// reader unlocked and left is locked again before it is shown — on a
    /// quiet turn, or at its mount when none came between.
    @Test(arguments: [true, false])
    func aPageLeftUnlockedIsLockedAgainOnItsArrival(quietTurnBetween: Bool) throws {
        let panels = Panels(makesDetail: true)
        let turns = Turns()
        let feed = feed([text("a"), text("b")], panels: panels, turns: turns)
        turns.runAll()
        let detail = try #require(panels.last("a") as? PostDetailViewController)
        #expect(detail.textPage.holdsList, "the premise: a opened locked")
        detail.textPage.unlock(.moreComments)
        #expect(!detail.textPage.holdsList)

        try settle(feed, on: 1)
        feed.debugLeaveCell(at: 0)
        if quietTurnBetween { turns.runAll() }
        try settle(feed, on: 0)
        feed.debugLeaveCell(at: 1)
        feed.debugWillDisplayCell(at: 0)

        #expect(feed.debugRestingCommentsID == PostID("a") || feed.debugPreviewRestingID == PostID("a"))
        #expect(detail.textPage.holdsList, "the page came back unlocked")
        #expect(panels.count("a") == 1, "the page was built again")
    }
}

/// Vends nothing: these are about what the screen builds, and when.
private final class MuteProvider: FeedProviding, @unchecked Sendable {
    func cachedFirstPage() async -> [FeedEntry]? { nil }
    func loadFirstPage() async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPage(afterToken token: String) async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPost(_ id: PostID) async throws -> FeedEntry {
        FeedEntry(
            post: Post(id: id, authorID: ProfileID("p"), caption: "", attachments: [], publishedAt: Date(timeIntervalSince1970: 0)),
            author: AuthorSummary(id: ProfileID("p"), handle: "ava", displayName: "Ava", avatarURL: nil),
            likeCount: 0
        )
    }
    /// "b" is held, as a source that read it ahead holds it.
    func peekPost(_ id: PostID) -> FeedEntry? {
        guard id == PostID("b") else { return nil }
        return FeedEntry(
            post: Post(id: id, authorID: ProfileID("p"), caption: "words", attachments: [], publishedAt: Date(timeIntervalSince1970: 1_780_000_000)),
            author: AuthorSummary(id: ProfileID("p"), handle: "ava", displayName: "Ava", avatarURL: nil),
            likeCount: 3
        )
    }
}
