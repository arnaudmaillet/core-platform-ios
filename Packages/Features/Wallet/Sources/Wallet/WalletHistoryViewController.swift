import CoreNetworking
import CoreStorage
import DesignSystem
import PostGrid
import UIKit

/// The wallet's history (#400), from the server (wallet.v1
/// `ListWalletTransactions`) — every claim, stake, gift and purchase, newest
/// first, page by page, for both currencies or one, grouped by day (#1478).
/// Settings → Wallet and Purchases opens it, and so does the Wallet sheet's
/// Activity.
///
/// Nothing is sold for real money (the backend's decision of 2026-10-08), so
/// there is no Restore Purchases and no spending limit: the page is the
/// ledger, and a kind this build does not know is shown plainly rather than
/// hidden.
@MainActor
final class WalletHistoryViewController: UIViewController {
    enum Filter: Int, CaseIterable {
        case all, likes, gems

        var title: String {
            switch self {
            case .all: "All"
            case .likes: "Likes"
            case .gems: GemSymbol.name
            }
        }

        var currency: WalletTransaction.Currency? {
            switch self {
            case .all: nil
            case .likes: .likes
            case .gems: .gems
            }
        }

        /// Its stored list's name (#1776).
        var storedName: String {
            switch self {
            case .all: "all"
            case .likes: "likes"
            case .gems: "gems"
            }
        }
    }

    /// The list's sections: the filter, one per day of movements (the
    /// viewer's calendar), the undated ones, and the status rows.
    private nonisolated enum Section: Hashable {
        case filter
        case day(Date)
        case undated
        case status
    }

    private nonisolated enum Item: Hashable {
        case filter
        case transaction(WalletTransaction)
        /// A row's bones while the first page is out (#1494).
        case bone(Int)
        case loading
        case failed
        /// Past 10 s (#1770): a row a tap retries.
        case takingLonger
        case empty
        case loadingMore
    }

    private let wallet: WalletStore
    private var filter: Filter = .all
    private var transactions: [WalletTransaction] = []
    private var nextPageToken: String?
    private var phase: Phase = .loading
    private var failure: NetworkFailure?
    /// The page on its way, and which filter asked for it: a page for a
    /// filter the viewer left lands nowhere.
    private var pageLoad: Task<Void, Never>?
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, Item>!

    private enum Phase { case loading, loaded, failed }

    /// Each filter's listing as it was left (#1494): switching back shows it
    /// at once — no loading pass, no glitch (filmed, 2026-10-21).
    private struct Listing {
        var transactions: [WalletTransaction]
        var nextPageToken: String?
        var phase: Phase
    }
    private var listings: [Filter: Listing] = [:]

    /// How many rows the first page's bones stand for.
    static let boneRows = 6

    /// In the Rewards sheet (#1494): "Activity", large, and the filter at the
    /// bar's trailing end — the Stakes screen's bar; in Settings, "Wallet and
    /// Purchases" with the filter as its first row.
    private let filterInBar: Bool
    /// Each filter's first page on the device (#1776): the history opens on
    /// it, and so does a filter change, then revalidates in place.
    private let deviceCache: WalletHistoryLocalCache?

    init(wallet: WalletStore, filterInBar: Bool = false, deviceCache: WalletHistoryLocalCache? = nil) {
        self.wallet = wallet
        self.filterInBar = filterInBar
        self.deviceCache = deviceCache
        super.init(nibName: nil, bundle: nil)
        title = filterInBar ? "Activity" : "Wallet and Purchases"
        hidesBottomBarWhenPushed = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        MinuteClock.shared.follow(self) // the ages and day titles stay alive (`timeDidTick`)
        navigationItem.largeTitleDisplayMode = .never
        var config = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
        config.headerMode = .supplementary
        config.footerMode = .supplementary
        collectionView = UICollectionView(
            frame: view.bounds, collectionViewLayout: UICollectionViewCompositionalLayout.list(using: config)
        )
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.prefersSoftTopEdge()
        collectionView.delegate = self
        view.addSubview(collectionView)
        configureDataSource()
        if filterInBar {
            navigationItem.largeTitleDisplayMode = .always
            // Collapsed into the bar, the title stays leading (`.browser`),
            // as the Stakes screen's.
            navigationItem.style = .browser
            let control = makeFilterControl()
            control.accessibilityLabel = "Activity"
            // The control is its own capsule: no bubble in a bubble.
            navigationItem.rightBarButtonItem = BarItems.container(
                id: "wallet.history.filter", view: control, ownBackground: true
            )
        }
        if !openOnStoredPage() { reload() }
    }

