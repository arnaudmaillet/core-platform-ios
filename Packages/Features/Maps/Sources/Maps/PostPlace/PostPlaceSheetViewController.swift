import CoreModels
import DesignSystem
import UIKit

/// Where a post shows on the map (#3102): the map with the post's face on
/// it, and the five levels, each saying what it gives.
///
/// ```
///          On the map              (✕)
///   ┌──────────────────────────────┐
///   │        the map, live         │
///   └──────────────────────────────┘
///   Around the neighbourhood     ✓
///   Around Bercy
///   Exact place
///   Skatepark de Bercy
///   City · Country · Not on the map
///
///   Change place…
///   Marks where the post was made, not where you are.
/// ```
///
/// A choice applies at once: the row behind reads it, and closing the sheet
/// keeps it. A level the author's profile or age refuses stays in the list,
/// off, with the reason (`PostPlaceRules.cap`); one the server can't hold is
/// absent.
final class PostPlaceSheetViewController: UIViewController {
    private enum Section: Hashable { case levels, wait, place }

    private enum Item: Hashable {
        case level(PostPlacePrecision)
        /// "Show it after I leave" (#3104).
        case wait
        case changePlace
        /// Settings → Location Sharing, when it is what refuses a level.
        case locationSharing
        /// iOS Settings, when the app may not know where the device is.
        case appSettings
    }

    private let chooser: PostPlaceChooser
    /// The first time only: one line on the default.
    private let explains: Bool
    private let preview: PostPlacePreviewView
    private var previewHeight: NSLayoutConstraint?
    private var list: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, Item>!
    private lazy var waitSwitch = makeWaitSwitch()

    init(chooser: PostPlaceChooser, explains: Bool) {
        self.chooser = chooser
        self.explains = explains
        preview = PostPlacePreviewView(source: chooser.dependencies.preview, picture: chooser.subject.picture)
        super.init(nibName: nil, bundle: nil)
        title = PostPlaceCopy.rowTitle
        navigationItem.rightBarButtonItem = BarItems.icon(
            id: "postPlace.close", image: AppSymbol.closeMark.image(role: .control), label: "Close"
        ) { [weak self] in self?.closePresentation() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The sheet as it is presented: full height, so the map and the levels
    /// are read together, on a stack the place search is pushed on.
    func wrappedInSheet() -> UINavigationController {
        let navigation = UINavigationController(rootViewController: self)
        navigation.modalPresentationStyle = .pageSheet
        navigation.sheetPresentationController?.prefersGrabberVisible = true
        return navigation
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Surface.sheet(Surface.page)
        configureList()
        preview.layer.cornerRadius = Self.previewCorner
        preview.layer.cornerCurve = .continuous
        preview.onPick = { [weak self] latitude, longitude in
            Haptics.play(.tick)
            self?.chooser.pick(latitude: latitude, longitude: longitude)
        }
        let height = preview.heightAnchor.constraint(equalToConstant: Self.previewHeight(in: view.bounds.height))
        previewHeight = height
        preview.constrain(in: view) { parent in
            preview.topAnchor.constraint(equalTo: parent.safeAreaLayoutGuide.topAnchor, constant: Spacing.sm)
            preview.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: Spacing.lg)
            preview.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -Spacing.lg)
            height
        }
        list.constrain(in: view) { parent in
            list.topAnchor.constraint(equalTo: preview.bottomAnchor)
            list.leadingAnchor.constraint(equalTo: parent.leadingAnchor)
            list.trailingAnchor.constraint(equalTo: parent.trailingAnchor)
            list.bottomAnchor.constraint(equalTo: parent.bottomAnchor)
        }
        chooser.onRefresh = { [weak self] in self?.show(animated: true) }
        show(animated: false)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Back from Location Sharing, its answer may be another.
        chooser.reloadRules()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let height = Self.previewHeight(in: view.bounds.height)
        if previewHeight?.constant != height { previewHeight?.constant = height }
    }

    private static let previewCorner: CGFloat = 16

    /// About a third of the sheet, never so tall that the levels are pushed
    /// off a small screen.
    static func previewHeight(in height: CGFloat) -> CGFloat {
        min(max(height * 0.3, 140), 260)
    }

    // MARK: - What it shows

    private func show(animated: Bool) {
        let copy = chooser.copy
        let level = chooser.rules.published(chooser.choice.level)
        preview.takesTouches = chooser.awaitsExactPlace || level == .precise || level == .neighbourhood
        preview.show(
            PostPlaceScene.make(
                for: chooser.choice, rules: chooser.rules, areas: chooser.dependencies.areas,
                bounds: { CountryAtlas.shared.country(code: $0).map(PostPlaceScene.region(of:)) }
            ),
            saying: copy.spokenPreview
        )
        applySnapshot(animated: animated)
    }

    /// The order they are offered in: the default first.
    static let order: [PostPlacePrecision] = [.neighbourhood, .precise, .city, .country, .offMap]

    private var levels: [PostPlacePrecision] {
        let offered = chooser.rules.offered
        return Self.order.filter(offered.contains)
    }

