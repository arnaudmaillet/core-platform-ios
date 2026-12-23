import CoreModels
import CoreNavigation
import DesignSystem
import ProfileData
import ProfileInterface
import SettingsInterface
import UIKit

/// Settings, pushed from the own profile's gear: the sections of
/// `SettingsCatalog` grouped by scope, then Switch Profile and Log Out.
///
/// ## Why the scope is on screen
///
/// One account owns several profiles. A toggle under "Profile · @maya" changes
/// only @maya; one under "Account" follows every profile. Saying so in the
/// section header and footer is the whole difference between a privacy
/// setting the viewer understands and one they believe applies to the profile
/// they switched to a minute ago. The profile header follows the switcher
/// through the app's `ViewerEvents`, whichever surface made the switch.
///
/// A section whose rows are not built yet pushes `SettingsComingSoonViewController`
/// (the factory returns nil for it), never a screen of controls that do nothing.
package final class SettingsViewController: UIViewController {
    private enum Section: Hashable {
        case scope(SettingsScope)
        /// Save Battery in Low Power Mode (#1808; "Follow Low Power Mode"
        /// until #1906), on its own right under App and Device: a switch that
        /// acts here, with no page behind it.
        case saveBattery
        case session
    }

    private enum Item: Hashable {
        case section(SettingsSection)
        case saveBattery
        case switchProfile
        case logOut
        case signIn
    }

    private let switching: (any ProfileSwitching)?
    private let switcher: (any ProfileSwitcherPresenting)?
    private let makeDestination: (SettingsSection) -> UIViewController?
    private let onLogout: () -> Void
    /// Set for a guest (guest mode): only what works without an account — the
    /// app-wide section — and "Log in or sign up" where Log Out would be.
    private let onSignIn: (() -> Void)?
    /// Whether there is a wallet to open (#3096): not while the economy is
    /// paused.
    private let showsWallet: Bool
    /// The app's viewer channel (#2376): a switch made anywhere re-reads the
    /// profile section. Nil (tests): none is heard.
    private let viewerEvents: ViewerEvents?
    /// The switch subscription, for this screen's lifetime.
    private var activeProfileSubscription: ViewerEventSubscription?

    /// "@handle" of the active profile once known; the header reads "Profile"
    /// until then rather than guessing.
    private var activeHandle: String?
    /// Offered only when the account has another profile to switch to.
    private var canSwitchProfile = false

    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, Item>!

    package init(
        switching: (any ProfileSwitching)?,
        switcher: (any ProfileSwitcherPresenting)?,
        makeDestination: @escaping (SettingsSection) -> UIViewController?,
        onLogout: @escaping () -> Void,
        onSignIn: (() -> Void)? = nil,
        showsWallet: Bool = true,
        viewerEvents: ViewerEvents? = nil
    ) {
        self.showsWallet = showsWallet
        self.viewerEvents = viewerEvents
        self.switching = switching
        self.switcher = switcher
        self.makeDestination = makeDestination
        self.onLogout = onLogout
        self.onSignIn = onSignIn
        super.init(nibName: nil, bundle: nil)
        // Settings is somewhere you go and come back from, not a fifth tab.
        // Declared here rather than at the push site so it holds wherever this
        // screen is pushed from.
        hidesBottomBarWhenPushed = true
    }

    @available(*, unavailable)
    package required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    package override func viewDidLoad() {
        super.viewDidLoad()
        title = "Settings"
        // ⚠️ LARGE, AND COLLAPSING INTO THE BAR ON SCROLL (#1906, the owner
        // 2026-10-29): UIKit's own large title, as the notifications drawer
        // wears "Notifications". It draws only because the Profile tab's stack
        // turns `prefersLargeTitles` on (`ProfileTabCoordinator`), the one tab
        // stack that does. Every screen this one pushes states `.never`
        // (`SettingsLargeTitleTests` guards it): left `.automatic`, it would
        // inherit this large title.
        navigationItem.largeTitleDisplayMode = .always
        configureCollectionView()
        configureDataSource()
        applySnapshot()
        // A guest's tab root joins the swipe between the tabs (#2842, 0018
        // Q5); pushed by a member's gear, the back swipe stays UIKit's.
        installTabSwitchSurface(holding: [collectionView])
        activeProfileSubscription = viewerEvents?.onActiveProfileChange { [weak self] _ in
            self?.loadProfileScope()
        }
        loadProfileScope()
    }

    // MARK: - Setup

    private func configureCollectionView() {
        var config = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
        config.headerMode = .supplementary
        config.footerMode = .supplementary
        let layout = UICollectionViewCompositionalLayout.list(using: config)

        collectionView = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        // UIKit's soft blur under the bar, like every Settings screen — see
        // `prefersSoftTopEdge`.
        collectionView.prefersSoftTopEdge()
        collectionView.delegate = self
        view.addSubview(collectionView)
    }

    private func configureDataSource() {
        let sectionRegistration = UICollectionView.CellRegistration<UICollectionViewListCell, SettingsSection> { cell, _, section in
            var content = UIListContentConfiguration.cell()
            content.text = section.title
            content.image = UIImage.symbol(named: section.symbolName)
            content.imageProperties.tintColor = .label
            cell.contentConfiguration = content
            cell.accessories = [.disclosureIndicator()]
        }
        let lowPowerModeRegistration = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { cell, _, _ in
            var content = UIListContentConfiguration.cell()
            content.text = Self.saveBatteryTitle
            content.image = AppSymbol.battery.image()
            content.imageProperties.tintColor = .label
            cell.contentConfiguration = content
            let toggle = UISwitch()
            toggle.isOn = LowPowerMode.isFollowed
            toggle.accessibilityLabel = Self.saveBatteryTitle
            toggle.addAction(UIAction { action in
                guard let toggle = action.sender as? UISwitch else { return }
                LowPowerMode.isFollowed = toggle.isOn
            }, for: .valueChanged)
            cell.accessories = [.customView(configuration: .init(customView: toggle, placement: .trailing(displayed: .always)))]
        }
        let switchRegistration = UICollectionView.CellRegistration<SettingsMenuButtonCell, Item> { [weak self] cell, _, _ in
            cell.configure(title: "Switch Profile", enabled: self?.switcher != nil) { [weak self] source in
                self?.presentSwitcher(from: source)
            }
        }
        let logOutRegistration = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { cell, _, _ in
            var content = UIListContentConfiguration.cell()
            content.text = "Log Out"
            content.textProperties.color = .systemRed
            cell.contentConfiguration = content
            cell.accessories = []
        }
        let signInRegistration = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { cell, _, _ in
            var content = UIListContentConfiguration.cell()
            content.text = "Log in or sign up"
            content.textProperties.color = .tintColor
            cell.contentConfiguration = content
            cell.accessories = []
        }

        dataSource = UICollectionViewDiffableDataSource<Section, Item>(collectionView: collectionView) { collectionView, indexPath, item in
            switch item {
            case .section(let section):
                collectionView.dequeueConfiguredReusableCell(using: sectionRegistration, for: indexPath, item: section)
            case .saveBattery:
                collectionView.dequeueConfiguredReusableCell(using: lowPowerModeRegistration, for: indexPath, item: item)
            case .switchProfile:
                collectionView.dequeueConfiguredReusableCell(using: switchRegistration, for: indexPath, item: item)
            case .logOut:
                collectionView.dequeueConfiguredReusableCell(using: logOutRegistration, for: indexPath, item: item)
            case .signIn:
                collectionView.dequeueConfiguredReusableCell(using: signInRegistration, for: indexPath, item: item)
            }
        }

        let headerRegistration = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] header, _, indexPath in
            var content = UIListContentConfiguration.header()
            content.text = self?.headerText(at: indexPath.section)
            header.contentConfiguration = content
        }
        let footerRegistration = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter
        ) { [weak self] footer, _, indexPath in
            var content = UIListContentConfiguration.footer()
            content.text = self?.footerText(at: indexPath.section)
            footer.contentConfiguration = content
        }
        dataSource.supplementaryViewProvider = { collectionView, kind, indexPath in
            kind == UICollectionView.elementKindSectionHeader
                ? collectionView.dequeueConfiguredReusableSupplementary(using: headerRegistration, for: indexPath)
                : collectionView.dequeueConfiguredReusableSupplementary(using: footerRegistration, for: indexPath)
        }
    }

    // MARK: - Snapshot

    private func applySnapshot() {
        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        let scopes = Self.scopes(isGuest: onSignIn != nil)
        for scope in scopes {
            snapshot.appendSections([.scope(scope)])
            let sections = SettingsSection.sections(in: scope, showsWallet: showsWallet)
            snapshot.appendItems(sections.map(Item.section), toSection: .scope(scope))
            if scope == .device {
                snapshot.appendSections([.saveBattery])
                snapshot.appendItems([.saveBattery], toSection: .saveBattery)
            }
        }
        snapshot.appendSections([.session])
        if onSignIn != nil {
            snapshot.appendItems([.signIn], toSection: .session)
        } else {
            if canSwitchProfile {
                snapshot.appendItems([.switchProfile], toSection: .session)
            }
            snapshot.appendItems([.logOut], toSection: .session)
        }
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    private func headerText(at index: Int) -> String? {
        guard case .scope(let scope) = dataSource.sectionIdentifier(for: index) else { return nil }
        return Self.headerText(for: scope, activeHandle: activeHandle)
    }

    private func footerText(at index: Int) -> String? {
        if dataSource.sectionIdentifier(for: index) == .saveBattery { return Self.saveBatteryFooter }
        guard case .scope(let scope) = dataSource.sectionIdentifier(for: index) else { return nil }
        return Self.footerText(for: scope, activeHandle: activeHandle, isGuest: onSignIn != nil)
    }

    package static let saveBatteryTitle = "Save Battery in Low Power Mode"
    package static let saveBatteryFooter = "While your iPhone is in Low Power Mode, emojis stay still, Reduce Motion is on, videos in grids and previews don't play on their own and a photograph's song is off. A post you open full screen still plays. Your own settings come back when Low Power Mode ends."

    /// What Settings shows. A guest has no account and no profile, so only
    /// what works without one: this device's settings, and help and the
    /// legal pages (#469 on top of the guest mode, #472).
    package static func scopes(isGuest: Bool) -> [SettingsScope] {
        isGuest ? [.device, .support] : SettingsScope.allCases
    }

    /// The scope as the viewer reads it. Static and pure so the wording is
    /// pinned by tests rather than by a screenshot.
    package static func headerText(for scope: SettingsScope, activeHandle: String?) -> String {
        switch scope {
        case .account: "Account-Wide"
        case .profile: activeHandle.map { "Profile · \($0)" } ?? "Profile"
        case .device: "App and Device"
        case .support: "Support and Legal"
        }
    }

    /// `isGuest`: a guest has no profile, so the device footer can't speak of
    /// "the active profile" to them.
    package static func footerText(for scope: SettingsScope, activeHandle: String?, isGuest: Bool = false) -> String? {
        switch scope {
        case .account:
            "Applies to every profile on this account."
        case .profile:
            activeHandle.map { "Applies to \($0) only. Switch profile to change another profile's settings." }
                ?? "Applies to the active profile only."
        case .device:
            isGuest ? "Applies to this iPhone." : "Applies to this iPhone, whichever profile is active."
        case .support:
            nil
        }
    }

    // MARK: - Profile scope

    private func loadProfileScope() {
        guard let switching else { return }
        Task { [weak self] in
            let profiles = (try? await switching.accountProfiles()) ?? []
            let activeID = await switching.activeProfileID()
            await self?.switcher?.reload()
            self?.didLoadProfileScope(profiles: profiles, activeID: activeID)
        }
    }

    private func didLoadProfileScope(profiles: [AccountProfile], activeID: ProfileID?) {
        let active = profiles.first { $0.id == activeID } ?? profiles.first
        activeHandle = active.map { "@\($0.handle)" }
        canSwitchProfile = switcher != nil && profiles.count > 1
        applySnapshot()
        // The headers carry the handle; a snapshot with unchanged items does
        // not re-run their registrations.
        var snapshot = dataSource.snapshot()
        snapshot.reloadSections(snapshot.sectionIdentifiers)
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    /// The app's one switcher (#2034), from the row. Switch-only: creating a
    /// profile belongs to the profile screen.
    private func presentSwitcher(from source: UIView) {
        switcher?.present(from: .view(source), over: self, includesAddProfile: false, onSwitch: {}, onAddProfile: {})
    }

    // MARK: - Actions

    package func open(_ section: SettingsSection, animated: Bool = true) {
        let destination = makeDestination(section) ?? SettingsComingSoonViewController(section: section)
        // A page that points at other sections opens them through here.
        (destination as? SettingsSectionLinking)?.openSection = { [weak self] section in self?.open(section) }
        navigationController?.pushViewController(destination, animated: animated)
    }

    private func confirmLogout() {
        let sheet = UIAlertController(
            title: "Are you sure you want to log out?",
            message: nil,
            preferredStyle: .actionSheet
        )
        sheet.addAction(UIAlertAction(title: "Log Out", style: .destructive) { [weak self] _ in
            self?.onLogout()
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        // iPad presents an action sheet as a popover, which needs a source.
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = view
            popover.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.maxY - 60, width: 0, height: 0)
            popover.permittedArrowDirections = []
        }
        present(sheet, animated: true)
    }
}

// MARK: - Selection

extension SettingsViewController: UICollectionViewDelegate {
    /// ⚠️ The Switch Profile row must not highlight. A highlightable cell
    /// claims the touch for selection and its button never sees the tap.
    /// Low Power Mode neither: its switch is the whole row.
    package func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool {
        let item = dataSource.itemIdentifier(for: indexPath)
        return item != .switchProfile && item != .saveBattery
    }

    package func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        switch dataSource.itemIdentifier(for: indexPath) {
        case .section(let section):
            open(section)
        case .logOut:
            confirmLogout()
        case .signIn:
            onSignIn?()
        case .switchProfile, .saveBattery, nil:
            // The row's own button opens the menu; selection never reaches here.
            break
        }
    }
}

