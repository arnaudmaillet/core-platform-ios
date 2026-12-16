import CoreModels
import CoreNavigation
import DesignSystem
import LaunchArguments
import MediaCore
import NotificationsInterface
import UIKit

/// The notifications list, as the shell's left drawer shows it: "New" (the six
/// most recent, then "Show more"), then "Earlier". Rows lie on the page with
/// no separators and no unread tint — see `NotificationSection` and
/// `NotificationCell` for why.
///
/// It does not know it lives in a drawer. The drawer container forwards real
/// appearance callbacks, and those are what drive the visit: `viewWillAppear`
/// refreshes, `viewDidAppear` starts reporting the rows the viewer SEES (each
/// one's pink dot read once it is half on screen, #1572), `viewDidDisappear`
/// ends the visit (see `NotificationsViewModel`).
final class NotificationsViewController: UIViewController {
    enum Item: Hashable {
        case row(String)
        case showMore(NotificationSection.Kind)
        /// Under the last row while there is another page (#608): a spinner,
        /// or "Try Again" after a failure.
        case pageFooter
    }

    /// How close to the end a row has to come into view to ask for the next
    /// page — early enough that it usually lands before the end does.
    static let nearEndRowCount = 5

    let viewModel: NotificationsViewModel
    private let imagePipeline: ImagePipeline?