    private var isRefusedByTheProfile: Bool {
        levels.contains { [.cityLevel, .ghostMode].contains(chooser.rules.cap(on: $0)) }
    }

    private func applySnapshot(animated: Bool) {
        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        snapshot.appendSections(chooser.offersToWait ? [.levels, .wait, .place] : [.levels, .place])
        snapshot.appendItems(levels.map(Item.level), toSection: .levels)
        if chooser.offersToWait { snapshot.appendItems([.wait], toSection: .wait) }
        snapshot.appendItems([.changePlace], toSection: .place)
        if isRefusedByTheProfile { snapshot.appendItems([.locationSharing], toSection: .place) }
        if needsLocation { snapshot.appendItems([.appSettings], toSection: .place) }
        snapshot.reconfigureItems(snapshot.itemIdentifiers)
        dataSource.apply(snapshot, animatingDifferences: animated && view.window != nil)
        for case let footer as UICollectionViewListCell in list.visibleSupplementaryViews(
            ofKind: UICollectionView.elementKindSectionFooter
        ) where footer.tag == Self.levelsFooterTag {
            show(levelsFooter, in: footer)
        }
        list.collectionViewLayout.invalidateLayout()
    }

    private var needsLocation: Bool { chooser.choice.place == nil && chooser.permission == .denied }

    private var levelsFooter: String? {
        if chooser.isFindingExactPlace { return PostPlaceCopy.findingExact }
        if chooser.awaitsExactPlace { return PostPlaceCopy.findExact }
        if needsLocation { return PostPlaceCopy.locationOff }
        guard chooser.choice.place != nil, chooser.rules.published(chooser.choice.level) == .precise else { return nil }
        return PostPlaceCopy.moveExact
    }

    // MARK: - The list