    // MARK: Loading

    /// Shows `next`: its listing as left, or its first page.
    private func show(_ next: Filter) {
        listings[filter] = Listing(transactions: transactions, nextPageToken: nextPageToken, phase: phase)
        pageLoad?.cancel()
        pageLoad = nil
        filter = next
        guard let kept = listings[next], kept.phase == .loaded else {
            // ⚠️ CACHE FIRST (#1776): the filter's stored first page, or the
            // All listing narrowed to its currency, before the network says.
            if !openOnStoredPage() { reload() }
            return
        }
        transactions = kept.transactions
        nextPageToken = kept.nextPageToken
        phase = kept.phase
        applySnapshot()
    }

    private func reload() {
        pageLoad?.cancel()
        transactions = []
        nextPageToken = nil
        phase = .loading
        applySnapshot()
        loadPage(after: nil)
    }

    /// Opens the filter on what is already known (#1776) — its stored first
    /// page, else, for Likes or Gems, the All listing's rows in that currency
    /// — and revalidates its first page in place. False when nothing is known.
    private func openOnStoredPage() -> Bool {
        var known = deviceCache?.firstPage(filter.storedName)
        if known == nil || known?.transactions.isEmpty == true, let currency = filter.currency,
           let all = listings[.all], all.phase == .loaded {
            known = WalletTransactionPage(transactions: all.transactions.filter { $0.currency == currency }, nextPageToken: nil)
        }
        guard let known, !known.transactions.isEmpty else { return false }
        transactions = known.transactions
        nextPageToken = known.nextPageToken
        phase = .loaded
        applySnapshot()
        loadPage(after: nil, replacing: true)
        return true
    }

    /// `replacing`: a revalidation of the first page shown — its answer
    /// replaces the rows, and a failure keeps them.
    private func loadPage(after token: String?, replacing: Bool = false) {
        let asked = filter
        let writer = token == nil ? deviceCache?.viewer : nil
        pageLoad = Task { [weak self] in
            guard let self else { return }
            do {
                let page = try await wallet.transactions(currency: asked.currency, after: token)
                guard !Task.isCancelled, asked == filter else { return }
                if token == nil { deviceCache?.storeFirstPage(page, of: asked.storedName, as: writer) }
                if replacing {
                    transactions = page.transactions
                } else {
                    // A movement can sit on both sides of a page boundary.
                    let known = Set(transactions.map(\.id))
                    transactions += page.transactions.filter { !known.contains($0.id) }
                }
                nextPageToken = page.nextPageToken
                phase = .loaded
            } catch {
                guard !Task.isCancelled, asked == filter else { return }
                failure = NetworkFailure.of(error)
                // A later page that fails keeps the rows shown.
                if transactions.isEmpty { phase = .failed }
            }
            pageLoad = nil
            applySnapshot()
        }
    }

    private func loadMoreIfNeeded() {
        guard pageLoad == nil, phase == .loaded, let token = nextPageToken else { return }
        loadPage(after: token)
        applySnapshot()
    }

    // MARK: List

