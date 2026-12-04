import CoreModels
import CoreNavigation
import DesignSystem
import MediaCore
import MediaUI
import UIKit

/// The 🔍 sheet (#2703 §4): everyone the row knows, in two sections — People
/// and Places — searched together, the search field focused as it opens.
///
/// ⚠️ ONE DETENT, THE FIELD FOCUSED WITH THE PRESENTATION (#2703, the owner
/// 2026-12-04: "on va plutot directement l'ouvrir un expanded avec le clavier
/// ouvert sans jamais passer par le mode collapse, pareil pour le dismiss de
/// la sheet").
/// The first build opened at medium behind a `UISearchController` activated
/// in `viewDidAppear`: the sheet landed, then the search controller presented
/// itself, hid the title bar and dragged the sheet to large — several frames
/// of a blank sheet before the list redrew. Now the sheet knows only
/// `.large()`, so it rises and leaves at full height, and the field is the
/// sheet's own `UISearchBar` (the navigation bar's title view), focused in
/// `viewIsAppearing`: nothing presents itself over the sheet, and the
/// keyboard rides the presentation instead of following it. Leaving resigns
/// the field in `viewWillDisappear`, so the keyboard goes down with the
/// sheet, a swipe included. At full height it hides the map, so it no longer
/// declares itself uncovering (`ScreenCovering`): the map's clips pause under
/// it, as under any covering presentation (#1970).
///
/// - A **tap** on a row selects it (`MapRowSelection`), closes the sheet and
///   leaves the map to follow the selection, as a tap in the row would.
/// - The **pin** at a row's end, or a leading swipe, adds it to the
///   favourites or takes it out.
/// - **Edit** drags the favourites into another order (each kind within its
///   own section; the other kind keeps its seats in the mixed list).
/// - A trailing swipe on a person **mutes** them; a long press offers their
///   profile (a place's page).
///
/// It edits the favourites as it goes — there is no Done to commit and no
/// Cancel to lose: the list is one store, and the row behind the sheet
/// already follows it. The Active / Available sections and their capacity
/// went with the second row.
final class MapRowSheetViewController: UITableViewController, UISearchBarDelegate {
    struct Actions {
        /// The favourites, written whole: an add, a removal, a reorder.
        var setFavorites: ([MapFavoriteItem]) -> Void = { _ in }
        /// A row was tapped: the map selects it.
        var select: (MapRowSelection) -> Void = { _ in }
        var openProfile: (MapFavorite) -> Void = { _ in }
        var openPlace: (MapFavoritePlace) -> Void = { _ in }
        var toggleMute: (ProfileID) -> Void = { _ in }
        var isMuted: (ProfileID) -> Bool = { _ in false }
    }

    enum Section: Int, CaseIterable {
        case people, places

        var title: String {
            switch self {
            case .people: "People"
            case .places: "Places"
            }
        }
    }

    private let row: MapRowContent
    private(set) var favorites: [MapFavoriteItem]
    private let actions: Actions
    private let imagePipeline: ImagePipeline?
    /// The search field, in the navigation bar between Edit and the close.
    let searchBar = UISearchBar()
    private(set) var sections = MapSheetSections()
    /// Whether the search field takes the focus when the sheet appears; off
    /// in tests, where a real keyboard would rise in every window.
    var focusesSearchOnAppear = true

    /// The sheet in its navigation controller, as the map presents it.
    static func makeSheet(
        row: MapRowContent, favorites: [MapFavoriteItem], imagePipeline: ImagePipeline?, actions: Actions
    ) -> UINavigationController {
        let list = MapRowSheetViewController(
            row: row, favorites: favorites, imagePipeline: imagePipeline, actions: actions
        )
        let navigation = UINavigationController(rootViewController: list)
        navigation.modalPresentationStyle = .pageSheet
        if let sheet = navigation.sheetPresentationController {
            // Large only: no stop at medium on the way up or down (#2703).
            sheet.detents = Self.detents
            sheet.prefersGrabberVisible = true
        }
        return navigation
    }

    /// The sheet's one height (#2703, the owner 2026-12-04).
    static let detents: [UISheetPresentationController.Detent] = [.large()]