// MARK: - Menu button cell

/// A list row whose whole surface is a `UIButton` that opens the switcher.
///
/// The button fills the content view rather than riding as an accessory: an
/// accessory button gets no touches unless wrapped in a sized host.
private final class SettingsMenuButtonCell: UICollectionViewListCell {
    private let button = UIButton(type: .system)

    package override init(frame: CGRect) {
        super.init(frame: frame)
        button.contentHorizontalAlignment = .leading
        button.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.onTap?(self.button)
        }, for: .primaryActionTriggered)
        button.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(button)
        let margins = contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            button.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            button.topAnchor.constraint(equalTo: contentView.topAnchor),
            button.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            contentView.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        ])
    }

    @available(*, unavailable)
    package required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private var onTap: ((UIView) -> Void)?

    package func configure(title: String, enabled: Bool, onTap: @escaping (UIView) -> Void) {
        self.onTap = onTap
        var configuration = UIButton.Configuration.plain()
        configuration.title = title
        configuration.contentInsets = .zero
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.appFont(forTextStyle: .body)
            return attributes
        }
        button.configuration = configuration
        button.isEnabled = enabled
    }
}

// MARK: - How it is left (#1144)

extension SettingsViewController: StackScreen {
    package var leaving: ScreenLeaving { .nativeBack }
}

// MARK: - Its swipes (#2842, design doc 0018)

/// Nothing of its own: pushed, the container's back answers (F1 and the
/// full-surface pop); a guest's tab root, the shell's switch to the map
/// (0018 Q5). The list scrolls natively, and a row's switch keeps its drag.
extension SettingsViewController: SwipeDeclaring {
    package func swipeTable(at origin: CGPoint) -> SwipeTable { SwipeTable() }
}

extension SettingsViewController: SettingsSectionOpening {
    package func openSection(named name: String) -> Bool {
        guard let section = SettingsSection(rawValue: name), showsWallet || section != .wallet else { return false }
        open(section)
        return true
    }
}
