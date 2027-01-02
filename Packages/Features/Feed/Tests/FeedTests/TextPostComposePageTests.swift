import CoreModels
import CoreNavigation
import CoreStorage
import DesignSystem
import EntityStore
import FeedInterface
import MediaCore
import MediaCoreFixtures
import PostGrid
import Testing
import UIKit
@testable import Feed
@testable import ThreadKit
@testable import PostSurfaces

/// **THE "+" MENU'S TEXT POST IS A TEXT POST'S OWN PAGE, BORN EMPTY — IN A SHEET.**
///
/// The text page's real panel over a DRAFT: nothing fetched, an invitation
/// where the comments would be, writing bars ([Cancel] … [Drafts]) and a footer
/// that offers a sound. The first send publishes the post, and the same panel
/// becomes it — caption row, a composer that comments, the post's own bars.
@MainActor
struct TextPostComposePageTests {
    /// Answers only what it has been told to remember — which is exactly the
    /// just-published post — and counts the reads a draft must never make.
    private final class RememberingFeed: FeedProviding, @unchecked Sendable {
        private let lock = NSLock()
        private var held: [PostID: FeedEntry] = [:]
        private var reads = 0
        var postReads: Int { lock.withLock { reads } }

        func cachedFirstPage() async -> [FeedEntry]? { nil }
        func loadFirstPage() async throws -> FeedPage { FeedPage(entries: [], nextPageToken: nil, isCold: false) }
        func loadPage(afterToken token: String) async throws -> FeedPage {
            FeedPage(entries: [], nextPageToken: nil, isCold: false)
        }
        func loadPost(_ id: PostID) async throws -> FeedEntry {
            try lock.withLock {
                reads += 1
                guard let entry = held[id] else { throw FeedError.transport(message: "unknown \(id)") }
                return entry
            }
        }
        nonisolated func peekPost(_ id: PostID) -> FeedEntry? { lock.withLock { held[id] } }
        func remember(_ entry: FeedEntry) async { lock.withLock { held[entry.post.id] = entry } }
    }

    private final class ViewerComments: CommentsProviding, @unchecked Sendable {
        private let lock = NSLock()
        private var pages: [PostID: [CommentEntry]] = [:]
        private var loaded: [PostID] = []
        private var addedTo: [PostID] = []
        var loads: [PostID] { lock.withLock { loaded } }
        var added: [PostID] { lock.withLock { addedTo } }
        let viewer = ViewerIdentity(
            name: "Demo Viewer", avatarURL: nil, profileID: ProfileID("prof-me"), handle: "you"
        )

        nonisolated func cachedTopComments(for postID: PostID) -> [CommentEntry]? { lock.withLock { pages[postID] } }
        nonisolated func seedTopComments(_ entries: [CommentEntry], for postID: PostID) {
            lock.withLock { pages[postID] = entries }
        }
        nonisolated func cachedViewerIdentity() -> ViewerIdentity? { viewer }
        func viewerIdentity() async -> ViewerIdentity? { viewer }
        func loadComments(for postID: PostID) async throws -> [CommentEntry] {
            lock.withLock {
                loaded.append(postID)
                return pages[postID] ?? []
            }
        }
        func addComment(
            _ body: String, to postID: PostID, parentID: String?, commentID: String
        ) async throws -> CommentEntry {
            lock.withLock { addedTo.append(postID) }
            return CommentEntry(
                id: "comment-1", authorID: ProfileID("prof-me"), authorName: "Demo Viewer",
                authorHandle: "you", body: body, createdAt: Date()
            )
        }
    }

    private final class RecordingPublisher: TextPostPublishing, @unchecked Sendable {
        struct Call {
            let text: String
            let author: AuthorSummary?
        }
        private let lock = NSLock()
        private var recorded: [Call] = []
        var calls: [Call] { lock.withLock { recorded } }
        /// How long the round trip takes — a post "on its way".
        var delay: Duration = .zero
        /// Whether the publish fails, as one whose answer never came.
        var fails = false

        struct Failed: Error {}

        func publishTextPost(_ text: String, as author: AuthorSummary?) async throws -> FeedEntry {
            lock.withLock { recorded.append(Call(text: text, author: author)) }
            if delay > .zero { try await Task.sleep(for: delay) }
            if fails { throw Failed() }
            let by = author ?? AuthorSummary(id: ProfileID("prof-first"), handle: "first", displayName: "First", avatarURL: nil)
            return FeedEntry(
                post: Post(id: PostID("post-new"), authorID: by.id, caption: text, attachments: [], publishedAt: Date()),
                author: by
            )
        }
    }

    private struct Page {
        let window: UIWindow
        let navigation: UINavigationController
        let composer: TextPostComposerViewController
        let panel: PostDetailViewController
        let posts: RememberingFeed
        let comments: ViewerComments
        let publisher: RecordingPublisher
        let drafts: PostDraftStore
    }