    init(row: MapRowContent, favorites: [MapFavoriteItem], imagePipeline: ImagePipeline?, actions: Actions) {
        self.row = row
        self.favorites = favorites
        self.actions = actions
        self.imagePipeline = imagePipeline
        super.init(style: .insetGrouped)
        title = "People and Places"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.register(MapRowSheetCell.self, forCellReuseIdentifier: MapRowSheetCell.reuseIdentifier)
        tableView.keyboardDismissMode = .onDrag
        tableView.rowHeight = MapRowSheetCell.height
        tableView.applyTopEdge(for: .titled)
        searchBar.placeholder = "Search people and places"
        searchBar.searchBarStyle = .minimal
        searchBar.returnKeyType = .search
        searchBar.delegate = self
        // The field stands where the title stood: the bar never changes
        // shape, so focusing it moves nothing (#2703).
        navigationItem.titleView = searchBar
        navigationItem.leftBarButtonItem = editButtonItem
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            systemItem: .close, primaryAction: UIAction { [weak self] _ in self?.closePresentation() }
        )
        reload()
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        guard focusesSearchOnAppear else { return }
        // The 🔍 promised a search: the field takes the focus while the sheet
        // is still rising, so the keyboard comes up in the same animation
        // (#2703) — never a beat after the sheet has landed.
        searchBar.becomeFirstResponder()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // The keyboard leaves with the sheet: a close, a tap on a row, or a
        // swipe down, whose first frame lands here.
        searchBar.resignFirstResponder()
    }

    override func setEditing(_ editing: Bool, animated: Bool) {
        super.setEditing(editing, animated: animated)
        // Reordering wants the whole list, not the keyboard.
        if editing { searchBar.resignFirstResponder() }
    }

    // MARK: - Content

    var query: String { searchBar.text ?? "" }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        reload()
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
    }

    /// Re-reads the sections for the current favourites and query.
    func reload() {
        sections = MapSheetSections.make(row: row, favorites: favorites, query: query)
        tableView.reloadData()
    }

    /// Searches as if typed. Tests.
    func search(_ text: String) {
        searchBar.text = text
        reload()
    }

    private func write(_ next: [MapFavoriteItem]) {
        favorites = MapFavoriteItem.unique(next)
        actions.setFavorites(favorites)
        reload()
    }

    /// Adds the row's person or place to the favourites, or takes it out.
    func toggleFavorite(at indexPath: IndexPath) {
        guard let item = item(at: indexPath) else { return }
        if favorites.contains(where: { $0.key == item.key }) {
            write(favorites.filter { $0.key != item.key })
        } else {
            write(favorites + [item])
        }
    }

    private func item(at indexPath: IndexPath) -> MapFavoriteItem? {
        switch Section(rawValue: indexPath.section) {
        case .people:
            return sections.people.indices.contains(indexPath.row) ? .person(sections.people[indexPath.row].person.id) : nil
        case .places:
            return sections.places.indices.contains(indexPath.row) ? .place(sections.places[indexPath.row]) : nil
        case nil:
            return nil
        }
    }

    /// The selection a row stands for.
    func selection(at indexPath: IndexPath) -> MapRowSelection? {
        switch item(at: indexPath) {
        case .person(let id)?: .person(id)
        case .place(let place)?: .place(place.url)
        case nil: nil
        }
    }

    // MARK: - Table

    override func numberOfSections(in tableView: UITableView) -> Int { Section.allCases.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section(rawValue: section) {
        case .people: sections.people.count
        case .places: sections.places.count
        case nil: 0
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        // An empty section says nothing: no header over no rows.
        self.tableView(tableView, numberOfRowsInSection: section) == 0 ? nil : Section(rawValue: section)?.title
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: MapRowSheetCell.reuseIdentifier, for: indexPath)
        guard let cell = cell as? MapRowSheetCell else { return cell }
        switch Section(rawValue: indexPath.section) {
        case .people:
            let row = sections.people[indexPath.row]
            cell.configure(person: row.person, isFavorite: row.isFavorite,
                           isMuted: actions.isMuted(row.person.id), pipeline: imagePipeline)
        case .places:
            cell.configure(place: sections.places[indexPath.row])
        case nil:
            break
        }
        cell.onToggleFavorite = { [weak self, weak cell] in
            guard let self, let cell, let path = tableView.indexPath(for: cell) else { return }
            toggleFavorite(at: path)
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard !isEditing, let selection = selection(at: indexPath) else { return }
        actions.select(selection)
        closePresentation()
    }

    // MARK: - Reorder (favourites only)

    private func isFavoriteRow(_ indexPath: IndexPath) -> Bool {
        switch Section(rawValue: indexPath.section) {
        case .people: indexPath.row < sections.favoritePeopleCount
        case .places: true
        case nil: false
        }
    }

    override func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool {
        // A filtered list has holes: a drag there would land between rows
        // the viewer cannot see.
        query.isEmpty && isFavoriteRow(indexPath)
    }

    override func tableView(
        _ tableView: UITableView, targetIndexPathForMoveFromRowAt source: IndexPath,
        toProposedIndexPath proposed: IndexPath
    ) -> IndexPath {
        // Within its own section's favourites.
        let last = (source.section == Section.people.rawValue ? sections.favoritePeopleCount : sections.places.count) - 1
        guard proposed.section == source.section else {
            return IndexPath(row: proposed.section < source.section ? 0 : last, section: source.section)
        }
        return IndexPath(row: min(max(proposed.row, 0), last), section: source.section)
    }

    override func tableView(_ tableView: UITableView, moveRowAt source: IndexPath, to destination: IndexPath) {
        move(from: source, to: destination)
    }

    /// A drag's result, as UIKit hands it. Tests call it directly.
    func move(from source: IndexPath, to destination: IndexPath) {
        let next = MapSheetSections.reordered(
            favorites, people: source.section == Section.people.rawValue, from: source.row, to: destination.row
        )
        favorites = next
        actions.setFavorites(next)
        sections = MapSheetSections.make(row: row, favorites: favorites, query: query)
    }

    override func tableView(_ tableView: UITableView, editingStyleForRowAt indexPath: IndexPath) -> UITableViewCell.EditingStyle {
        .none
    }

    override func tableView(_ tableView: UITableView, shouldIndentWhileEditingRowAt indexPath: IndexPath) -> Bool {
        false
    }

    // MARK: - Swipes and the long press

    override func tableView(
        _ tableView: UITableView, leadingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        guard let item = item(at: indexPath) else { return nil }
        let isFavorite = favorites.contains { $0.key == item.key }
        let action = UIContextualAction(style: .normal, title: isFavorite ? "Remove" : "Favourite") { [weak self] _, _, done in
            self?.toggleFavorite(at: indexPath)
            done(true)
        }
        action.image = UIImage.symbol(named: isFavorite ? "mappin.slash.circle" : "mappin.circle")
        action.backgroundColor = isFavorite ? .secondaryLabel : Palette.tint
        return UISwipeActionsConfiguration(actions: [action])
    }

    override func tableView(
        _ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        guard case .person(let id)? = item(at: indexPath) else { return nil }
        let muted = actions.isMuted(id)
        let action = UIContextualAction(style: .normal, title: muted ? "Unmute" : "Mute") { [weak self] _, _, done in
            self?.actions.toggleMute(id)
            self?.reload()
            done(true)
        }
        action.image = UIImage.symbol(named: MuteMenu.symbol(muted: !muted).rawValue)
        action.backgroundColor = Palette.entityInk
        return UISwipeActionsConfiguration(actions: [action])
    }

    override func tableView(
        _ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint
    ) -> UIContextMenuConfiguration? {
        switch item(at: indexPath) {
        case .person(let id)?:
            guard let person = sections.people.first(where: { $0.person.id == id })?.person.favorite else { return nil }
            return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
                UIMenu(children: [
                    UIAction(title: "Profile", image: UIImage.symbol(named: "person.crop.circle")) { _ in
                        self?.closePresentation { self?.actions.openProfile(person) }
                    }
                ])
            }
        case .place(let place)?:
            return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
                UIMenu(children: [
                    UIAction(title: "Open Place", image: UIImage.symbol(named: "mappin.and.ellipse")) { _ in
                        self?.closePresentation { self?.actions.openPlace(place) }
                    }
                ])
            }
        case nil:
            return nil
        }
    }
}