    private func configureDataSource() {
        let filterRegistration = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { [weak self] cell, _, _ in
            guard let self else { return }
            let control = makeFilterControl()
            control.translatesAutoresizingMaskIntoConstraints = false
            cell.contentView.subviews.forEach { $0.removeFromSuperview() }
            cell.contentView.addSubview(control)
            NSLayoutConstraint.activate([
                control.leadingAnchor.constraint(equalTo: cell.contentView.layoutMarginsGuide.leadingAnchor),
                control.trailingAnchor.constraint(equalTo: cell.contentView.layoutMarginsGuide.trailingAnchor),
                control.topAnchor.constraint(equalTo: cell.contentView.layoutMarginsGuide.topAnchor),
                control.bottomAnchor.constraint(equalTo: cell.contentView.layoutMarginsGuide.bottomAnchor),
            ])
            cell.backgroundConfiguration = .clear()
        }
        let rowRegistration = UICollectionView.CellRegistration<UICollectionViewListCell, WalletTransaction> { cell, _, transaction in
            var content = UIListContentConfiguration.subtitleCell()
            content.text = Self.title(for: transaction)
            content.secondaryText = Self.subtitle(for: transaction)
            content.secondaryTextProperties.color = .secondaryLabel
            // VoiceOver hears the age whole ("5 minutes ago"), not "5m" (#3028).
            cell.accessibilityLabel = [Self.title(for: transaction), Self.spokenSubtitle(for: transaction)]
                .joined(separator: ", ")
            content.image = UIImage.symbol(named: Self.symbol(for: transaction.kind))
            content.imageProperties.tintColor = .secondaryLabel
            cell.contentConfiguration = content
            let amount = UILabel()
            amount.attributedText = Self.amount(for: transaction)
            amount.adjustsFontForContentSizeCategory = true
            cell.accessories = [.customView(configuration: .init(customView: amount, placement: .trailing()))]
        }
        let boneRegistration = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { cell, _, _ in
            cell.contentConfiguration = Self.boneRow(thumbnail: false)
        }
        // A first load is the list's bones; a next page, the kit's paging
        // footer (#1769) — never a "Loading…" line.
        let pagingRegistration = UICollectionView.CellRegistration<PagingFooterCell, Item> { cell, _, _ in
            cell.footer.loadingAccessibilityLabel = "Loading more history"
            cell.configure(.loading)
        }
        let messageRegistration = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { [weak self] cell, _, item in
            var content = UIListContentConfiguration.cell()
            content.textProperties.color = .secondaryLabel
            switch item {
            case .loading, .loadingMore, .bone: break
            case .failed:
                content.text = FailureCopy.row(for: self?.failure, fallback: "Couldn't load your wallet's history. Tap to try again.")
            case .takingLonger:
                content.text = TakingLongerCopy.row
            case .empty: content.text = "Nothing here yet. Claims, stakes and gifts show up here."
            case .filter, .transaction: break
            }
            cell.contentConfiguration = content
        }
        dataSource = UICollectionViewDiffableDataSource<Section, Item>(collectionView: collectionView) { collectionView, indexPath, item in
            switch item {
            case .filter:
                collectionView.dequeueConfiguredReusableCell(using: filterRegistration, for: indexPath, item: item)
            case .bone, .loading:
                collectionView.dequeueConfiguredReusableCell(using: boneRegistration, for: indexPath, item: item)
            case .loadingMore:
                collectionView.dequeueConfiguredReusableCell(using: pagingRegistration, for: indexPath, item: item)
            case .transaction(let transaction):
                collectionView.dequeueConfiguredReusableCell(using: rowRegistration, for: indexPath, item: transaction)
            default:
                collectionView.dequeueConfiguredReusableCell(using: messageRegistration, for: indexPath, item: item)
            }
        }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] view, _, indexPath in
            var content = UIListContentConfiguration.header()
            if case .day(let day)? = self?.dataSource.sectionIdentifier(for: indexPath.section) {
                content.text = Self.dayTitle(for: day)
            } else if self?.dataSource.sectionIdentifier(for: indexPath.section) == .undated {
                content.text = "Earlier"
            }
            view.contentConfiguration = content
        }
        let footer = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter
        ) { [weak self] view, _, indexPath in
            var content = UIListContentConfiguration.footer()
            // Under the last section only.
            let isLast = indexPath.section == (self?.dataSource.snapshot().numberOfSections ?? 0) - 1
            let isFilter = self?.dataSource.sectionIdentifier(for: indexPath.section) == .filter
            content.text = isLast && !isFilter
                ? "Nothing in the app is sold for real money: likes are claimed and staked, crowns are earned."
                : nil
            view.contentConfiguration = content
        }
        dataSource.supplementaryViewProvider = { collectionView, kind, indexPath in
            kind == UICollectionView.elementKindSectionHeader
                ? collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
                : collectionView.dequeueConfiguredReusableSupplementary(using: footer, for: indexPath)
        }
    }

    /// All | Likes | Gems, on `filter`.
    private func makeFilterControl() -> UISegmentedControl {
        let control = UISegmentedControl(items: Filter.allCases.map(\.title))
        control.selectedSegmentIndex = filter.rawValue
        control.addAction(UIAction { [weak self] action in
            guard let self, let control = action.sender as? UISegmentedControl,
                  let next = Filter(rawValue: control.selectedSegmentIndex), next != filter else { return }
            show(next)
        }, for: .valueChanged)
        return control
    }

    private func applySnapshot() {
        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        if !filterInBar {
            snapshot.appendSections([.filter])
            snapshot.appendItems([.filter], toSection: .filter)
        }
        switch phase {
        case .loading:
            // Bones in a list's card, not a "Loading…" line (#1494) — on the
            // kit's timing (#1770): nothing for its delay, "taking longer"
            // past 10 s.
            switch loadingGate.loading() {
            case .bones:
                snapshot.appendSections([.status])
                snapshot.appendItems((0..<Self.boneRows).map(Item.bone), toSection: .status)
            case .takingLonger:
                snapshot.appendSections([.status])
                snapshot.appendItems([.takingLonger], toSection: .status)
            case .nothing: break
            }
        case .failed:
            snapshot.appendSections([.status])
            snapshot.appendItems([.failed], toSection: .status)
        case .loaded where transactions.isEmpty:
            snapshot.appendSections([.status])
            snapshot.appendItems([.empty], toSection: .status)
        case .loaded:
            for group in Self.days(of: transactions) {
                let section: Section = group.day.map(Section.day) ?? .undated
                snapshot.appendSections([section])
                snapshot.appendItems(group.rows.map(Item.transaction), toSection: section)
            }
            if pageLoad != nil {
                snapshot.appendSections([.status])
                snapshot.appendItems([.loadingMore], toSection: .status)
            }
        }
        guard phase != .loading else { return dataSource.apply(snapshot, animatingDifferences: false) }
        // The answer waits out the bones' minimum (#1770).
        loadingGate.landed { [weak self] in self?.dataSource.apply(snapshot, animatingDifferences: false) }
    }

    /// The history's loading on the kit's timing (#1770). Injectable so a
    /// test steps it.
    var skeletonClock: LoadingClock = .system
    private lazy var loadingGate: ListSkeletonGate = {
        let gate = ListSkeletonGate(clock: skeletonClock)
        gate.onChange = { [weak self] in self?.applySnapshot() }
        return gate
    }()

    /// The movements by day of the viewer's calendar, newest day first, in
    /// the server's order within a day; the undated ones last.
    nonisolated static func days(
        of transactions: [WalletTransaction], calendar: Calendar = .current
    ) -> [(day: Date?, rows: [WalletTransaction])] {
        var groups: [(day: Date?, rows: [WalletTransaction])] = []
        var undated: [WalletTransaction] = []
        for transaction in transactions {
            guard let date = transaction.createdAt else {
                undated.append(transaction)
                continue
            }
            let day = calendar.startOfDay(for: date)
            if let last = groups.indices.last, groups[last].day == day {
                groups[last].rows.append(transaction)
            } else if let index = groups.firstIndex(where: { $0.day == day }) {
                groups[index].rows.append(transaction)
            } else {
                groups.append((day, [transaction]))
            }
        }
        if !undated.isEmpty { groups.append((nil, undated)) }
        return groups
    }

    /// The section's day: the `day` role ("Today", "Monday", "18 December").
    nonisolated static func dayTitle(for day: Date, now: Date = Date(), in context: TimeContext = .current) -> String {
        TimeText.string(day, as: .day, now: now, in: context)
    }

    // MARK: Wording

    static func title(for transaction: WalletTransaction) -> String {
        switch transaction.kind {
        case .claim: "Hourly claim"
        case .starterGift: "Starter gift"
        case .welcomeGift: "Welcome gift"
        case .stake: "Stake"
        case .stakePack: "×100 stake pack"
        case .countryUnlock: transaction.reference.map { "Country unlocked · \($0)" } ?? "Country unlocked"
        case .countryVisa: transaction.reference.map { "Country visa · \($0)" } ?? "Country visa"
        case .appIcon: "App icon"
        case .theme: "Theme"
        case .profileSlot: "Profile slot"
        case .handleChange: "Handle change"
        case .avatarFrame: "Avatar frame"
        case .animatedBanner: "Animated banner"
        case .cardStyle: "Card style"
        case .animatedAvatar: "Animated avatar"
        case .other: transaction.delta >= 0 ? "Credit" : "Spend"
        }
    }

    /// The second line as VoiceOver says it: "5 minutes ago, Balance 120".
    static func spokenSubtitle(for transaction: WalletTransaction, now: Date = Date()) -> String {
        let when = transaction.createdAt.map { TimeText.spoken($0, as: .age, now: now) }
        return [when, "Balance \(transaction.balanceAfter.formatted())"].compactMap { $0 }.joined(separator: ", ")
    }

    static func subtitle(for transaction: WalletTransaction, now: Date = Date()) -> String {
        let when = transaction.createdAt.map { TimeText.string($0, as: .age, now: now) }
        let balance = "Balance \(transaction.balanceAfter.formatted())"
        return [when, balance].compactMap { $0 }.joined(separator: " · ")
    }

    /// The row's glyph: the owner's (#2958), the outline of a list row's icon.
    static func symbol(for kind: WalletTransaction.Kind) -> String {
        switch kind {
        case .claim: AppSymbol.activity.rawValue
        case .starterGift, .welcomeGift: AppSymbol.gift.rawValue
        // Likes placed on a post, going out (#1494, the owner 2026-10-21):
        // not the heart, which reads as a like given.
        case .stake: AppSymbol.linkExternal.rawValue
        case .stakePack: AppSymbol.bolt.rawValue
        case .countryUnlock: AppSymbol.globe.rawValue
        case .countryVisa: AppSymbol.airplane.rawValue
        case .appIcon: AppSymbol.appBadge.rawValue
        case .theme: AppSymbol.paintPalette.rawValue
        case .profileSlot: AppSymbol.signup.rawValue
        case .handleChange: AppSymbol.atSign.rawValue
        // The dashed ring's fill is the ring with its inset disc, the
        // system's `circle.dashed.inset.filled`: it tells a frame from Other.
        case .avatarFrame: AppSymbol.circleDashed.name(role: .mark)
        case .animatedBanner: AppSymbol.videoPlay.rawValue
        case .cardStyle: AppSymbol.account.rawValue
        case .animatedAvatar: AppSymbol.profileCheck.rawValue
        case .other: AppSymbol.circleDashed.rawValue
        }
    }

    /// "+25 ♥" in green, "−3 ♥" in the label's colour; gems wear the gem.
    static func amount(for transaction: WalletTransaction) -> NSAttributedString {
        let font = UIFont.scaledMonospacedDigitSystemFont(ofSize: 15, weight: .semibold, relativeTo: .subheadline)
        let sign = transaction.delta >= 0 ? "+" : "−"
        let color: UIColor = transaction.delta >= 0 ? .systemGreen : .label
        let text = NSMutableAttributedString(string: "\(sign)\(abs(transaction.delta).formatted()) ", attributes: [
            .font: font, .foregroundColor: color,
        ])
        let glyph = transaction.currency == .gems ? GemSymbol.glyphImage() : LikesSymbol.glyphImage()
        if let glyph {
            let attachment = NSTextAttachment(image: glyph)
            text.append(NSAttributedString(attachment: attachment))
        }
        return text
    }
}