    /// Hosted as the window's root: a unit test's window has no scene to
    /// present a sheet into. The drafts live in a file of the test's own.
    /// `contentSize` is pinned, never inherited: the page's geometry follows
    /// the text size, and a simulator left at an accessibility size would turn
    /// every geometry expectation here red for a reason no test names.
    private func openPage(
        size: CGSize = CGSize(width: 390, height: 844),
        contentSize: UIContentSizeCategory = .large,
        entities: EntityStore? = nil,
        bookmarks: PostBookmarkStore? = nil,
        recordsVoice: Bool = false,
        router: (any Router)? = nil
    ) async throws -> Page {
        let posts = RememberingFeed()
        let comments = ViewerComments()
        let publisher = RecordingPublisher()
        let draftsFile = "post-drafts-test-\(UUID().uuidString)"
        try CodableFileStore<[PostDraft]>(name: draftsFile).clear()
        let drafts = PostDraftStore(name: draftsFile, scope: StorageScope())
        // A pile of the test's own unless one is given: the app's shared one
        // is never touched.
        let pile = bookmarks ?? PostBookmarkStore(
            defaults: UserDefaults(suiteName: "text-post.bookmarks.tests.\(UUID().uuidString)")!,
            scope: StorageScope(owner: .member(account: "acc-1", profile: "prof-1"))
        )
        let screen = FeedFeatureBuilder(dependencies: .testing(
            repository: posts,
            commentsProvider: comments,
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            postDrafts: drafts,
            entities: entities,
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            viewHistory: PostViewHistoryStore(scope: StorageScope()),
            unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents()),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewerProfile: { nil },
            router: router
        )).makeTextPostScreen(publisher: publisher, bookmarks: pile, recordsVoice: recordsVoice)
        let navigation = try #require(screen as? UINavigationController)
        #expect(navigation.modalPresentationStyle == .pageSheet, "a sheet, not a full screen")
        let composer = try #require(navigation.viewControllers.first as? TextPostComposerViewController)

        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.traitOverrides.preferredContentSizeCategory = contentSize
        window.rootViewController = navigation
        window.isHidden = false
        window.layoutIfNeeded()
        let panel = try #require(composer.children.first as? PostDetailViewController)
        try await settle { !Self.all(CommentsEmptyPageCell.self, in: panel.view).isEmpty }
        panel.view.layoutIfNeeded()
        return Page(
            window: window, navigation: navigation, composer: composer, panel: panel,
            posts: posts, comments: comments, publisher: publisher, drafts: drafts
        )
    }

    private func publish(_ page: Page, _ text: String = "Hello from the page") async throws {
        page.panel.debugSend(text)
        try await settle { page.composer.debugIsPublished }
        page.panel.view.layoutIfNeeded()
    }

    private func settle(until condition: () -> Bool) async throws {
        var attempts = 0
        while !condition(), attempts < 300 {
            attempts += 1
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private static func all<T: UIView>(_ type: T.Type, in view: UIView) -> [T] {
        ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { all(type, in: $0) }
    }

    private static func texts(in view: UIView) -> [String] {
        all(UILabel.self, in: view).compactMap(\.text)
    }

    // MARK: - Writing

    @Test func theDraftIsAnEmptyTextPageThatInvitesThePost() async throws {
        let page = try await openPage()

        let empty = try #require(Self.all(CommentsEmptyPageCell.self, in: page.panel.view).first)
        #expect(Self.texts(in: empty).contains("Start your post"))
        #expect(Self.texts(in: empty).contains("Your first message becomes the post."))
        #expect(Self.all(TextPageCardCell.self, in: page.panel.view).isEmpty, "nothing is written yet")
        #expect(Self.all(CommentSkeletonRowView.self, in: page.panel.view).isEmpty, "empty because new, not loading")
    }

    /// ⚠️ ON AN IPHONE SE, AT THE SHEET'S MEDIUM HEIGHT, THE STREAM HAS LESS
    /// ROOM THAN THE EMPTY PAGE USED TO INSIST ON (a flat 260pt), and "Start
    /// your post" sat behind the composer. The invitation is centred in what
    /// is visible between the header and the composer instead.
    @Test func theInvitationIsCentredInTheVisibleStreamOfAShortSheet() async throws {
        // A short sheet: 60pt more room than the block — enough to centre in,
        // and well under the 260pt the page used to insist on. Sized from the
        // page's own floor (its chrome plus the block), because a scene-less
        // test window's bars are far taller than a sheet's: a fixed 340pt
        // window left the stream less room than the block.
        let probe = try await openPage(size: CGSize(width: 375, height: 340))
        let floor = try #require(probe.composer.debugRestingFloor)
        let page = try await openPage(size: CGSize(width: 375, height: floor + 60))
        let panel = try #require(page.panel.view)
        let stream = try #require(Self.all(UICollectionView.self, in: panel).first)
        let bar = try #require(Self.all(CommentsInputBar.self, in: panel).first)
        let empty = try #require(Self.all(EmptyStateView.self, in: panel).first)
        let stack = try #require(Self.all(UIStackView.self, in: empty).first)
        #expect(Self.texts(in: stack).contains("Start your post"))

        let block = stack.convert(stack.bounds, to: panel)
        // A row with no room to spare leaves nothing to centre: this test would
        // then be measuring the floor, not the centring, and say so here.
        let row = try #require(Self.all(CommentsEmptyPageCell.self, in: panel).first)
        #expect(row.bounds.height > block.height + Spacing.lg, "room to centre in: row \(row.bounds.height), block \(block.height)")
        let visibleTop = stream.convert(stream.bounds, to: panel).minY + stream.contentInset.top
        let composerTop = bar.convert(bar.bounds, to: panel).minY
        #expect(block.minY >= visibleTop, "the invitation starts below the header: \(block) vs \(visibleTop)")
        #expect(block.maxY <= composerTop, "the invitation clears the composer: \(block) vs \(composerTop)")
        // Centred in the space a reader sees as empty: from the header's foot
        // (the stream starts a breath below it) down to the composer's top.
        let above = block.minY - (visibleTop - SnapCommentsLayout.streamTopBreath)
        let below = composerTop - block.maxY
        #expect(abs(above - below) <= 1, "centred: \(above) above, \(below) below")
    }

    /// The medium height, unless the invitation needs more — and never past
    /// the sheet's largest height.
    @Test func theRestingHeightIsMediumUnlessTheInvitationNeedsMore() {
        typealias Composer = TextPostComposerViewController
        #expect(Composer.restingHeight(medium: 330, maximum: 620, floor: nil) == 330)
        #expect(Composer.restingHeight(medium: 330, maximum: 620, floor: 280) == 330)
        #expect(Composer.restingHeight(medium: 330, maximum: 620, floor: 410) == 410)
        #expect(Composer.restingHeight(medium: 330, maximum: 620, floor: 900) == 620)
    }

    /// Large text on a short sheet: the invitation cannot fit the medium
    /// height, so the sheet rests just tall enough to show it whole.
    ///
    /// Also proves the block is MEASURED at the screen's text size: measured
    /// at the app's instead, both floors would come out the same.
    @Test func theSheetRestsTallerWhenTheInvitationCannotFit() async throws {
        let short = CGSize(width: 375, height: 340)
        let regular = try await openPage(size: short)
        let regularFloor = try #require(regular.composer.debugRestingFloor)
        let large = try await openPage(size: short, contentSize: .accessibilityExtraExtraExtraLarge)
        let largeFloor = try #require(large.composer.debugRestingFloor)

        #expect(largeFloor > regularFloor + 50, "the block grows with the text size: \(regularFloor) → \(largeFloor)")
        #expect(largeFloor > short.height, "more than a short sheet leaves it: \(largeFloor)")
    }

    /// The text size changes while the sheet is open: the least it rests at
    /// follows, without the sheet being reopened.
    @Test func theRestingHeightFollowsALiveTextSizeChange() async throws {
        let page = try await openPage(size: CGSize(width: 375, height: 340))
        let before = try #require(page.composer.debugRestingFloor)

        page.window.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        page.window.layoutIfNeeded()
        try await settle { (page.composer.debugRestingFloor ?? 0) > before + 50 }

        let after = try #require(page.composer.debugRestingFloor)
        #expect(after > before + 50, "the floor follows the text size: \(before) → \(after)")
    }

    /// At the height the sheet rests at, the whole invitation clears the
    /// composer — at the largest text size too, where the composer's empty
    /// field is about twice its usual height.
    @Test func atItsRestingFloorTheInvitationClearsTheComposer() async throws {
        let largest = UIContentSizeCategory.accessibilityExtraExtraExtraLarge
        let probe = try await openPage(size: CGSize(width: 375, height: 340), contentSize: largest)
        let floor = try #require(probe.composer.debugRestingFloor)

        // The sheet at that floor: a test window has no bottom safe area, so
        // the floor is the whole height.
        let page = try await openPage(size: CGSize(width: 375, height: floor), contentSize: largest)
        let panel = try #require(page.panel.view)
        let stream = try #require(Self.all(UICollectionView.self, in: panel).first)
        let bar = try #require(Self.all(CommentsInputBar.self, in: panel).first)
        let empty = try #require(Self.all(EmptyStateView.self, in: panel).first)
        let stack = try #require(Self.all(UIStackView.self, in: empty).first)

        let block = stack.convert(stack.bounds, to: panel)
        let visibleTop = stream.convert(stream.bounds, to: panel).minY + stream.contentInset.top
        let composerTop = bar.convert(bar.bounds, to: panel).minY
        #expect(block.minY >= visibleTop - 0.5, "below the header: \(block) vs \(visibleTop)")
        #expect(block.maxY <= composerTop + 0.5, "clear of a \(bar.bounds.height)pt composer: \(block) vs \(composerTop)")
    }

    /// ⚠️ THE KEYBOARD TAKES THE STREAM'S ROOM WITHOUT TOUCHING ITS INSETS, so
    /// a row fitted to the resting layout keeps a middle that is now behind
    /// the keys: the invitation sat under the composer with the keyboard up,
    /// on an iPhone SE. It re-centres in what is left above the composer.
    @Test func theInvitationRecentresWhenTheKeyboardCoversTheStream() async throws {
        let probe = try await openPage(size: CGSize(width: 375, height: 340))
        let floor = try #require(probe.composer.debugRestingFloor)
        let height = floor + 420
        let page = try await openPage(size: CGSize(width: 375, height: height))
        let panel = try #require(page.panel.view)
        let stream = try #require(Self.all(UICollectionView.self, in: panel).first)
        let resting = try #require(Self.all(CommentsEmptyPageCell.self, in: panel).first).bounds.height

        // A keyboard covering the bottom 220pt of the SCREEN — which is what a
        // keyboard notification carries, and what the page must read it as.
        let covered: CGFloat = 220
        let screen = page.window.screen.bounds
        // Aimed at this test's window (`KeyboardNotificationScope`), and put
        // down again however the test ends.
        defer { NotificationCenter.default.post(name: UIResponder.keyboardWillHideNotification, object: page.window) }
        NotificationCenter.default.post(
            name: UIResponder.keyboardWillShowNotification,
            object: page.window,
            userInfo: [
                UIResponder.keyboardFrameEndUserInfoKey:
                    NSValue(cgRect: CGRect(
                        x: 0, y: screen.maxY - covered, width: screen.width, height: covered
                    )),
            ]
        )
        try await settle { (Self.all(CommentsEmptyPageCell.self, in: panel).first?.bounds.height ?? resting) < resting }
        page.window.layoutIfNeeded()

        let row = try #require(Self.all(CommentsEmptyPageCell.self, in: panel).first)
        #expect(row.bounds.height < resting, "the row gives up what the keyboard took: \(resting) → \(row.bounds.height)")
        let empty = try #require(Self.all(EmptyStateView.self, in: panel).first)
        let stack = try #require(Self.all(UIStackView.self, in: empty).first)
        let block = stack.convert(stack.bounds, to: panel)
        // The composer's input row rides the keyboard: a gap and the row's own
        // height above it (the column stays at rest, under the keys).
        let composerTop = height - covered - Spacing.sm - CommentsInputBar.restingInputRowHeight(for: .large)
        #expect(block.maxY <= composerTop + 0.5, "the invitation clears the lifted composer: \(block) vs \(composerTop)")
        // …and is centred in what is left, not merely above it.
        let visibleTop = stream.convert(stream.bounds, to: panel).minY + stream.contentInset.top
        let above = block.minY - (visibleTop - SnapCommentsLayout.streamTopBreath)
        let below = composerTop - block.maxY
        #expect(abs(above - below) <= 1, "centred over the keyboard: \(above) above, \(below) below")
    }

    @Test func theDraftNeverFetches() async throws {
        let page = try await openPage()
        try await Task.sleep(for: .milliseconds(100))

        #expect(page.posts.postReads == 0)
        #expect(page.comments.loads.isEmpty)
    }

    /// [✕] … [Drafts] — and neither the author nor the balance, which
    /// belong to a post that exists.
    @Test func theWritingBarsAreCancelAndDrafts() async throws {
        let page = try await openPage()

        let leading = page.composer.navigationItem.leftBarButtonItems ?? []
        let trailing = page.composer.navigationItem.rightBarButtonItems ?? []
        #expect(leading.map(\.accessibilityLabel) == ["Cancel"])
        #expect(leading.first?.image != nil && leading.first?.title == nil, "a ✕, not the word (#3271)")
        #expect(trailing.map(\.title) == ["Drafts"])
        #expect(!(leading + trailing).contains { $0.customView is SnapAuthorIdentityView })
        #expect(!(leading + trailing).contains { $0.customView is WalletBadgeButton })
    }

    /// ⚠️ NO SOUND PILL (#1999, rewritten from #1790's footer tests): a text
    /// post has no sound, so the writing footer is its trailing run alone,
    /// right-aligned, and nothing rides into the top bar with the keyboard.
    @Test func theFooterHasNoSoundToAdd() async throws {
        let page = try await openPage()
        let label = "Add a sound"
        func anywhere() -> Bool {
            let items = (page.composer.toolbarItems ?? []) + (page.composer.navigationItem.rightBarButtonItems ?? [])
            return items.contains { $0.customView?.accessibilityLabel == label }
        }
        #expect(!anywhere())
        #expect(page.composer.toolbarItems?.first?.customView == nil, "the footer still leads with a view")

        defer { NotificationCenter.default.post(name: UIResponder.keyboardWillHideNotification, object: page.window) }
        NotificationCenter.default.post(name: UIResponder.keyboardWillShowNotification, object: page.window)
        try await Task.sleep(for: .milliseconds(50))
        #expect(!anywhere(), "a pill rode up with the keyboard")
        #expect((page.composer.navigationItem.rightBarButtonItems ?? []).map(\.title) == ["Drafts"])
    }

    /// The boost's slot asks who will see the post; the star waits for a post.
    @Test func theComposerOffersVisibilityInsteadOfBoost() async throws {
        let page = try await openPage()

        let bar = try #require(Self.all(CommentsInputBar.self, in: page.panel.view).first)
        let buttons = Self.all(UIButton.self, in: bar)
        #expect(buttons.contains { $0.accessibilityLabel == "Post visibility" && !$0.isHidden })
        #expect(buttons.contains { $0.accessibilityLabel == "Like" && $0.isHidden })
        #expect(Self.texts(in: bar).contains("Post as Demo Viewer"))
    }

    // MARK: - Publishing

    @Test func theFirstSendPublishesOnceAsTheComposersFace() async throws {
        let page = try await openPage()

        try await publish(page, "  Hello from the page  ")

        #expect(page.publisher.calls.map(\.text) == ["Hello from the page"])
        #expect(page.publisher.calls.first?.author?.id == ProfileID("prof-me"))
    }

    /// The SAME panel becomes the post, and the bars become the post's.
    @Test func publishingTurnsThePageIntoThePost() async throws {
        let page = try await openPage()

        try await publish(page)
        try await settle { !Self.all(TextPageCardCell.self, in: page.panel.view).isEmpty }

        #expect(page.composer.children.first === page.panel, "never rebuilt, never re-parented")
        let caption = try #require(Self.all(TextPageCardCell.self, in: page.panel.view).first)
        #expect(Self.texts(in: caption).contains("Hello from the page"))
        // Published, it is a post: its panel follows the rule (#2287) and
        // opens Popular — the caption first, no comments yet.
        #expect(page.panel.showsPopular, "the published post has no tabs")
        #expect(page.panel.visibleStreamKind == .popular)

        let leading = page.composer.navigationItem.leftBarButtonItems ?? []
        #expect(leading.first?.accessibilityLabel == "Close")
        #expect(leading.first?.customView == nil, "the ✕ is a button in a custom view (#1679)")
        #expect(!leading.contains { $0.customView is PagedTabBar }, "no sort for a thread of none")
        #expect((page.composer.navigationItem.rightBarButtonItems ?? []).contains { $0.customView is SnapAuthorIdentityView })
        #expect(page.composer.toolbarItems?.first?.customView is SnapMediaAttributionView)
        let bar = try #require(Self.all(CommentsInputBar.self, in: page.panel.view).first)
        #expect(Self.all(UIButton.self, in: bar).contains { $0.accessibilityLabel == "Like" && !$0.isHidden })
    }

    @Test func commentsAfterPublishTargetTheNewPost() async throws {
        let page = try await openPage()
        try await publish(page)
        try await Task.sleep(for: .milliseconds(50))

        page.panel.debugSend("First comment")
        try await settle { !page.comments.added.isEmpty }

        #expect(page.comments.added == [PostID("post-new")])
    }

    // MARK: - Its menu (#3108)

    private final class Routes: Router {
        private(set) var asked: [AppRoute] = []
        func route(to route: AppRoute) { asked.append(route) }
    }

    /// The new post's page offers its author the menu of any other text post of
    /// theirs, *Edit post* with it. It offered Share alone.
    @Test func thePublishedPageOffersTheMenuOfAnyOtherTextPost() async throws {
        let routes = Routes()
        let page = try await openPage(router: routes)
        #expect(page.composer.publishedMenuRows().isEmpty, "a draft has nothing to act on")

        try await publish(page)

        let rows = page.composer.publishedMenuRows()
        #expect(rows.map(\.title) == ["Share", "Copy Text", "Edit post", "View Profile"])
        #expect(page.composer.toolbarItems?.contains { $0.menu != nil } == true)
        for case .edit(let perform) in rows { perform() }
        #expect(routes.asked == [.editPost(PostID("post-new"))])
    }

    /// The page and the reader read one set of rows, so neither can miss one.
    @Test func thePageAndTheReaderShareOneSetOfRows() {
        func titles(isOwn: Bool, caption: String) -> [String] {
            TextPageMenu(
                postID: PostID("p"), authorID: ProfileID("a"), caption: caption, isOwn: isOwn, commentFollows: nil,
                share: {}, edit: {}, viewProfile: {}
            ).rows(from: UIView()).map(\.title)
        }
        #expect(titles(isOwn: true, caption: "words") == ["Share", "Copy Text", "Edit post", "View Profile"])
        #expect(titles(isOwn: false, caption: "words") == ["Share", "Copy Text", "View Profile"])
        #expect(titles(isOwn: true, caption: "") == ["Share", "Edit post", "View Profile"], "a voice alone has no words")
    }

    /// Edited from its own menu, the page says and shares the new words.
    @Test func anEditMadeFromThePageIsWhatItCopiesAndShares() async throws {
        let entities = EntityStore()
        let page = try await openPage(entities: entities)
        try await publish(page, "Helo")

        entities.editCaption("Hello", of: PostID("post-new"))

        #expect(page.composer.publishedEntry?.post.caption == "Hello")
        // Its own row too: it kept the old words.
        try await settle {
            Self.all(TextPageCardCell.self, in: page.panel.view).contains { Self.texts(in: $0).contains("Hello") }
        }
    }

    /// The page's card says the store's counts (#3253): read after the page
    /// is up (a link's post), or moved from another surface.
    @Test func thePagesCardFollowsTheStoresCounts() async throws {
        let entities = EntityStore()
        let page = try await openPage(entities: entities)
        try await publish(page)
        try await settle { page.panel.streams.contains { $0.captionCardOnScreen != nil } }
        let card = try #require(page.panel.streams.compactMap(\.captionCardOnScreen).first)
        func count(of symbol: String) -> Int? {
            Self.all(AppIconButton.self, in: card).first { $0.content.symbol == symbol }?.content.count
        }
        let id = try #require(page.composer.debugPublishedPostID)

        entities.mergeCounts([id: PostCounts(comments: 31, shares: 164)], tier: .recent, freshness: .fresh)
        #expect(count(of: PostActionSymbol.share) == 164)
        #expect(count(of: PostActionSymbol.comments) == 31)
        entities.addShares(1, to: id)
        #expect(count(of: PostActionSymbol.share) == 165)
    }

    // MARK: - Saved (#1067)

    /// A save or unsave of the published post made on another surface while
    /// the page shows it — through the app's one pile, which writes the
    /// EntityStore's fact — draws on the page's glyph at once.
    @Test func theTextPostPageGlyphFollowsASaveMadeElsewhere() async throws {
        let entities = EntityStore()
        let pile = PostBookmarkStore(
            defaults: UserDefaults(suiteName: "text-post.save-glyph.tests.\(UUID().uuidString)")!,
            scope: StorageScope(owner: .member(account: "acc-1", profile: "prof-1"))
        )
        pile.facts = entities
        let page = try await openPage(entities: entities, bookmarks: pile)
        // Another post's save while still a draft: nothing to draw, nothing drawn.
        pile.toggle("post-other")
        try await publish(page)
        try #require(page.composer.debugIsPublished)
        let id = try #require(page.composer.debugPublishedPostID)
        #expect(page.composer.debugBookmarkGlyph.symbol == AppSymbol.save.rawValue, "precondition: not saved")

        pile.toggle(id.rawValue)
        #expect(page.composer.debugBookmarkGlyph.symbol == AppSymbol.saved.rawValue, "the glyph fills at once")
        #expect(page.composer.debugBookmarkGlyph.label == "Saved")

        pile.toggle("post-other")
        #expect(page.composer.debugBookmarkGlyph.symbol == AppSymbol.saved.rawValue, "another post's unsave is not this glyph")

        entities.setSaved(false, for: id)
        #expect(page.composer.debugBookmarkGlyph.symbol == AppSymbol.save.rawValue, "and empties when the fact does")
        #expect(page.composer.debugBookmarkGlyph.label == "Save")
    }

    /// The card's star and the bar's say one saved fact (#3179): the one
    /// tapped moves, the other changes still.
    @Test func onlyTheStarTappedMoves() async throws {
        let page = try await openPage(bookmarks: PostBookmarkStore(scope: StorageScope()))
        try await publish(page)
        let card = try #require(page.panel.streams.compactMap(\.captionCardOnScreen).first)
        @MainActor func star() throws -> AppIconButton {
            try #require(Self.all(AppIconButton.self, in: card).first {
                [AppSymbol.save.rawValue, AppSymbol.saved.rawValue].contains($0.content.symbol)
            })
        }
        let bar = try #require(page.composer.toolbarItems?.first { $0.identifier == "feed.snap.save" })
        let id = try #require(page.composer.debugPublishedPostID)

        try #require(bar.primaryAction).performWithSender(bar, target: nil)
        #expect(page.composer.debugSaveIconMoves && card.isBookmarked)
        #expect(try !star().debugIconMoves && !star().debugHasIcon, "the card's star moved with the bar's")
        // A finger's next tap comes in a later turn of the run loop.
        for _ in 0 ..< 50 { await Task.yield() }

        try star().sendActions(for: .primaryActionTriggered)
        #expect(try star().debugIconMoves && !card.isBookmarked)
        #expect(!page.composer.debugSaveIconMoves, "the bar's star went on, or moved with the card's")
        #expect(page.composer.bookmarks.isSaved(id.rawValue) == false && bar.accessibilityLabel == "Save")
    }

    /// The observation is the page's own: it does not keep the page alive,
    /// and it goes with it (`EntityObservation` cancels on release).
    @Test func theTextPostPageObservationEndsWithThePage() throws {
        let entities = EntityStore()
        weak var released: TextPostComposerViewController?
        autoreleasepool {
            let navigation = FeedFeatureBuilder(dependencies: .testing(
                repository: RememberingFeed(),
                imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
                postDrafts: PostDraftStore(scope: StorageScope()),
                entities: entities,
                bookmarks: PostBookmarkStore(scope: StorageScope()),
                viewHistory: PostViewHistoryStore(scope: StorageScope()),
                unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents()),
                savedSounds: SavedSoundStore(scope: StorageScope()),
                viewerProfile: { nil }
            )).makeTextPostScreen(publisher: RecordingPublisher()) as? UINavigationController
            released = navigation?.viewControllers.first as? TextPostComposerViewController
            #expect(released != nil)
        }
        #expect(released == nil, "the observation kept the page alive")
    }

    // MARK: - Leaving and drafts

    @Test func cancellingWrittenTextOffersToSaveIt() async throws {
        let page = try await openPage()
        page.panel.composerText = "Half a thought"

        page.composer.navigationItem.leftBarButtonItems?.first?.primaryAction?.performWithSender(nil, target: nil)
        try await settle { page.navigation.presentedViewController != nil }

        let sheet = try #require(page.navigation.presentedViewController as? UIAlertController)
        #expect(sheet.actions.map(\.title) == ["Save Draft", "Delete Draft", "Keep Editing"])
        let cross = page.composer.navigationItem.leftBarButtonItems?.first
        #expect(sheet.popoverPresentationController?.sourceItem as? UIBarButtonItem === cross, "it opens from the ✕")
    }

    @Test func cancellingAnEmptyPageAsksNothing() async throws {
        let page = try await openPage()

        page.composer.navigationItem.leftBarButtonItems?.first?.primaryAction?.performWithSender(nil, target: nil)
        try await Task.sleep(for: .milliseconds(50))

        #expect(page.navigation.presentedViewController == nil)
    }

    /// Writing makes a swipe ask first; an empty page may be swiped away.
    @Test func unsavedWritingGuardsTheSwipe() async throws {
        let page = try await openPage()
        #expect(page.navigation.isModalInPresentation == false)

        page.panel.composerText = "Half a thought"
        #expect(page.navigation.isModalInPresentation)

        page.panel.composerText = ""
        #expect(page.navigation.isModalInPresentation == false)
    }

    @Test func savingADraftKeepsItForLater() async throws {
        let page = try await openPage()
        page.panel.composerText = "For later"

        page.composer.saveDraftAndClose()

        #expect(page.drafts.drafts.map(\.text) == ["For later"])
    }

    // MARK: - A draft's voice (#2209)

    /// A take of the test's own, in the temporary folder, as a recording leaves one.
    private func take(_ seconds: TimeInterval = 4) throws -> PostDraftVoiceTake {
        let url = FileManager.default.temporaryDirectory.appending(path: "draft-take-\(UUID().uuidString).m4a")
        try Data([1, 2, 3]).write(to: url)
        return PostDraftVoiceTake(fileURL: url, duration: seconds, waveform: [1, 5, 9])
    }

    /// A draft saved with a voice reopens on the paused bar, from a copy: the
    /// draft's own file stays the store's.
    @Test func aDraftWithAVoiceReopensOnThePausedBar() async throws {
        let page = try await openPage(recordsVoice: true)
        let voiceComposer = try #require(page.composer.voiceComposer, "-voice-posts on, the composer records")
        let draft = try #require(page.drafts.save("Listen", voice: try take()))

        page.composer.open(draft)

        #expect(page.panel.composerText == "Listen")
        #expect(voiceComposer.phase == .paused(resumable: false), "the voice did not come back")
        let stored = try #require(draft.voice.map(page.drafts.voiceURL))
        #expect(voiceComposer.closedTakeURL != stored, "the bar plays the store's own file")
        #expect(!page.composer.hasUnsavedChanges, "unchanged from its saved draft")
        #expect(page.navigation.isModalInPresentation == false)
        defer { page.drafts.delete(draft.id) }
    }

    /// A take recorded and kept: saving the draft keeps the voice, file and all.
    @Test func savingKeepsTheVoiceAndThrowingItAwayIsAChange() async throws {
        let page = try await openPage(recordsVoice: true)
        let voiceComposer = try #require(page.composer.voiceComposer)
        let draft = try #require(page.drafts.save("", voice: try take(7)))
        page.composer.open(draft)
        #expect(voiceComposer.hasTake)
        #expect(!page.composer.hasUnsavedChanges)

        page.composer.saveDraftAndClose()

        let saved = try #require(page.drafts.draft(draft.id))
        let voice = try #require(saved.voice, "saving dropped the voice")
        #expect(voice.duration == 7)
        #expect(voice.waveform == [1, 5, 9])
        #expect(FileManager.default.fileExists(atPath: page.drafts.voiceURL(voice).path))
        #expect(!voiceComposer.hasTake, "the bar was not handed back")
        page.drafts.delete(draft.id)
        #expect(!FileManager.default.fileExists(atPath: page.drafts.voiceURL(voice).path), "a deleted draft left its voice")
    }

    /// Opening another draft keeps the voice on screen as a draft of its own.
    @Test func openingAnotherDraftKeepsTheVoiceOnScreen() async throws {
        let page = try await openPage(recordsVoice: true)
        let voiceComposer = try #require(page.composer.voiceComposer)
        let withVoice = try #require(page.drafts.save("First", voice: try take(3)))
        let plain = try #require(page.drafts.save("Second"))
        page.composer.open(withVoice)
        page.panel.composerText = "First, edited"
        #expect(page.composer.hasUnsavedChanges)

        page.composer.open(plain)

        #expect(page.panel.composerText == "Second")
        #expect(!voiceComposer.hasTake, "the other draft has no voice")
        let kept = try #require(page.drafts.draft(withVoice.id))
        #expect(kept.text == "First, edited")
        #expect(kept.voice?.duration == 3, "the voice on screen was lost")
        page.drafts.delete(withVoice.id)
    }

    /// The draft's composer declares a voice post's voice (#2308): its field
    /// records a minute, the own bubble and the post's column as on every
    /// post. Published, the draft's voice goes with the draft: the page just
    /// published records nothing (a post opened again records a voice
    /// comment where its source carries one, #2309). Without
    /// `-voice-posts`, no voice at all.
    @Test func theDraftDeclaresAPostsVoiceUntilItIsPublished() async throws {
        let page = try await openPage(recordsVoice: true)
        let bar = page.panel.composeBar
        #expect(bar.configuration.voice == .post)
        #expect(bar.configuration.column == .post)
        #expect(bar.speaksFromField)
        #expect(page.composer.voiceComposer?.recorder.limit == TextPostVoice.maximumDuration)

        try await publish(page)
        #expect(bar.configuration.voice == .none, "a published post's comments record")
        #expect(!bar.speaksFromField)

        let plain = try await openPage()
        #expect(plain.panel.composeBar.configuration.voice == .none)
    }

    /// Without `-voice-posts` the composer has no bar to record on, and a
    /// draft saved over keeps the voice it had.
    @Test func withoutVoicePostsADraftKeepsItsVoice() async throws {
        let page = try await openPage()
        #expect(page.composer.voiceComposer == nil)
        let draft = try #require(page.drafts.save("Words", voice: try take(5)))
        page.composer.open(draft)
        page.panel.composerText = "Words, more"

        page.composer.saveDraftAndClose()

        let saved = try #require(page.drafts.draft(draft.id))
        #expect(saved.text == "Words, more")
        #expect(saved.voice?.duration == 5)
        page.drafts.delete(draft.id)
    }

    /// The list says a draft speaks, and for how long — in a voice post's
    /// seconds (#2294), rounded down as the timer rounds them.
    @Test func theDraftsListSaysAVoiceAndItsLength() {
        let saved = Date(timeIntervalSince1970: 0)
        let voice = PostDraft(text: "", updatedAtMS: 0, voice: .init(fileName: "x.m4a", duration: 42.8, waveform: []))
        let line = PostDraftsViewController.secondLine(for: voice, saved: saved, now: saved)
        #expect(line.hasPrefix("Voice 42\u{2033} \u{00B7} Saved "), "\(line)")
        let full = PostDraft(text: "", updatedAtMS: 0, voice: .init(fileName: "x.m4a", duration: 60, waveform: []))
        #expect(PostDraftsViewController.secondLine(for: full, saved: saved, now: saved).hasPrefix("Voice 60\u{2033} "))
        let words = PostDraft(text: "Hi", updatedAtMS: 0)
        #expect(PostDraftsViewController.secondLine(for: words, saved: saved, now: saved).hasPrefix("Saved "))
    }

    /// A draft opens in the composer, and publishing it removes it from the list.
    @Test func aPublishedDraftLeavesTheList() async throws {
        let page = try await openPage()
        let draft = try #require(page.drafts.save("From a draft"))

        page.composer.open(draft)
        #expect(page.panel.composerText == "From a draft")
        #expect(page.navigation.isModalInPresentation == false, "unchanged from its saved draft")

        try await publish(page, "From a draft")

        #expect(page.drafts.drafts.isEmpty)
    }

    /// Tapping the draft that is already open keeps the edits on screen — its
    /// row was read before they were made.
    @Test func reopeningTheOpenDraftKeepsTheEdits() async throws {
        let page = try await openPage()
        let draft = try #require(page.drafts.save("Hello"))
        page.composer.open(draft)
        page.panel.composerText = "Hello world"

        page.composer.open(draft)

        #expect(page.panel.composerText == "Hello world")
    }

    /// Deleting the open draft from the list turns its text back into writing
    /// nothing else keeps — so a swipe asks again.
    @Test func deletingTheOpenDraftGuardsTheSwipeAgain() async throws {
        let page = try await openPage()
        let draft = try #require(page.drafts.save("Kept only here"))
        page.composer.open(draft)
        #expect(page.navigation.isModalInPresentation == false)

        page.drafts.delete(draft.id)

        #expect(page.navigation.isModalInPresentation)
    }

    /// ⚠️ A PUBLISH CANNOT FAIL WITHOUT THE AUTHOR BEING TOLD (#795): the
    /// post that did not go is said, comes back as writing, and the sheet
    /// guards it against a swipe — nothing is published, nothing is lost.
    @Test func aFailedPublishIsSaidAndHandsTheTextBackUnderTheSwipeGuard() async throws {
        let page = try await openPage()
        page.publisher.fails = true

        page.panel.debugSend("Did not go")
        try await settle { page.publisher.calls.count == 1 && page.panel.composerText == "Did not go" }

        #expect(page.panel.composerText == "Did not go", "the text did not come back")
        #expect(!page.panel.isPublishing)
        #expect(!page.composer.debugIsPublished)
        let notice = page.panel.presentedViewController as? UIAlertController
        #expect(notice?.title == "Couldn't Publish", "the failure was not said")
        #expect(page.navigation.isModalInPresentation, "a swipe would lose the text that came back")
    }

    /// A publisher that keeps a post going (#3107) lets the page go with the
    /// post on its way, and is told; the draft it came from has become it.
    @Test func aPostThatOutlivesItsPageLetsItClose() async throws {
        let page = try await openPage()
        page.publisher.delay = .milliseconds(400)
        let draft = try #require(page.drafts.save("From a draft"))
        page.composer.open(draft)
        var isLeft = false
        page.composer.onLeftBehind = { isLeft = true }

        page.panel.debugSend("From a draft")
        try await settle { page.panel.isPublishing }
        #expect(page.navigation.isModalInPresentation == false, "the page holds a post that needs it no more")

        try await settle { page.composer.debugIsPublished }
        #expect(!isLeft, "told it was left while it was there")
    }

    /// A post on its way holds the sheet, and no other draft can be opened
    /// into it: it still belongs to the draft it came from.
    @Test func aPostOnItsWayHoldsTheSheet() async throws {
        let page = try await openPage()
        page.publisher.delay = .milliseconds(400)
        let other = try #require(page.drafts.save("Another draft"))

        page.panel.debugSend("On its way")
        try await settle { page.panel.isPublishing }
        #expect(page.navigation.isModalInPresentation, "the sheet holds while the post is on its way")
        page.composer.open(other)
        #expect(page.panel.composerText.isEmpty, "no draft opens into a post on its way")

        try await settle { page.composer.debugIsPublished }
        try await settle { !page.panel.isPublishing }
        #expect(page.navigation.isModalInPresentation == false)
        #expect(page.drafts.drafts.map(\.text) == ["Another draft"], "the other draft is untouched")
    }
}