/// One row of the sheet: the face (round for a person, the tile for a
/// place), the name, the `@handle` under it, a mute mark, and the pin that
/// adds to or removes from the favourites.
final class MapRowSheetCell: UITableViewCell {
    static let reuseIdentifier = "MapRowSheetCell"
    static let height: CGFloat = 60
    static let faceSide: CGFloat = 40

    var onToggleFavorite: (() -> Void)?

    private let avatar = AvatarView(diameter: MapRowSheetCell.faceSide, size: .avatar)
    private let tile = UIView()
    private let tileGlyph = UIImageView()
    private let tileMask = CAShapeLayer()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let muteMark = UIImageView()
    private let pinButton = UIButton(type: .system)
    private(set) var isFavorite = false

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        titleLabel.font = .scaledSystemFont(ofSize: 17, relativeTo: .body)
        titleLabel.adjustsFontForContentSizeCategory = true
        subtitleLabel.font = .scaledSystemFont(ofSize: 15, relativeTo: .subheadline)
        subtitleLabel.adjustsFontForContentSizeCategory = true
        subtitleLabel.textColor = .secondaryLabel
        muteMark.image = UIImage.symbol(named: MuteMenu.symbol(muted: true).rawValue)
        muteMark.tintColor = .secondaryLabel
        muteMark.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .footnote)
        muteMark.setContentHuggingPriority(.required, for: .horizontal)
        tile.backgroundColor = .secondarySystemFill
        tile.layer.mask = tileMask
        tileGlyph.tintColor = .secondaryLabel
        tileGlyph.contentMode = .center
        tile.addSubview(tileGlyph)
        pinButton.addAction(UIAction { [weak self] _ in self?.onToggleFavorite?() }, for: .primaryActionTriggered)
        pinButton.setContentHuggingPriority(.required, for: .horizontal)

        let titleRow = UIStackView(arrangedSubviews: [titleLabel, muteMark])
        titleRow.spacing = Spacing.xs
        titleRow.alignment = .center
        let labels = UIStackView(arrangedSubviews: [titleRow, subtitleLabel])
        labels.axis = .vertical
        let face = UIView()
        for view in [avatar, tile] {
            view.translatesAutoresizingMaskIntoConstraints = false
            face.addSubview(view)
            view.pin(to: face)
        }
        let row = UIStackView(arrangedSubviews: [face, labels, pinButton])
        row.spacing = Spacing.md
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(row)
        NSLayoutConstraint.activate([
            face.widthAnchor.constraint(equalToConstant: Self.faceSide),
            face.heightAnchor.constraint(equalToConstant: Self.faceSide),
            pinButton.widthAnchor.constraint(equalToConstant: 44),
            row.leadingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.trailingAnchor),
            row.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func prepareForReuse() {
        super.prepareForReuse()
        avatar.reset()
        onToggleFavorite = nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        tileGlyph.frame = tile.bounds
        tileMask.path = AvatarShape.roundedTile.path(in: tile.bounds).cgPath
    }

    func configure(person: MapRowContent.Person, isFavorite: Bool, isMuted: Bool, pipeline: ImagePipeline?) {
        let favorite = person.favorite
        avatar.isHidden = false
        tile.isHidden = true
        avatar.setMonogram(MonogramAvatarView.monogram(name: favorite.title, handle: favorite.handle ?? ""))
        avatar.setPicture(favorite.avatarURL, pipeline: pipeline)
        titleLabel.text = favorite.title
        subtitleLabel.text = favorite.handle.map { "@\($0)" }
        subtitleLabel.isHidden = favorite.handle == nil
        muteMark.isHidden = !isMuted
        setFavorite(isFavorite, name: favorite.title)
    }

    func configure(place: MapFavoritePlace) {
        avatar.isHidden = true
        tile.isHidden = false
        tileGlyph.image = UIImage.symbol(named: MapRowCell.glyph(for: place))
        titleLabel.text = place.name
        subtitleLabel.text = nil
        subtitleLabel.isHidden = true
        muteMark.isHidden = true
        setFavorite(true, name: place.name)
    }

    private func setFavorite(_ isFavorite: Bool, name: String) {
        self.isFavorite = isFavorite
        pinButton.setImage(UIImage.symbol(named: isFavorite ? "mappin.circle.fill" : "mappin.circle"), for: .normal)
        pinButton.tintColor = isFavorite ? Palette.tint : .tertiaryLabel
        pinButton.accessibilityLabel = isFavorite ? "Remove \(name) from Favourites" : "Add \(name) to Favourites"
    }
}
