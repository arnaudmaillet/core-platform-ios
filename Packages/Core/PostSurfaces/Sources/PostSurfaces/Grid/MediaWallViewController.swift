import CoreModels
import CoreNavigation
import CoreStorage
import DesignSystem
import MediaCore
import MediaPlayback
import PostGrid
import UIKit

/// The posts of the wall, in the order it shows them, page by page (#3244).
/// The wall knows nothing of how they were chosen: which posts is still open.
@MainActor
public protocol MediaWallSource: AnyObject {
    /// The page after `token`, the first one for nil; no next token at the end.
    func page(after token: String?) async throws -> (posts: [GalleryPost], next: String?)
}

/// The wall of media (#3244): three columns to the screen, up and down freely,
/// to the side by one or two columns. Behind `-media-wall`.
///
/// `PostGridPageView` in its `.grid` style under the wall's own layout: its
/// tiles, their autoplay and their opening through the shared hero are every
/// grid's. Of its own: where the tiles are (`MediaWallGrid`), how they move
/// (`MediaWallScroll`), and how much is loaded ahead.
@MainActor
public final class MediaWallViewController: UIViewController {
    private let page: PostGridPageView
    private let layout = MediaWallLayout()
    private let source: any MediaWallSource
    private let openPost: (UIViewController, SnapFeedHeroOrigin, [PostID]) -> Void

    /// Every post of the visit, at its rank: one that left keeps its place.
    private var posts: [GalleryPost] = []
    private let withheldPosts: UnavailablePosts
    private var withheldObservation: ViewerEventSubscription?
    private var known: Set<PostID> = []
    private var nextToken: String?
    private var hasMore = true
    private var loading: Task<Void, Never>?
    /// The last page failed: the next one waits for the viewer's next drag, or
    /// each step of a scroll would ask again.
    private var waitsForDrag = false
    private var standsAtFirst = false

    /// How many posts follow the tapped one into the reader, as from a grid.
    private static let seedWindow = 40
    /// How far past the screen the wall is filled, in screens.
    private static let ahead: CGFloat = 1.5

    private lazy var continuation = GridFeedContinuation(
        ids: { [weak self] in self?.page.posts.map(\.id) ?? [] },
        hasMore: { [weak self] in self?.hasMore ?? false },
        askMore: { [weak self] in self?.loadNext() }
    )

    public init(
        source: any MediaWallSource, imagePipeline: ImagePipeline, videoPlayback: VideoPlaybackController?,
        bookmarks: PostBookmarkStore?, withheldPosts: UnavailablePosts, postOpenWarm: PostOpenWarm? = nil,
        openPost: @escaping (UIViewController, SnapFeedHeroOrigin, [PostID]) -> Void
    ) {
        self.source = source
        self.withheldPosts = withheldPosts
        self.openPost = openPost
        page = PostGridPageView(
            imagePipeline: imagePipeline, style: .grid, videoPlayback: videoPlayback,
            bookmarks: bookmarks, withheldPosts: withheldPosts, gridLayout: layout
        )
        page.postOpenWarm = postOpenWarm
        super.init(nibName: nil, bundle: nil)
        hidesBottomBarWhenPushed = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override public func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Surface.plainPage
        page.pin(to: view)
        page.collectionView.refreshControl = nil
        let scroll = MediaWallScroll(scrollView: page.collectionView, layout: layout)
        scroll.onMove = { [weak self] in self?.loadIfNear() }
        scroll.onDrag = { [weak self] in self?.waitsForDrag = false }
        scroll.isHeld = { [weak page] in page?.frozenContentInset != nil }
        scroll.setBottomInset = { [weak page] in page?.additionalBottomInset = $0 }
        layout.onLaid = { [weak self] in self?.wasLaid() }
        (page.collectionView as? EdgeYieldingCollectionView)?.yieldsLeadingEdge = true
        page.wallScroll = scroll
        page.onItemTapped = { [weak self] index in self?.openTile(at: index) }
        // "Try Again", on a first page that failed.
        page.onRefresh = { [weak self] in self?.loadNext() }
        page.render(.loading)
        withheldObservation = withheldPosts.onChange { [weak self] ids in
            if let self, posts.contains(where: { ids.contains($0.id) }) { show() }
        }
        loadNext()
    }