    private(set) lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout())
    private let refreshControl = AppRefreshControl()
    /// Rows where the rows will be, until the first page lands (charter P8).
    /// Rows under the list's section title, as the notifications land
    /// (#1774), at the row's own pitch (#2880), the faces past the unseen
    /// dot's column (#2891).
    private let skeleton = PersonListSkeletonView(
        avatarSize: NotificationCell.Metrics.avatarArea, trailing: .timeBone, header: .sectionTitle,
        rowPadding: NotificationCell.Metrics.verticalPadding, faceLeading: NotificationCell.Metrics.faceLeading
    )
    private let emptyState = EmptyStateView()

    private(set) var dataSource: UICollectionViewDiffableDataSource<NotificationSection.Kind, Item>!
    private var sections: [NotificationSection] = []
    private var modelsByID: [String: NotificationDisplayModel] = [:]
    /// True between `viewDidAppear` and `viewWillDisappear` — the only time a
    /// change is worth animating.
    private var isOnScreen = false

    // The mute toolbar (#1575): see `NotificationsViewController+Mute`.
    let muteModel: NotificationsMuteModel?
    /// The pause the toolbar SHOWS — the server's, once it has answered: the
    /// new look comes with its toast (#2143).
    var shownPause: PushPause = .off
    var shownMuteLook: MuteLook?
    /// A mute or unmute on its way, until the server answers (#1775): the
    /// wide button wears the loader.
    var isWritingMute = false
    weak var muteButton: StretchedBarLabel?
    var muteTimerItem: UIBarButtonItem?
    /// The mute toolbar's items, kept by identifier (#2331).
    let muteBarStore = BarItemStore()
    var muteTick: Timer?

    /// The shell's opener for a post notification (#1577); nil routes it.
    private let openPost: (@MainActor (NotificationPostOpening) -> Void)?

    /// Select at the bar's corner, Clear All / Clear (n) in the select mode,
    /// and a row's swipe (#1574, #2730): where the server can clear. See
    /// `NotificationsViewController+Select`.
    let offersSelect: Bool
    /// The corner's items, kept by identifier (#2331).
    let cornerBarStore = BarItemStore()

    /// - Parameters:
    ///   - muteModel: the mute toolbar; nil shows none.
    ///   - offersClearAll: Select in the bar and the row swipe (#1574,
    ///     #2730), where the server can clear.
    ///   - openPost: opens a post notification's post above the drawer
    ///     (#1577); nil routes it (`.post`), the drawer closing.
    init(
        viewModel: NotificationsViewModel, imagePipeline: ImagePipeline?, muteModel: NotificationsMuteModel? = nil,
        offersClearAll: Bool = false,
        openPost: (@MainActor (NotificationPostOpening) -> Void)? = nil
    ) {
        self.viewModel = viewModel
        self.imagePipeline = imagePipeline
        self.muteModel = muteModel
        self.openPost = openPost
        offersSelect = offersClearAll
        super.init(nibName: nil, bundle: nil)
        if openPost != nil {
            viewModel.opensPost = { [weak self] row, post in self?.openPostAboveDrawer(row: row, post: post) ?? false }
        }
    }

    // MARK: - A post, above the drawer (#1577)

    /// Hands the post to the shell's opener, with the row's still as the
    /// flight's origin when it shows one. False when the list is not on
    /// screen or already covered: the route goes instead.
    private func openPostAboveDrawer(row: String, post: PostID) -> Bool {
        guard let openPost, view.window != nil, presentedViewController == nil else { return false }
        let thumbnail: NotificationPostOpening.Thumbnail? = cell(forRow: row).flatMap { cell in
            guard cell.heroCover != nil else { return nil }
            return NotificationPostOpening.Thumbnail(
                cover: cell.heroCover,
                cornerRadius: NotificationCell.Metrics.thumbnailRadius,
                // Read live: the row is looked up again each time, since a
                // recycled cell is another row's.
                frame: { [weak self] space in self?.thumbnailFrame(row: row, in: space) },
                setConcealed: { [weak self] concealed in self?.cell(forRow: row)?.setHeroConcealed(concealed) }
            )
        }
        openPost(NotificationPostOpening(
            postID: post.rawValue, presenter: self, thumbnail: thumbnail, newCommenters: viewModel.newCommenters(ofRow: row)
        ))
        return true
    }

    func cell(forRow id: String) -> NotificationCell? {
        guard let path = dataSource.indexPath(for: .row(id)) else { return nil }
        return collectionView.cellForItem(at: path) as? NotificationCell
    }

    /// The row's still in `space`; nil once the row has left the list's
    /// visible part.
    private func thumbnailFrame(row: String, in space: UICoordinateSpace) -> CGRect? {
        guard let rowCell = cell(forRow: row) else { return nil }
        guard collectionView.bounds.intersects(rowCell.convert(rowCell.bounds, to: collectionView)) else { return nil }
        return rowCell.heroFrame(in: space)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Notifications"
        navigationItem.largeTitleDisplayMode = .always
        view.backgroundColor = Surface.page
        configureCollectionView()
        configureStatusViews()
        installSwipeEquivalents { [weak self] kind in self?.performSwipeAction(kind) ?? false }

        viewModel.onPhaseChange = { [weak self] phase in self?.render(phase) }
        viewModel.onRefreshFailed = { [weak self] message in
            guard let self else { return }
            refreshControl.endRefreshing()
            Feedback.failure(message, from: self)
        }
        viewModel.onPageFooterChange = { [weak self] _ in
            guard let self, !sections.isEmpty else { return }
            apply(sections)
        }
        viewModel.onClearFailed = { [weak self] in
            guard let self else { return }
            Feedback.failure("Couldn't clear your notifications", from: self)
        }
        updateCornerItems(animated: false)
        render(.loading)
        viewModel.viewDidLoad()
        installMuteToolbar()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        viewModel.willReveal()
        showMuteToolbar()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isOnScreen = true
        viewModel.didReveal()
        reportSeenRows()
        #if DEBUG
        debugShowMoreIfRequested()
        debugRowDemosIfRequested()
        #endif
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isOnScreen = false
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // Leaving the screen ends the select mode, clearing nothing (#2730).
        setSelecting(false)
        stopMuteTick()
        viewModel.didConceal()
        // The next visit starts at the top, where "New" is.
        collectionView.setContentOffset(
            CGPoint(x: 0, y: -collectionView.adjustedContentInset.top), animated: false
        )
    }

    // MARK: - Setup

    /// The first section title's step under the large title.
    private static let firstHeaderTopPadding: CGFloat = Spacing.sm

    private func makeLayout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout { [weak self] index, environment in
            var configuration = UICollectionLayoutListConfiguration(appearance: .plain)
            configuration.showsSeparators = false
            // A row's Clear, swiped from the trailing edge (#2730).
            configuration.trailingSwipeActionsConfigurationProvider = { [weak self] indexPath in
                self?.swipeActions(at: indexPath)
            }
            configuration.backgroundColor = .clear
            configuration.headerMode = .supplementary
            // The first title a small step under the large title; "Earlier"
            // the app's one section gap under the rows above it
            // (`Spacing.section` to its line, the bar's own air counted in).
            configuration.headerTopPadding = index == 0
                ? Self.firstHeaderTopPadding
                : SectionTitleView.gapAbove(traits: environment.traitCollection)
            let section = NSCollectionLayoutSection.list(using: configuration, layoutEnvironment: environment)
            // A plain list pins its headers; these scroll with their rows.
            // "New" and "Earlier" are landmarks in one list, not sticky
            // chrome — and pinned on a clear background they would sit over
            // the rows passing under them.
            for header in section.boundarySupplementaryItems {
                header.pinToVisibleBounds = false
            }
            return section
        }
    }

    private func configureCollectionView() {
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        // The select mode is the list's editing: a tap ticks a row (#2730).
        collectionView.allowsMultipleSelectionDuringEditing = true
        // UIKit's soft edge effect under its bar (asked for, 2026-09-28):
        // rows scrolling up under "Notifications" soften into the system's
        // own top-edge blur — the titled header's rule since #1591. Through
        // the contract, not the style by hand (#2240), but with no clearance:
        // the list rests on its large title, so "New" already sits far below
        // the fade, which only reaches the rows once the title has folded by
        // scrolling (seen on the simulator: 40 pt of empty space with one).
        collectionView.prefersSoftTopEdge(keepsContentBelowFade: false)
        collectionView.pin(to: view)
        // Named, not searched for: the effect is drawn where the navigation
        // bar's pocket meets the scroll view it TRACKS, and the skeleton and
        // the empty state are siblings of this list. Registering it also
        // keeps the large title collapsing with the rows inside the drawer's
        // custom container, whatever order the views end up in.
        setContentScrollView(collectionView, for: .top)

        refreshControl.onRefresh = { [weak self] in self?.viewModel.refresh() }
        collectionView.refreshControl = refreshControl

        let rowRegistration = UICollectionView.CellRegistration<NotificationCell, String> {
            [weak self] cell, _, id in
            guard let self, let model = modelsByID[id] else { return }
            cell.configure(with: model, imagePipeline: imagePipeline)
        }
        let showMoreRegistration = UICollectionView.CellRegistration<NotificationShowMoreCell, Int> {
            cell, _, hiddenCount in
            cell.configure(hiddenCount: hiddenCount)
        }
        // The kit's paging footer (#1768); a failed one is tapped through
        // the list's selection (`didSelectItemAt`).
        let pageFooterRegistration = UICollectionView.CellRegistration<PagingFooterCell, Bool> {
            cell, _, failed in
            cell.footer.loadingAccessibilityLabel = "Loading more notifications"
            cell.configure(failed ? .failed : .loading)
        }
        // The app's one section title (`SectionTitleView`): a heading, no
        // count, nothing to tap.
        let headerRegistration = UICollectionView.SupplementaryRegistration<SectionTitleSupplementaryView>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] header, _, indexPath in
            guard let self, sections.indices.contains(indexPath.section) else { return }
            header.configure(.init(title: sections[indexPath.section].title))
        }

        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) {
            [weak self] collectionView, indexPath, item in
            switch item {
            case .row(let id):
                return collectionView.dequeueConfiguredReusableCell(using: rowRegistration, for: indexPath, item: id)
            case .showMore(let kind):
                let hidden = self?.sections.first { $0.kind == kind }?.hiddenCount ?? 0
                return collectionView.dequeueConfiguredReusableCell(using: showMoreRegistration, for: indexPath, item: hidden)
            case .pageFooter:
                let failed = self?.viewModel.pageFooter == .retry
                return collectionView.dequeueConfiguredReusableCell(using: pageFooterRegistration, for: indexPath, item: failed)
            }
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: headerRegistration, for: indexPath)
        }
    }

    /// Which of the skeleton, the list and the status shows, on the kit's
    /// timing (#1770, `ScreenLoadingHost`): no skeleton for a list that
    /// answers at once, held its minimum once up, and "taking longer" with a
    /// retry after 10 s.
    /// The loading's clock (#1770). Injectable so a test steps it instead of
    /// reading the wall clock.
    var skeletonClock: LoadingClock = .system
    private lazy var loading: ScreenLoadingHost = {
        let host = ScreenLoadingHost(
            container: view, skeleton: skeleton, content: collectionView, status: emptyState, clock: skeletonClock
        )
        host.onTakingLonger = { [weak self] in
            guard let self else { return }
            emptyState.configure(
                symbolName: TakingLongerCopy.symbol,
                title: TakingLongerCopy.title,
                subtitle: "Your notifications are still on their way.",
                actionTitle: TakingLongerCopy.action
            ) { [weak self] in self?.retryLoad() }
            loading.showStatus()
        }
        return host
    }()

    #if DEBUG
    /// Whether the skeleton shows now — what a test reads.
    var debugShowsSkeleton: Bool { !skeleton.isHidden && skeleton.alpha > 0 }
    #endif

    /// Try Again: the wait starts over under the skeleton's timing.
    private func retryLoad() {
        loading.load()
        viewModel.retry()
    }

    private func configureStatusViews() {
        // ⚠️ ON THE LIST'S GRID, NOT THE VIEW'S EDGES (#2880): the list's
        // content starts at its safe-area inset — under the large title,
        // above the Mute toolbar — and "New" a step below that. Pinned to
        // the edges, the first rows ran under the title and the last under
        // the toolbar. The guide follows the title as it folds or grows.
        skeleton.isHidden = true
        skeleton.constrain(in: view) { parent in
            skeleton.topAnchor.constraint(
                equalTo: parent.safeAreaLayoutGuide.topAnchor, constant: Self.firstHeaderTopPadding
            )
            skeleton.leadingAnchor.constraint(equalTo: parent.leadingAnchor)
            skeleton.trailingAnchor.constraint(equalTo: parent.trailingAnchor)
            skeleton.bottomAnchor.constraint(equalTo: parent.safeAreaLayoutGuide.bottomAnchor)
        }
        emptyState.pin(to: view)
        emptyState.isHidden = true
    }

    // MARK: - Render

    private func render(_ phase: NotificationsViewModel.Phase) {
        // No rows, no select mode: the mode ends with the last row. A
        // refresh's loading keeps it (its rows stay).
        switch phase {
        case .empty, .failed: setSelecting(false)
        case .loading, .content: break
        }
        updateCornerItems(animated: isOnScreen)
        switch phase {
        case .loading:
            // A pull-to-refresh keeps its own indicator and its rows; only a
            // first load, with nothing to show, wears the skeleton (the host
            // keeps rows already on screen).
            if refreshControl.isRefreshing {
                emptyState.isHidden = true
            } else {
                loading.load()
            }
        case .content(let sections):
            refreshControl.endRefreshing()
            apply(sections)
            loading.showContent()
        case .empty:
            refreshControl.endRefreshing()
            emptyState.configure(
                symbolName: AppSymbol.bell.name(role: .mark),
                title: "No notifications yet",
                subtitle: "Likes, comments and mentions of your posts will show up here."
            )
            loading.showStatus()
        case .failed(let message):
            refreshControl.endRefreshing()
            emptyState.configure(
                symbolName: AppSymbol.wifiAlert.name(role: .mark),
                title: message,
                actionTitle: "Try Again"
            ) { [weak self] in
                self?.retryLoad()
            }
            loading.showStatus()
        }
    }

    private func apply(_ newSections: [NotificationSection]) {
        let previous = modelsByID
        sections = newSections
        modelsByID = Dictionary(
            newSections.flatMap(\.rows).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }
        )

        var snapshot = NSDiffableDataSourceSnapshot<NotificationSection.Kind, Item>()
        for section in newSections {
            snapshot.appendSections([section.kind])
            snapshot.appendItems(section.rows.map { .row($0.id) }, toSection: section.kind)
            if section.hiddenCount > 0 {
                snapshot.appendItems([.showMore(section.kind)], toSection: section.kind)
            }
        }
        // The page footer closes the LAST section, whichever it is.
        if viewModel.pageFooter != .none, let last = newSections.last {
            snapshot.appendItems([.pageFooter], toSection: last.kind)
        }
        // A row whose content changed under the same id (a new time, a fold
        // that added a sender) is re-drawn in place.
        let changed = modelsByID.compactMap { id, model -> Item? in
            guard let old = previous[id], old != model else { return nil }
            return .row(id)
        }
        snapshot.reconfigureItems(changed.filter { snapshot.indexOfItem($0) != nil })
        let showMores = newSections.map { Item.showMore($0.kind) }.filter { snapshot.indexOfItem($0) != nil }
        if !showMores.isEmpty { snapshot.reconfigureItems(showMores) }
        if snapshot.indexOfItem(.pageFooter) != nil {
            snapshot.reconfigureItems([.pageFooter])
        }
        dataSource.apply(snapshot, animatingDifferences: isOnScreen && !previous.isEmpty) { [weak self] in
            self?.reportSeenRows()
            // A ticked row that left takes its tick with it.
            self?.selectionDidChange()
        }
    }

    #if DEBUG
    /// `-notifications-show-more`: presses "Show more" a second after the list
    /// is first on screen, so the expansion can be filmed without a tap.
    private func debugShowMoreIfRequested() {
        guard LaunchArgument.notificationsShowMore.isPassed() else { return }
        QAWait.until("-notifications-show-more: a list with Show more", { [weak self] in
            guard let self else { return true }
            return sections.contains { $0.hiddenCount > 0 }
        }) { [weak self] in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                guard let self, let kind = sections.first(where: { $0.hiddenCount > 0 })?.kind else { return }
                viewModel.showMore(in: kind)
            }
        }
    }

    /// `-notifications-read-demo` reads every row in place, and
    /// `-notifications-select-demo` turns the select mode on then off, once
    /// the rows are on screen (#2891): what a recording shows without a tap.
    private func debugRowDemosIfRequested() {
        let reads = LaunchArgument.notificationsReadDemo.isPassed()
        let selects = LaunchArgument.notificationsSelectDemo.isPassed()
        guard reads || selects else { return }
        QAWait.until("-notifications-read/select-demo: rows on screen", { [weak self] in
            guard let self else { return true }
            return !sections.isEmpty && !collectionView.isHidden
        }) { [weak self] in
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                guard let self else { return }
                print("[notif-demo] \(reads ? "read every row" : "select on")")
                if reads { viewModel.debugReadEveryRowInPlace() }
                guard selects else { return }
                setSelecting(true)
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                    print("[notif-demo] select off")
                    self?.setSelecting(false)
                }
            }
        }
    }
    #endif
}

