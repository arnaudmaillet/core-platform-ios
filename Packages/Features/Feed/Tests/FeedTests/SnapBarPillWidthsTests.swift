import CoreModels
import CoreStorage
import DesignSystem
import MediaCore
import MediaCoreFixtures
import PostSurfaces
import Testing
import UIKit
@testable import Feed
@testable import ThreadKit

/// NOTHING IN THE FULL-SCREEN FEED'S BARS IS FOLDED AWAY, on every phone width
/// the app supports, down to the iPhone SE's 375pt: a run one point too wide
/// is folded whole into UIKit's `•••` (`SnapBarPillWidths`, on measured
/// platters).
@MainActor
struct SnapBarPillWidthsTests {
    /// The comments' Popular | Recent selector as it draws (#2007).
    static var tabs: CGFloat { CommentTabsSelector().width }
    /// iPhone SE, the 6.1" and 6.3" phones, the Pro Max.
    nonisolated static let phoneWidths: [CGFloat] = [375, 393, 402, 440]

    /// The engaged bar (#2007): the leading bubble, the Popular | Recent
    /// selector and the wallet — the day pill takes what is left — fit every phone with the balance the
    /// badge draws most often (a "250", 71pt on the iPhone 18 Pro). A real bar
    /// is `noItemIsFoldedAwayOnAPhone`'s.
    @Test(arguments: phoneWidths)
    func theEngagedRunWithTheTabsFitsEveryPhone(_ width: CGFloat) {
        let padding = SnapBarPillWidths.navItemPadding
        let spacing = SnapBarPillWidths.pillSpacing
        for wallet in [nil, 71] as [CGFloat?] {
            let run = SnapBarPillWidths.navBarMargin * 2
                + (SnapBarPillWidths.backButtonWidth + padding)
                + (spacing + Self.tabs + padding)
                + (wallet.map { $0 + padding + spacing } ?? 0)
            #expect(run + SnapBarPillWidths.slack <= width,
                    "\(width)pt, wallet \(wallet ?? 0), tabs \(Self.tabs): the run is \(run)")
        }
    }

    // MARK: - On a real bar

    /// ⚠️ THE FOLD, CHECKED WHERE IT HAPPENS. On every phone width, the feed
    /// in a window with a text page's busiest bars — the Popular | Recent
    /// selector beside the back arrow (#2007), the day, the toolbar's field
    /// and its neighbours, at the default and the largest text size — hosts
    /// every item. A custom view the bar swept into `•••` never reaches the
    /// window (its chain dead-ends at its item wrapper), which is what this
    /// reads.
    @Test(arguments: phoneWidths, [UIContentSizeCategory.large, .extraExtraExtraLarge])
    func noItemIsFoldedAwayOnAPhone(_ width: CGFloat, _ size: UIContentSizeCategory) async throws {
        let feed = SnapFeedViewController(
            viewModel: FeedViewModel(repository: InertPillFeedProvider(), unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewer: { nil }
        )
        let nav = UINavigationController(rootViewController: UIViewController())
        nav.pushViewController(feed, animated: false)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 812))
        window.traitOverrides.preferredContentSizeCategory = size
        window.rootViewController = nav
        window.isHidden = false
        defer { window.isHidden = true }
        for _ in 0..<100 where feed.view.window == nil {
            try await Task.sleep(for: .milliseconds(10))
        }

        feed.setCommentTabsAvailable(true)
        feed.setEngagedChrome(true, hasMedia: false, animated: false)
        feed.commentsDayBar.setCommentsDay(Calendar.current.startOfDay(for: Date()))
        for _ in 0..<30 {
            nav.view.setNeedsLayout()
            nav.view.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(10))
        }

        let left = feed.navigationItem.leftBarButtonItems ?? []
        let sort = try #require(left.compactMap { $0.customView as? PagedTabBar }.first)
        let day = try #require(feed.debugCommentsDayPill)
        #expect(sort.window != nil, "\(width)pt \(size.rawValue): the tabs were folded away")
        #expect(day.window != nil, "\(width)pt \(size.rawValue): the day was folded away")
        let toolbar = (feed.toolbarComposer.readerBar.items ?? []).filter { $0.customView != nil }
        #expect(toolbar.contains { $0.identifier == SnapPageToolbar.ID.write }, "the bar has no field")
        for item in toolbar {
            #expect(item.customView?.window != nil,
                    "\(width)pt \(size.rawValue): \(item.identifier ?? "an item") was folded away")
        }
    }
}

/// No pages: the tests drive the bars directly.
private final class InertPillFeedProvider: FeedProviding, @unchecked Sendable {
    func cachedFirstPage() async -> [FeedEntry]? { nil }
    func loadFirstPage() async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPage(afterToken token: String) async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPost(_ id: PostID) async throws -> FeedEntry {
        throw URLError(.fileDoesNotExist)
    }
}
