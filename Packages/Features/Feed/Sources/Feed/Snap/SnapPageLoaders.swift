import CoreModels
import DesignSystem
import UIKit

/// What the full-screen feed's loaders ask of their screen (#2514): its view,
/// which hosts both, the pages and the page settled on, the feed's paging,
/// and the pager the hold moves (#2855).
@MainActor
protocol SnapPageLoadersHost: UIViewController {
    var orderedIDs: [PostID] { get }
    var settledPageIndex: Int { get }
    var viewModel: FeedViewModel { get }
    var collectionView: UICollectionView! { get }
    var pagerDrive: SnapPagerDrive { get }
    var commentsEngagedID: PostID? { get }
}

/// The full-screen feed's two loaders (#2514): the centre one for a feed with
/// no post yet, after the page's grace (`LoaderGate`), and the foot of the
/// hold past the last loaded post (#2855, `SnapPaginationHold`): the paging
/// loader while it holds, the inline retry when the page failed.
///
/// ⚠️ SYNCHRONOUS WITH ITS SCREEN: the render and the scroll callbacks call
/// it in their turn, where they called the screen before.
@MainActor
final class SnapPageLoaders {
    unowned let host: any SnapPageLoadersHost

    /// The hold past the last loaded post (`SnapPageLoaders+Hold`).
    var hold = SnapPaginationHold()

    init(host: any SnapPageLoadersHost) {
        self.host = host
    }

    /// The full-screen rule's loader (the owner, 2026-10-27) for a feed with no
    /// post yet: at the centre, after `SnapMediaWait.grace`, so a page the
    /// device already holds never flashes it.
    private lazy var firstPageLoader: AppLoaderView = {
        let spinner = AppLoaderView(size: .medium)
        spinner.hidesWhenStopped = true
        spinner.translatesAutoresizingMaskIntoConstraints = false
        host.view.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: host.view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: host.view.centerYAnchor)
        ])
        return spinner
    }()
    /// The loader's timing — the kit's (`LoaderGate`, #1768) at the page's grace.
    private lazy var firstPageGate = LoaderGate(grace: SnapMediaWait.grace) { [weak self] showing in
        guard let self else { return }
        if showing {
            isFirstPageLoaderBuilt = true
            host.view.bringSubviewToFront(firstPageLoader)
            firstPageLoader.startAnimating()
        } else if isFirstPageLoaderBuilt {
            firstPageLoader.stopAnimating()
        }
    }

    func setFirstPageWaiting(_ waiting: Bool) {
        waiting ? firstPageGate.begin() : firstPageGate.end()
    }
    /// Built on first need: most feeds open on posts and never show it.
    private var isFirstPageLoaderBuilt = false

    #if DEBUG
    /// Whether the no-post loader is up.
    var debugShowsFirstPageLoader: Bool { isFirstPageLoaderBuilt && firstPageLoader.isAnimating }
    #endif

    /// The spinner shown under the last loaded page while the feed is held,
    /// exactly as the timeline shows one at the end of a loaded batch —
    /// because to the viewer it is the same situation: there IS more, and it
    /// is not here yet.
    lazy var pagingFooter: AppLoaderView = {
        let spinner = AppLoaderView(size: .medium)
        spinner.hidesWhenStopped = true
        spinner.translatesAutoresizingMaskIntoConstraints = false
        host.view.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: host.view.centerXAnchor),
            spinner.bottomAnchor.constraint(
                equalTo: host.view.safeAreaLayoutGuide.bottomAnchor, constant: -SnapPageLoaders.footClearance
            )
        ])
        return spinner
    }()

    /// How far above the safe area the foot sits: clear of the bottom chrome
    /// (a media page's bar, a text page's toolbar), which it would sit under.
    static let footClearance: CGFloat = 72

    /// The inline retry in the loader's place when the next page failed
    /// (the owner, 2026-12-11: no toast).
    lazy var retryButton: AppButton = {
        let button = AppButton(
            aspect: .pill(.quiet), size: .row,
            content: AppButton.Content(title: SnapPageLoaders.retryTitle, symbol: AppSymbol.refreshArrow.rawValue)
        )
        button.accessibilityLabel = SnapPageLoaders.retryLabel
        button.isHidden = true
        button.translatesAutoresizingMaskIntoConstraints = false
        host.view.addSubview(button)
        NSLayoutConstraint.activate([
            button.centerXAnchor.constraint(equalTo: host.view.centerXAnchor),
            button.bottomAnchor.constraint(
                equalTo: host.view.safeAreaLayoutGuide.bottomAnchor, constant: -SnapPageLoaders.footClearance
            )
        ])
        button.addAction(UIAction { [weak self] _ in self?.retryNextPage() }, for: .primaryActionTriggered)
        return button
    }()
    var isRetryBuilt = false
    #if DEBUG
    /// The post the hold last moved the feed on to. Tests.
    var debugMovedOnTo: Int?
    #endif

    static let retryTitle = "Couldn't load more · Try again"
    static let retryLabel = "Couldn't load more posts. Try again"
}