extension WalletHistoryViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        // The last rows on screen: the next page.
        guard case .transaction(let transaction)? = dataSource.itemIdentifier(for: indexPath),
              let index = transactions.firstIndex(of: transaction) else { return }
        if index >= transactions.count - 5 { loadMoreIfNeeded() }
    }

    func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool {
        [.failed, .takingLonger].contains(dataSource.itemIdentifier(for: indexPath))
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        switch dataSource.itemIdentifier(for: indexPath) {
        case .failed: reload()
        case .takingLonger:
            loadingGate.retry()
            reload()
        default: break
        }
    }
}

extension WalletHistoryViewController {
    /// A movement's row while the history loads (#1494, #1769): the row
    /// redacted — its symbol (or, a stake row, its thumbnail), its two lines
    /// and its amount — through DesignSystem's one row skeleton.
    /// A clear picture of a stake's thumbnail size, made once: a symbol
    /// keeps its font's size, and the bone takes the image's frame.
    private static let thumbnailPlaceholder = UIGraphicsImageRenderer(
        size: CGSize(width: WalletSheetMetrics.thumbnail, height: WalletSheetMetrics.thumbnail)
    ).image { _ in }

    static func boneRow(thumbnail: Bool) -> SkeletonRowConfiguration {
        var content = UIListContentConfiguration.subtitleCell()
        content.text = "Claimed your likes"
        content.secondaryText = "Today at 09:41"
        if thumbnail {
            let side = WalletSheetMetrics.thumbnail
            content.image = thumbnailPlaceholder
            content.imageProperties.maximumSize = CGSize(width: side, height: side)
            content.imageProperties.reservedLayoutSize = CGSize(width: side, height: side)
            content.imageProperties.cornerRadius = WalletSheetMetrics.thumbnailCorner
        } else {
            content.image = AppSymbol.circle.image(role: .mark)
        }
        return SkeletonRowConfiguration(redacting: content, trailingBoneWidth: 44)
    }
}