    override public func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard !standsAtFirst else { return }
        page.layoutIfNeeded()
        wasLaid()
    }

    /// The wall knows where its tiles are: the first time, the first post stands
    /// in the middle; each time, the viewer may go over what is filled.
    private func wasLaid() {
        guard layout.pitch.width > 0 else { return }
        page.wallScroll?.applyReach()
        if !standsAtFirst {
            standsAtFirst = true
            page.wallScroll?.standAtFirst()
        }
        loadIfNear()
    }

    // MARK: - The posts

    private func loadNext() {
        guard hasMore, loading == nil else { return }
        let token = nextToken
        loading = Task { [weak self, source] in
            let answer = try? await source.page(after: token)
            guard let self, !Task.isCancelled else { return }
            loading = nil
            waitsForDrag = answer == nil
            guard let answer else {
                if posts.isEmpty { page.render(.failed(message: "Couldn't load posts")) }
                return continuation.answered()
            }
            nextToken = answer.next
            hasMore = answer.next != nil
            // Media alone, each post once: it keeps its place for the visit.
            let media = answer.posts.filter { $0.kind != .text && $0.thumbnailURL != nil }
            posts += media.filter { !withheldPosts.contains($0.id) && known.insert($0.id).inserted }
            show()
            continuation.answered()
            loadIfNear()
        }
    }

    private func show() {
        guard !posts.isEmpty else {
            if !hasMore { page.render(.empty(GridEmptyState(title: "No posts yet"))) }
            return
        }
        // A post the viewer may no longer see leaves; the others do not move.
        layout.vacated = Set(posts.indices.filter { withheldPosts.contains(posts[$0].id) })
        page.render(.content(posts.filter { !withheldPosts.contains($0.id) }))
    }

    /// The next page once the filled wall ends within `ahead` screens, any way.
    private func loadIfNear() {
        guard hasMore, loading == nil, !waitsForDrag else { return }
        let seen = page.collectionView.bounds
        let wanted = seen.insetBy(dx: -seen.width * Self.ahead, dy: -seen.height * Self.ahead)
            .intersection(layout.farthest)
        if posts.isEmpty || layout.whole == nil || !layout.reach.insetBy(dx: -1, dy: -1).contains(wanted) { loadNext() }
    }

    // MARK: - Appearance (`DiscoverGalleryViewController`'s)

    override public func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        _ = viewportShare.screenWillAppear(self)
    }

    override public func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        page.endHeroFreeze()
        page.wallScroll?.applyReach()
        page.footChromeCover = view.safeAreaInsets.bottom
        page.clearHeroConcealment()
        page.endPlaybackHandoff()
        viewportShare.report(1)
        page.setAutoplayActive(true)
    }

    override public func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if viewportShare.screenWillDisappear(self) == .flight { page.setAutoplayActive(false) }
    }

    private lazy var viewportShare: ViewportShare = {
        let share = ViewportShare(host: view)
        share.onPlaysChange = { [weak self] plays in self?.page.setAutoplayActive(plays) }
        return share
    }()

    // MARK: - Opening a tile

    private func openTile(at index: Int) {
        let posts = page.posts
        guard posts.indices.contains(index),
              navigationController.map({ PostOpening.canOpen(from: self, on: $0) }) ?? true
        else { return }
        // The wall's list goes on in the reader, in its order.
        let stream = Array(posts[index...].prefix(Self.seedWindow))
        let origin = page.heroOrigin(
            opening: posts[index], stream: stream, in: view,
            continuation: { [weak self] after in await self?.continuation.postIDs(after: after) }
        )
        page.openHoldingStill(from: self) { openPost(self, origin, stream.map(\.id)) }
    }

    #if DEBUG
    var debugPage: PostGridPageView { page }
    var debugLayout: MediaWallLayout { layout }
    #endif
}

// MARK: - How it is left, and its swipes

extension MediaWallViewController: StackScreen, SwipeDeclaring {
    public var leaving: ScreenLeaving { .nativeBack }

    /// Its columns take the swipes to the side: back is the leading strip's.
    ///
    /// ⚠️ THE STRIP IS READ HERE TOO. UIKit's edge pop only takes a quick swipe:
    /// a slow one from the edge is its full-surface pop's, which asks for the
    /// interior slot wherever the finger is (`NativePopGate`), a few points past
    /// where it landed.
    public func swipeTable(at origin: CGPoint) -> SwipeTable {
        guard origin.x > PagedScreenDismissalPolicy.edgeZone + Self.panSlop else { return SwipeTable() }
        return SwipeTable([.rightward: .block(reason: "the wall steps to its columns on the left")])
    }

    /// How far a finger goes before a pan asks to begin.
    private static let panSlop: CGFloat = 12
}
