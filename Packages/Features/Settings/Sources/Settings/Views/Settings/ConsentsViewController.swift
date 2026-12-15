import CoreNetworking
import DesignSystem
import ProfileData
import UIKit

/// Settings → Ads and Data (#395, backend #653): the consents on the account,
/// each with when it last changed, and what is still to come.
///
/// Marketing and analytics are switches, applied at once, withdrawn as easily
/// as given (GDPR Art. 7(3)), one change at a time (`ConsentsViewModel`).
/// Processing the account's data is what the
/// service runs on, so it isn't a switch: the way to withdraw it is to delete
/// the account, and the row says so.
package final class ConsentsViewController: UIViewController {
    private enum Section: Hashable {
        case consents, required, comingSoon
    }

    private enum Item: Hashable {
        case marketing, analytics
        case dataProcessing
        case loading, failed
        /// Past 10 s (#1770): a row a tap retries.
        case takingLonger
        case planned(String)
    }

    package static let planned = ["Personalised ads", "Why you see an ad"]

    private let viewModel: ConsentsViewModel
    private let makeDeleteAccount: (() -> UIViewController?)?
    /// One switch per consent, kept across redraws: a save in flight
    /// disables it and a failed one flips it back, on the switch the viewer
    /// touched rather than on a fresh one swapped in mid-animation.
    private lazy var marketingSwitch = makeSwitch(for: .marketing)
    private lazy var analyticsSwitch = makeSwitch(for: .analytics)
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, Item>!

    package init(
        manager: any AccountConsentManaging, makeDeleteAccount: (() -> UIViewController?)? = nil,
        settingsCache: SettingsLocalCache? = nil
    ) {
        self.viewModel = ConsentsViewModel(manager: manager, deviceCache: settingsCache)
        self.makeDeleteAccount = makeDeleteAccount
        super.init(nibName: nil, bundle: nil)
        title = SettingsSection.adsAndData.title
        hidesBottomBarWhenPushed = true
    }

    @available(*, unavailable)
    package required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    package override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        var config = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
        config.headerMode = .supplementary
        config.footerMode = .supplementary
        collectionView = UICollectionView(frame: view.bounds, collectionViewLayout: UICollectionViewCompositionalLayout.list(using: config))
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.prefersSoftTopEdge()
        collectionView.delegate = self
        view.addSubview(collectionView)
        configureDataSource()
        viewModel.onChange = { [weak self] in
            self?.applySnapshot()
            self?.syncSwitches()
        }
        applySnapshot()
        load()
    }

    // MARK: - Copy

    private static func header(_ section: Section) -> String? {
        switch section {
        case .consents: "Your Consents"
        case .required: nil
        case .comingSoon: "Coming Soon"
        }
    }

    private static func footer(_ section: Section) -> String? {
        switch section {
        case .consents: "Change these at any time; each change is recorded with its date. They apply to every profile on your account."
        case .required: "Needed to run your account. To withdraw it, delete your account."
        case .comingSoon: "These arrive with ads in the app."
        }
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()

    /// "Given on 4 Oct 2026", "Withdrawn on 4 Oct 2026", "Not given".
    package static func statusText(_ consent: AccountConsents.Consent) -> String {
        guard let changedAt = consent.changedAt else { return consent.isGiven ? "Given" : "Not given" }
        return "\(consent.isGiven ? "Given" : "Withdrawn") on \(dateFormatter.string(from: changedAt))"
    }

    // MARK: - Data

    private func load() {
        Task { [weak self] in await self?.viewModel.load() }
    }

    /// The model rolls the consent back on failure; the redraw it triggers
    /// flips the switch back.
    private func set(_ consent: ConsentsViewModel.Consent, to isGiven: Bool) {
        Task { [weak self] in
            guard let self else { return }
            switch await viewModel.set(consent, to: isGiven) {
            case .saved:
                Haptics.play(.tick)
            case .ignored:
                // A switch flipped in the instant before it was disabled.
                syncSwitches()
            case .failed:
                let alert = UIAlertController(title: nil, message: "Couldn't save that change. Try again.", preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                present(alert, animated: true)
            }
        }
    }

    // MARK: - List

    private func configureDataSource() {
        let registration = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { [weak self] cell, _, item in
            self?.configure(cell, for: item)
        }
        dataSource = UICollectionViewDiffableDataSource<Section, Item>(collectionView: collectionView) { collectionView, indexPath, item in
            collectionView.dequeueConfiguredReusableCell(using: registration, for: indexPath, item: item)
        }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] view, _, indexPath in
            var content = UIListContentConfiguration.header()
            content.text = self?.dataSource.sectionIdentifier(for: indexPath.section).flatMap(Self.header)
            view.contentConfiguration = content
        }
        let footer = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter
        ) { [weak self] view, _, indexPath in
            var content = UIListContentConfiguration.footer()
            content.text = self?.dataSource.sectionIdentifier(for: indexPath.section).flatMap(Self.footer)
            view.contentConfiguration = content
        }
        dataSource.supplementaryViewProvider = { collectionView, kind, indexPath in
            kind == UICollectionView.elementKindSectionHeader
                ? collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
                : collectionView.dequeueConfiguredReusableSupplementary(using: footer, for: indexPath)
        }
    }

    private func applySnapshot() {
        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        snapshot.appendSections([.consents])
        switch viewModel.phase {
        case .loaded:
            snapshot.appendItems([.marketing, .analytics], toSection: .consents)
            snapshot.appendSections([.required])
            snapshot.appendItems([.dataProcessing], toSection: .required)
        case .loading:
            // The kit's timing (#1770): nothing for its delay, the bones,
            // "taking longer" past 10 s.
            switch loadingGate.loading() {
            case .bones: snapshot.appendItems([.loading], toSection: .consents)
            case .takingLonger: snapshot.appendItems([.takingLonger], toSection: .consents)
            case .nothing: break
            }
        case .failed:
            snapshot.appendItems([.failed], toSection: .consents)
        }
        snapshot.appendSections([.comingSoon])
        snapshot.appendItems(Self.planned.map(Item.planned), toSection: .comingSoon)
        snapshot.reconfigureItems(snapshot.itemIdentifiers)
        if case .loading = viewModel.phase {
            dataSource.apply(snapshot, animatingDifferences: false)
        } else {
            // The answer waits out the bones' minimum (#1770).
            loadingGate.landed { [weak self] in self?.dataSource.apply(snapshot, animatingDifferences: false) }
        }
    }

    /// The consents' loading on the kit's timing (#1770). Injectable so a
    /// test steps it.
    package var skeletonClock: LoadingClock = .system
    private lazy var loadingGate: ListSkeletonGate = {
        let gate = ListSkeletonGate(clock: skeletonClock)
        gate.onChange = { [weak self] in self?.applySnapshot() }
        return gate
    }()

    private func configure(_ cell: UICollectionViewListCell, for item: Item) {
        cell.accessories = []
        switch item {
        case .marketing:
            let consent = viewModel.consents?.marketing ?? .init(isGiven: false)
            cell.contentConfiguration = Self.content("Marketing", detail: "Emails and offers about the app · \(Self.statusText(consent))", symbol: AppSymbol.envelope.rawValue)
            cell.accessories = accessories(marketingSwitch, for: .marketing)
        case .analytics:
            let consent = viewModel.consents?.analytics ?? .init(isGiven: false)
            cell.contentConfiguration = Self.content("Analytics", detail: "Usage statistics that help improve the app · \(Self.statusText(consent))", symbol: AppSymbol.chart.rawValue)
            cell.accessories = accessories(analyticsSwitch, for: .analytics)
        case .dataProcessing:
            let consent = viewModel.consents?.dataProcessing ?? .init(isGiven: true)
            cell.contentConfiguration = Self.content("Data Processing", detail: "To provide the service · \(Self.statusText(consent))", symbol: AppSymbol.server.rawValue)
            if makeDeleteAccount != nil { cell.accessories = [.disclosureIndicator()] }
        case .loading:
            cell.contentConfiguration = SkeletonRowConfiguration(sample: "A row of this list")
            cell.accessories = []
        case .failed:
            var content = UIListContentConfiguration.cell()
            // "You’re offline…" when that is why (#794).
            content.text = FailureCopy.row(
                for: viewModel.failure, fallback: "Couldn't load your consents. Tap to try again."
            )
            content.textProperties.color = .secondaryLabel
            cell.contentConfiguration = content
        case .takingLonger:
            var content = UIListContentConfiguration.cell()
            content.text = TakingLongerCopy.row
            content.textProperties.color = .secondaryLabel
            cell.contentConfiguration = content
        case .planned(let title):
            var content = UIListContentConfiguration.cell()
            content.text = title
            content.textProperties.color = .secondaryLabel
            cell.contentConfiguration = content
        }
    }

    private static func content(_ text: String, detail: String, symbol: String) -> UIListContentConfiguration {
        var content = UIListContentConfiguration.subtitleCell()
        content.text = text
        content.secondaryText = detail
        content.secondaryTextProperties.color = .secondaryLabel
        content.image = UIImage.symbol(named: symbol)
        content.imageProperties.tintColor = .label
        return content
    }

    /// A switch that applies at once.
    private func makeSwitch(for consent: ConsentsViewModel.Consent) -> UISwitch {
        let toggle = UISwitch()
        toggle.addAction(UIAction { [weak self, weak toggle] _ in
            guard let toggle else { return }
            self?.set(consent, to: toggle.isOn)
        }, for: .valueChanged)
        return toggle
    }

    /// The cell only says whether `toggle` can be touched, and shows the
    /// loader beside it while its change travels (#1775); its value is
    /// `syncSwitches`'s.
    private func accessories(_ toggle: UISwitch, for consent: ConsentsViewModel.Consent) -> [UICellAccessory] {
        let travels = viewModel.isSaving(consent)
        toggle.isEnabled = !travels
        let control = UICellAccessory.customView(configuration: .init(customView: toggle, placement: .trailing(displayed: .always)))
        return travels ? [.busy(), control] : [control]
    }

    /// Brings both switches up to date with the model — the change in flight,
    /// or the record, which is how a failed save flips one back.
    ///
    /// ⚠️ Called AFTER the snapshot is applied, never from the cell
    /// registration: a `setOn(_:animated:)` made inside a diffable apply
    /// lands without its animation, so the flip-back snapped.
    private func syncSwitches() {
        for (toggle, consent) in [(marketingSwitch, ConsentsViewModel.Consent.marketing), (analyticsSwitch, .analytics)] {
            let isOn = viewModel.isGiven(consent)
            if toggle.isOn != isOn { toggle.setOn(isOn, animated: toggle.window != nil) }
            toggle.isEnabled = !viewModel.isSaving(consent)
        }
    }
}

extension ConsentsViewController: UICollectionViewDelegate {
    package func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool {
        switch dataSource.itemIdentifier(for: indexPath) {
        case .failed, .takingLonger: true
        case .dataProcessing: makeDeleteAccount != nil
        default: false
        }
    }

    package func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        switch dataSource.itemIdentifier(for: indexPath) {
        case .failed:
            load()
        case .takingLonger:
            loadingGate.retry()
            load()
        case .dataProcessing:
            if let screen = makeDeleteAccount?() {
                navigationController?.pushViewController(screen, animated: true)
            }
        default:
            break
        }
    }
}

// MARK: - How it is left (#1144)

extension ConsentsViewController: StackScreen {
    package var leaving: ScreenLeaving { .nativeBack }
}