// MARK: - How it is left (#1144)

extension WalletHistoryViewController: StackScreen {
    var leaving: ScreenLeaving { .nativeBack }
}

/// The rows' ages and the days' titles stay alive (#3028): on the minute
/// clock's tick the visible rows are drawn again and the visible headers
/// named again — "now" turns into "1m", "Today" into "Yesterday" at midnight.
extension WalletHistoryViewController: TimeTicking {
    func timeDidTick(now: Date) {
        guard isViewLoaded, let collectionView, let dataSource else { return }
        // The visible rows' registrations run again: no reload, no new cell.
        let rows = collectionView.indexPathsForVisibleItems.compactMap { dataSource.itemIdentifier(for: $0) }
            .filter { if case .transaction = $0 { true } else { false } }
        if view.window != nil, !rows.isEmpty {
            var snapshot = dataSource.snapshot()
            snapshot.reconfigureItems(rows)
            dataSource.apply(snapshot, animatingDifferences: false)
        }
        let kind = UICollectionView.elementKindSectionHeader
        for indexPath in collectionView.indexPathsForVisibleSupplementaryElements(ofKind: kind) {
            guard case .day(let day)? = dataSource.sectionIdentifier(for: indexPath.section),
                  let header = collectionView.supplementaryView(forElementKind: kind, at: indexPath) as? UICollectionViewListCell,
                  var content = header.contentConfiguration as? UIListContentConfiguration else { continue }
            let title = Self.dayTitle(for: day, now: now)
            guard content.text != title else { continue }
            content.text = title
            header.contentConfiguration = content
        }
    }
}