// MARK: - Rows seen (#1572)

extension NotificationsViewController {
    /// A row counts as seen once this much of it is on screen.
    static let seenFraction: CGFloat = 0.5

    /// The rows at least `seenFraction` inside the visible band — the list's
    /// bounds less the bars' insets. Only while the drawer is fully open: a
    /// peek or a slide is not a look.
    var seenRowIDs: [String] {
        guard isOnScreen else { return [] }
        let band = collectionView.bounds.inset(by: collectionView.adjustedContentInset)
        return collectionView.indexPathsForVisibleItems.compactMap { indexPath in
            guard case .row(let id) = dataSource.itemIdentifier(for: indexPath),
                  let frame = collectionView.layoutAttributesForItem(at: indexPath)?.frame,
                  frame.height > 0 else { return nil }
            let shown = frame.intersection(band).height
            return shown / frame.height >= Self.seenFraction ? id : nil
        }
    }

    /// Hands the rows on screen to the view model, which reads each once.
    private func reportSeenRows() {
        let ids = seenRowIDs
        if !ids.isEmpty { viewModel.didSee(rowIDs: ids) }
    }
}

extension NotificationsViewController: UICollectionViewDelegate {
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        reportSeenRows()
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        let item = dataSource.itemIdentifier(for: indexPath)
        // In the select mode a tap ticks the row and never opens it (#2730).
        if collectionView.isEditing, case .row = item { return selectionDidChange() }
        collectionView.deselectItem(at: indexPath, animated: true)
        switch item {
        case .row(let id):
            viewModel.didSelect(id)
        case .showMore(let kind):
            viewModel.showMore(in: kind)
        case .pageFooter:
            viewModel.retryPage()
        case nil:
            break
        }
    }

    func collectionView(_ collectionView: UICollectionView, didDeselectItemAt indexPath: IndexPath) {
        if collectionView.isEditing { selectionDidChange() }
    }

    /// Paging (#608): one of the last rows, or the footer itself, coming into
    /// view asks for the next page. Deferred, so the page's snapshot is never
    /// applied from inside the display pass.
    func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        guard viewModel.pageFooter == .loading, let item = dataSource.itemIdentifier(for: indexPath),
              dataSource.snapshot().itemIdentifiers.suffix(Self.nearEndRowCount).contains(item) else { return }
        DispatchQueue.main.async { [weak self] in self?.viewModel.loadNextPageIfNeeded() }
    }

    /// Only the "Try Again" footer answers a tap; the spinner is not a button.
    func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool {
        dataSource.itemIdentifier(for: indexPath) != .pageFooter || viewModel.pageFooter == .retry
    }
}