    private func configureList() {
        let layout = UICollectionViewCompositionalLayout { [weak self] index, environment in
            var configuration = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
            configuration.backgroundColor = .clear
            configuration.footerMode = .supplementary
            configuration.headerMode = index == 0 && self?.explains == true ? .supplementary : .none
            return .list(using: configuration, layoutEnvironment: environment)
        }
        list = UICollectionView(frame: .zero, collectionViewLayout: layout)
        list.backgroundColor = .clear
        list.delegate = self
        let rows = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { [weak self] cell, _, item in
            self?.configure(cell, for: item)
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: list) { list, indexPath, item in
            list.dequeueConfiguredReusableCell(using: rows, for: indexPath, item: item)
        }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { cell, _, _ in
            var content = UIListContentConfiguration.footer()
            content.text = PostPlaceCopy.explanation
            cell.contentConfiguration = content
        }
        let footer = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter
        ) { [weak self] cell, _, indexPath in
            guard let self else { return }
            let section = dataSource.sectionIdentifier(for: indexPath.section)
            cell.tag = section == .levels ? Self.levelsFooterTag : 0
            show(section == .levels ? levelsFooter : section == .place ? PostPlaceCopy.footer : nil, in: cell)
        }
        dataSource.supplementaryViewProvider = { list, kind, indexPath in
            kind == UICollectionView.elementKindSectionHeader
                ? list.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
                : list.dequeueConfiguredReusableSupplementary(using: footer, for: indexPath)
        }
    }

    private static let levelsFooterTag = 1

    private func show(_ words: String?, in footer: UICollectionViewListCell) {
        var content = UIListContentConfiguration.footer()
        content.text = words
        footer.contentConfiguration = content
    }

    private func configure(_ cell: UICollectionViewListCell, for item: Item) {
        cell.accessibilityTraits.remove([.selected, .notEnabled])
        guard case .level(let level) = item else { return configureAction(cell, for: item) }
        let isRefused = chooser.rules.cap(on: level) != nil
        var content = UIListContentConfiguration.subtitleCell()
        content.text = PostPlaceCopy.title(level)
        content.textProperties.color = isRefused ? .tertiaryLabel : .label
        content.secondaryText = chooser.copy.detail(level)
        content.secondaryTextProperties.color = .secondaryLabel
        cell.contentConfiguration = content
        // The mark goes where the author tapped, at once: the loader stands
        // where the check will, until the device knows the place.
        let isOnItsWay = level == .precise && chooser.isFindingExactPlace
        cell.accessories = isOnItsWay ? [.busy()] : isChosen(level) ? [.checkmark()] : []
        cell.accessibilityValue = isOnItsWay ? PostPlaceCopy.findingExact : nil
        if isChosen(level) { cell.accessibilityTraits.insert(.selected) }
        if isRefused { cell.accessibilityTraits.insert(.notEnabled) }
        cell.accessibilityIdentifier = "postPlace.level.\(level.rawValue)"
    }

    /// The level the post goes out at: a refused choice shows where it lands.
    private func isChosen(_ level: PostPlacePrecision) -> Bool {
        if chooser.isFindingExactPlace { return level == .precise }
        return chooser.rules.published(chooser.choice.level) == level
    }

    private func configureAction(_ cell: UICollectionViewListCell, for item: Item) {
        if item == .wait { return configureWait(cell) }
        var content = UIListContentConfiguration.cell()
        switch item {
        case .changePlace:
            content.text = chooser.choice.place == nil ? PostPlaceCopy.addPlace : PostPlaceCopy.changePlace
            content.image = AppSymbol.mappinGround.image(role: .control)
            cell.accessibilityIdentifier = "postPlace.change"
        case .locationSharing:
            content.text = "Location Sharing settings"
            content.image = AppSymbol.settings.image(role: .control)
        case .appSettings:
            content.text = "Turn on location in Settings"
            content.image = AppSymbol.location.image(role: .control)
        case .level, .wait: break
        }
        content.imageProperties.tintColor = .label
        cell.contentConfiguration = content
        cell.accessories = item == .appSettings ? [] : [.disclosureIndicator()]
    }

    /// The row's one switch, for as long as the sheet lives: a new one at each
    /// refresh cut its own animation short. Laid out before it is shown, or
    /// its thumb grew out of a corner while the row came in.
    private func makeWaitSwitch() -> UISwitch {
        let toggle = UISwitch()
        toggle.accessibilityLabel = PostPlaceCopy.waitTitle
        toggle.addAction(UIAction { [weak self] action in
            guard let toggle = action.sender as? UISwitch else { return }
            self?.chooser.wait(toggle.isOn)
        }, for: .valueChanged)
        UIView.performWithoutAnimation {
            toggle.sizeToFit()
            toggle.layoutIfNeeded()
        }
        return toggle
    }

    private func configureWait(_ cell: UICollectionViewListCell) {
        var content = UIListContentConfiguration.subtitleCell()
        content.text = PostPlaceCopy.waitTitle
        content.secondaryText = chooser.copy.waitDetail
        content.secondaryTextProperties.color = .secondaryLabel
        cell.contentConfiguration = content
        let isOn = chooser.choice.waitsForDeparture
        if waitSwitch.isOn != isOn { waitSwitch.setOn(isOn, animated: waitSwitch.window != nil) }
        cell.accessories = [
            .customView(configuration: .init(customView: waitSwitch, placement: .trailing(displayed: .always)))
        ]
        cell.accessibilityIdentifier = "postPlace.wait"
    }

    private func changePlace() {
        let search = PostPlaceSearchViewController(
            title: chooser.choice.place == nil ? "Add a Place" : "Change Place"
        )
        search.onPick = { [weak self, weak search] place in
            self?.chooser.pick(place)
            search?.closeScreen()
        }
        navigationController?.pushViewController(search, animated: true)
    }

    #if DEBUG
    /// Tests: what the list says, and a tap on one of its levels.
    var debugLevels: [PostPlacePrecision] { levels }
    var debugOffersLocationSharing: Bool { isRefusedByTheProfile }
    var debugOffersAppSettings: Bool { needsLocation }
    var debugFooter: String? { levelsFooter }
    /// The "Show it after I leave" row's switch, nil while the row isn't there.
    var debugWaitSwitch: UISwitch? {
        list.layoutIfNeeded()
        guard let index = dataSource.indexPath(for: .wait), let cell = list.cellForItem(at: index),
              waitSwitch.isDescendant(of: cell) else { return nil }
        return waitSwitch
    }
    var debugPreview: PostPlacePreviewView { preview }
    /// The levels whose row wears a check, and the ones whose row wears the loader.
    var debugMarks: (checked: [PostPlacePrecision], busy: [PostPlacePrecision]) {
        list.layoutIfNeeded()
        var marks: (checked: [PostPlacePrecision], busy: [PostPlacePrecision]) = ([], [])
        for level in levels {
            guard let index = dataSource.indexPath(for: .level(level)),
                  let cell = list.cellForItem(at: index) as? UICollectionViewListCell else { continue }
            for accessory in cell.accessories {
                if case .checkmark = accessory.accessoryType { marks.checked.append(level) }
                if case .customView(let view) = accessory.accessoryType, view is RowBusyView { marks.busy.append(level) }
            }
        }
        return marks
    }
    func debugTap(_ level: PostPlacePrecision) {
        guard let index = dataSource.indexPath(for: .level(level)) else { return }
        collectionView(list, didSelectItemAt: index)
    }
    #endif
}

extension PostPlaceSheetViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        switch dataSource.itemIdentifier(for: indexPath) {
        case .level(let level): return chooser.rules.cap(on: level) == nil
        case .wait: return false
        default: return true
        }
    }

    func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool {
        self.collectionView(collectionView, shouldSelectItemAt: indexPath)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        switch dataSource.itemIdentifier(for: indexPath) {
        case .level(let level):
            // The level it had is another choice while the exact place is
            // being found.
            guard chooser.isFindingExactPlace ? level != .precise : level != chooser.choice.level else { return }
            Haptics.play(.tick)
            Task { await chooser.choose(level) }
        case .changePlace:
            changePlace()
        case .locationSharing:
            navigationController?.pushViewController(chooser.dependencies.makeLocationSharing(), animated: true)
        case .appSettings:
            chooser.dependencies.openAppSettings()
        case .wait, nil:
            break
        }
    }
}
