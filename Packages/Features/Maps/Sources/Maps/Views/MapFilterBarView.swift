import CoreModels
import DesignSystem
import MediaCore
import UIKit

/// The map's ONE row above the tab bar (#2703, #2712, the owner 2026-12-04):
///
/// ```
/// [◉ new follow] [◉ fav] [▢ fav place] [◉ friend·👥] [◉ follow] …
/// ```
///
/// One horizontally scrolling collection view, each item in its own glass
/// bubble (`MapRowCell`), in the owner's order (`MapRowOrder`): every
/// favourite, friend and follow, paged — the next page is asked as the
/// scroll nears the end (`onNearEnd`). Same place and height as the filter
/// bar it replaced, same snapping (`MapBarSnap`), same hero-flight fade (it
/// rides `barsStack`).
///
/// **Navigation only** (#2712): the 🔍 and its sheet are gone. Favourites
/// are managed from a profile's menu, a place page, and the long press here.
///
/// **One selection.** Nothing selected is everyone, the default; a tap selects
/// a person or a place and the row FOLDS onto it (#2813, `MapRowFoldView`):
/// [avatar] [name over @username] [place chips] [×]. The cross returns to
/// everyone and the row comes back at its old scroll. No names in the row:
/// a long press says who or what, with the item's menu.
///
/// Clipping: bar and collection view never clip, so the glass breathes; the
/// vertical room lives in the section's insets.
final class MapFilterBarView: UIView {
    /// Fired on every selection change a tap makes; nil is everyone.
    var onSelectionChanged: ((MapRowSelection?) -> Void)?
    /// The scroll came within `prefetchDistance` items of the end: the next
    /// page, if any (#2712).
    var onNearEnd: (() -> Void)?
    /// The long press's verbs, resolved by the map.
    var onOpenProfile: ((MapFavorite) -> Void)?
    var onOpenPlace: ((MapFavoritePlace) -> Void)?
    var onToggleFavorite: ((MapFavoriteItem) -> Void)?
    var onToggleMute: ((ProfileID) -> Void)?
    var isMuted: ((ProfileID) -> Bool)?
    /// A chip of the folded row (#2813): fly to its posts.
    var onChip: ((MapRowChip) -> Void)?
    /// A tap on a ringed person plays their posts (#2934) instead of
    /// selecting them: set, it is what the tap does.
    var onPlay: ((ProfileID) -> Void)?
    /// Decodes the faces (`AvatarView`).
    var imagePipeline: ImagePipeline? {
        didSet { fold.imagePipeline = imagePipeline }
    }

    /// The row folded onto the selection (#2813).
    let fold = MapRowFoldView()
    /// The row's scroll when it folded: where it comes back.
    private var restOffset: CGPoint?
    /// The selected item's own cell, hidden while its avatar is the fold's.
    private var foldedItem: MapRowContent.Item?
    /// The item whose avatar is sliding back into the row: its cell stays
    /// hidden till the fold's avatar has landed on it (the owner's
    /// recording, 2026-12-09: the two showed at once during the close).
    private var returningItem: MapRowContent.Item?

    private(set) var content = MapRowContent.empty
    private(set) var selection: MapRowSelection?

    /// The bubbles' side plus a little room above and below for the glass's
    /// rim light.
    static let verticalPadding: CGFloat = 2
    /// What the owner constrains the bar to — the height the filter bar had,
    /// and the first names under the faces (#2934): the row grows by them
    /// alone, upward, its bottom on its floor (#2875).
    static var barHeight: CGFloat { itemHeight + verticalPadding * 2 }
    /// A cell's height: the bubble, and the name under it.
    static var itemHeight: CGFloat {
        MapRowCell.side + MapRowCell.nameBlock
    }
    /// How many items before the end the next page is asked for: about half
    /// a screen of bubbles, so it lands before the finger gets there.
    static let prefetchDistance = 4

    /// What is behind the row (#3137): the world as the camera draws it, in
    /// the space of `worldView`.
    private var world = MapSpace.World.flat
    private weak var worldView: UIView?

    private enum Section: Hashable { case main }
    private var collectionView: UICollectionView!
    /// The row's claim on its touches, ahead of every drag around it.
    let touchPriority = MapRowTouchPriority()
    private var dataSource: UICollectionViewDiffableDataSource<Section, MapRowContent.Item>!

    init() {
        super.init(frame: .zero)
        configureCollectionView()
        configureFold()
        apply(animated: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - Collection view

    private func configureCollectionView() {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = Spacing.sm
        layout.sectionInset = UIEdgeInsets(
            top: Self.verticalPadding, left: 0, bottom: Self.verticalPadding, right: Spacing.lg
        )
        collectionView = MapRowCollectionView(frame: .zero, collectionViewLayout: layout)
        clipsToBounds = false
        collectionView.clipsToBounds = false
        collectionView.backgroundColor = .clear
        collectionView.showsHorizontalScrollIndicator = false
        collectionView.delegate = self
        // The leading margin is also the snap anchor (`MapBarSnap` reads this
        // inset), so the resting offset and the first item's snap target are
        // the same number by construction.
        collectionView.contentInset = UIEdgeInsets(top: 0, left: Spacing.lg, bottom: 0, right: 0)
        collectionView.accessibilityIdentifier = "map.row"
        collectionView.pin(to: self)
        // The row first (#2703): every drag around it waits for its touch.
        touchPriority.onTouchDown = { [weak self] in self?.touchLanded() }
        touchPriority.onTouchUp = { [weak self] in self?.settleNextTurn() }
        collectionView.addGestureRecognizer(touchPriority)

        let registration = UICollectionView.CellRegistration<MapRowCell, MapRowContent.Item> { [weak self] cell, _, item in
            self?.configure(cell, for: item)
        }
        dataSource = UICollectionViewDiffableDataSource<Section, MapRowContent.Item>(
            collectionView: collectionView
        ) { collectionView, indexPath, item in
            collectionView.dequeueConfiguredReusableCell(using: registration, for: indexPath, item: item)
        }
    }

    private func configure(_ cell: MapRowCell, for item: MapRowContent.Item) {
        guard let kind = kind(for: item) else { return }
        cell.configure(
            kind, selected: MapRowSelection(item) == selection, unseen: hasUnseen(item), ringLeft: ringLeft(item),
            name: name(for: item), pipeline: imagePipeline
        )
        // Folded: the bubbles are out of the row, the selected one is the
        // fold's avatar.
        cell.setPresent(foldedItem == nil, animated: false)
        cell.isHidden = foldedItem == item || returningItem == item
        cell.onTap = { [weak self] in self?.tap(item) }
        cell.menu = bubbleMenu(for: item)
    }

    /// The first name under a person's face (#2934); nil for a place.
    private func name(for item: MapRowContent.Item) -> String? {
        guard case .person(let id) = item, let person = content.person(id) else { return nil }
        return MapPostAuthor.firstName(name: person.favorite.title, handle: person.favorite.handle)
    }

    private func kind(for item: MapRowContent.Item) -> MapRowCell.Kind? {
        switch item {
        case .person(let id):
            // No friend's dome in the row (#2922: friendship isn't news; the
            // fold and the long-press menu still say it).
            return content.person(id).map { .person($0.favorite, isFriend: false) }
        case .place(let url):
            return content.place(url).map { .place($0) }
        }
    }

    private func apply(animated: Bool) {
        var snapshot = NSDiffableDataSourceSnapshot<Section, MapRowContent.Item>()
        snapshot.appendSections([.main])
        snapshot.appendItems(content.items)
        // A person keeps their item wherever they sit (a new follow, a
        // favourite added or removed): the diff animates a move. Every kept
        // cell is reconfigured (a friend's glyph may change).
        snapshot.reconfigureItems(snapshot.itemIdentifiers.filter {
            dataSource.snapshot().indexOfItem($0) != nil
        })
        dataSource.apply(snapshot, animatingDifferences: animated)
    }

    // MARK: - The names' ink (#3137)

    /// The names follow `world`, drawn in `view`: each turns white as the
    /// globe's edge passes it. Called with every camera step; only a name the
    /// edge is on is touched.
    func follow(_ world: MapSpace.World, in view: UIView) {
        guard world != self.world || view !== worldView else { return }
        self.world = world
        worldView = view
        refreshNameInks(animated: true)
    }

    /// The names on show, where they stand now.
    func refreshNameInks(animated: Bool) {
        for case let cell as MapRowCell in collectionView.visibleCells { refreshNameInk(of: cell, animated: animated) }
    }

    /// `cell`'s name; one that has just arrived takes its ink at once.
    private func refreshNameInk(of cell: MapRowCell, animated: Bool) {
        guard let worldView, worldView.window === cell.window else { return }
        let last = cell.spaceEdge
        cell.setSpaceEdge(
            MapSpace.edge(at: cell.nameCentre(in: worldView), of: world, last: last), animated: animated && last != nil
        )
    }

    // MARK: - Content

    /// The row's people and places. A no-op when unchanged; an edit is a
    /// diff. A selection whose item left the row falls back to everyone, and
    /// says so.
    func setContent(_ content: MapRowContent) {
        guard content != self.content else { return }
        self.content = content
        apply(animated: window != nil)
        if let selection, !content.contains(selection) {
            self.selection = nil
            unfold(from: selection, animated: false)
            reconfigureVisible()
            onSelectionChanged?(nil)
        }
    }

    // MARK: - Selection

    /// Programmatic selection (no callback), revealing the item.
    func setSelection(_ selection: MapRowSelection?, animated: Bool = true) {
        guard selection != self.selection else { return }
        let previous = self.selection
        self.selection = selection
        let animated = animated && window != nil
        if let selection {
            foldOnto(selection, animated: animated)
        } else {
            unfold(from: previous, animated: animated)
        }
        reconfigureVisible()
    }

    /// A finger on the row, or the flick it left decelerating. Nothing but
    /// the finger moves the row then (#2703, the owner 2026-12-04): a reveal
    /// arriving late — the map's answer to a tap refusing a person with no
    /// post — would fight the scroll as the snap did (`MapBarSnap.settle`).
    var isUserScrolling: Bool {
        collectionView.isTracking || collectionView.isDragging || collectionView.isDecelerating
    }

    private func reconfigureVisible() {
        for indexPath in collectionView.indexPathsForVisibleItems {
            guard let item = dataSource.itemIdentifier(for: indexPath),
                  let cell = collectionView.cellForItem(at: indexPath) as? MapRowCell else { continue }
            configure(cell, for: item)
        }
    }

    /// A tap, as a finger reaches it. A face wearing the ring plays that
    /// person's new posts (#2934, `onPlay`; the owner
    /// 2026-12-14: the ring on show decides, never a load in flight); any
    /// other tap selects.
    func tap(_ item: MapRowContent.Item) {
        if case .person(let id) = item, hasUnseen(item), let onPlay {
            Haptics.play(.tick)
            onPlay(id)
            return
        }
        choose(item, ticks: true)
    }

    /// The row's own choice of `item`, as a tap without stories: the
    /// selection folds on it and the map sorts (#1886). Also the stories'
    /// way out when a ring turns out to have nothing left to play.
    func choose(_ item: MapRowContent.Item, ticks: Bool) {
        let next = MapRowSelection.afterTap(MapRowSelection(item), current: selection)
        // A choice, as in a settings list (#1886).
        if ticks { Haptics.play(.tick) }
        setSelection(next)
        onSelectionChanged?(next)
    }

    // MARK: - Folding (#2813)

    private func configureFold() {
        addSubview(fold)
        fold.pin(to: self)
        fold.onClose = { [weak self] in
            guard let self else { return }
            setSelection(nil)
            onSelectionChanged?(nil)
        }
        fold.onOpen = { [weak self] in
            guard let self, let subject = fold.subject else { return }
            switch subject {
            case .person(let person, _): onOpenProfile?(person)
            case .place(let place): onOpenPlace?(place)
            }
        }
        fold.onChip = { [weak self] chip in
            guard let self else { return }
            if chip.id == MapRowFoldView.openPlaceID, case .place(let place)? = fold.subject {
                onOpenPlace?(place)
            } else {
                onChip?(chip)
            }
        }
    }

    /// The fold's subject for `selection`, from the row's content.
    private func foldSubject(for selection: MapRowSelection) -> MapRowFoldView.Subject? {
        switch selection {
        case .person(let id): content.person(id).map { .person($0.favorite, isFriend: $0.isFriend) }
        case .place(let url): content.place(url).map { .place($0) }
        }
    }

    /// `item`'s bubble in the bar's space, when the row lays it out.
    private func bubbleFrame(of item: MapRowContent.Item) -> CGRect? {
        guard let indexPath = dataSource.indexPath(for: item),
              let cell = collectionView.layoutAttributesForItem(at: indexPath)?.frame else { return nil }
        // The bubble, not the cell: a name may sit under it (#2934).
        let bubble = MapRowCell.bubbleRect(in: cell.size, named: name(for: item) != nil)
        let shown = convert(bubble.offsetBy(dx: cell.minX, dy: cell.minY), from: collectionView)
        return bounds.insetBy(dx: -shown.width, dy: -bounds.height).intersects(shown) ? shown : nil
    }

    /// The row folds onto `selection` (§4): its avatar slides from its place
    /// to the leading margin, the other bubbles leave in place through the
    /// glass's dematerialisation.
    private func foldOnto(_ selection: MapRowSelection, animated: Bool) {
        guard let subject = foldSubject(for: selection) else { return }
        // A fold reopened mid-close owns the view again: the cell sliding
        // back is no longer waited for (`reconfigureVisible` shows it).
        returningItem = nil
        let menu = bubbleMenu(for: selection.item)
        if fold.isOpen, let item = foldedItem {
            // Another selection while folded: the fold changes subject.
            foldedItem = selection.item
            collectionView.cellForItem(at: dataSource.indexPath(for: item) ?? IndexPath())?.isHidden = false
            fold.open(
                subject, unseen: hasUnseen(selection.item), ringLeft: ringLeft(selection.item), menu: menu,
                from: fold.restingAvatarFrame, animated: false
            )
            return
        }
        collectionView.layoutIfNeeded()
        restOffset = collectionView.contentOffset
        let start = bubbleFrame(of: selection.item) ?? fold.restingAvatarFrame
        foldedItem = selection.item
        for indexPath in collectionView.indexPathsForVisibleItems {
            guard let cell = collectionView.cellForItem(at: indexPath) as? MapRowCell else { continue }
            if dataSource.itemIdentifier(for: indexPath) == selection.item {
                cell.isHidden = true
            } else {
                cell.setPresent(false, animated: animated)
            }
        }
        collectionView.isUserInteractionEnabled = false
        fold.open(
            subject, unseen: hasUnseen(selection.item), ringLeft: ringLeft(selection.item), menu: menu, from: start,
            animated: animated
        )
    }

    /// Back to the row (the cross, or a selection cleared): the avatar slides
    /// back to its place at the row's old scroll, the bubbles rematerialise.
    private func unfold(from previous: MapRowSelection?, animated: Bool) {
        guard fold.isOpen else { return }
        if let restOffset { collectionView.setContentOffset(restOffset, animated: false) }
        restOffset = nil
        collectionView.layoutIfNeeded()
        let item = foldedItem
        let end = previous.flatMap { bubbleFrame(of: $0.item) } ?? fold.restingAvatarFrame
        for indexPath in collectionView.indexPathsForVisibleItems {
            guard dataSource.itemIdentifier(for: indexPath) != item,
                  let cell = collectionView.cellForItem(at: indexPath) as? MapRowCell else { continue }
            cell.setPresent(true, animated: animated)
        }
        foldedItem = nil
        returningItem = item
        collectionView.isUserInteractionEnabled = true
        fold.close(
            to: end, unseen: item.map(hasUnseen) ?? false, ringLeft: item.map(ringLeft) ?? 1, animated: animated
        ) { [weak self] in
            guard let self, returningItem == item else { return }
            returningItem = nil
            guard let item, foldedItem != item, let indexPath = dataSource.indexPath(for: item) else { return }
            collectionView.cellForItem(at: indexPath)?.isHidden = false
        }
    }

    /// How much of `item`'s ring is left (#2934).
    private func ringLeft(_ item: MapRowContent.Item) -> Double {
        if case .person(let id) = item { return content.person(id)?.ringLeft ?? 1 }
        return 1
    }

    // MARK: - The stories' hero (#2934)

    /// `person`'s face in `space`, while their bubble is on show in the row.
    func faceFrame(of person: ProfileID, in space: UICoordinateSpace) -> CGRect? {
        guard let cell = visibleCell(of: person), !cell.isHidden, cell.isPresent else { return nil }
        let frame = cell.convert(cell.faceFrame, to: space)
        let shown = cell.convert(cell.faceFrame, to: self)
        return bounds.intersects(shown) ? frame : nil
    }

    /// The picture `person`'s face shows now.
    func facePicture(of person: ProfileID) -> UIImage? {
        visibleCell(of: person)?.facePicture
    }

    /// Brings `person`'s bubble on show, at once (#2934): the reader covers
    /// the row, so its close comes home to that face. Nothing while the row
    /// is folded, or when the bubble is in full view already.
    func revealFace(of person: ProfileID) {
        guard selection == nil, let indexPath = dataSource.indexPath(for: .person(person)) else { return }
        if let cell = collectionView.cellForItem(at: indexPath),
           collectionView.bounds.contains(cell.frame) { return }
        collectionView.layoutIfNeeded()
        collectionView.scrollToItem(at: indexPath, at: .centeredHorizontally, animated: false)
    }

    /// Hides `person`'s face while its twin flies; nil shows every face.
    func concealFace(of person: ProfileID?) {
        for indexPath in collectionView.indexPathsForVisibleItems {
            guard let cell = collectionView.cellForItem(at: indexPath) as? MapRowCell else { continue }
            let item = dataSource.itemIdentifier(for: indexPath)
            cell.setFaceConcealed(person.map { item == .person($0) } ?? false)
        }
    }

    private func visibleCell(of person: ProfileID) -> MapRowCell? {
        guard let indexPath = dataSource.indexPath(for: .person(person)) else { return nil }
        return collectionView.cellForItem(at: indexPath) as? MapRowCell
    }

    /// Whether `item`'s bubble wears the unseen ring now.
    private func hasUnseen(_ item: MapRowContent.Item) -> Bool {
        if case .person(let id) = item { return content.person(id)?.hasUnseen ?? false }
        return false
    }

    /// The selection's chips (#2813), once its posts are known.
    func setChips(_ chips: [MapRowChip], for selection: MapRowSelection) {
        guard selection == self.selection, fold.isOpen else { return }
        fold.setChips(chips, animated: window != nil)
    }

    // MARK: - Long press

    /// The bubble's menu (#2757): the item's name as its header, its verbs
    /// built as it opens, so the mute and favourite titles are live. UIKit
    /// grows it out of the bubble's glass — no lift, no platter.
    func bubbleMenu(for item: MapRowContent.Item) -> UIMenu? {
        guard let header = menu(for: item)?.title else { return nil }
        return UIMenu(title: header, children: [
            UIDeferredMenuElement.uncached { [weak self] done in
                done(self?.menu(for: item)?.children ?? [])
            }
        ])
    }

    /// The item's menu: its name (and a person's handle) as the title, then
    /// its verbs — a person: Profile, Add to / Remove from Favourites, Mute;
    /// a place: Open Place, Remove from Favourites.
    func menu(for item: MapRowContent.Item) -> UIMenu? {
        switch item {
        case .person(let id):
            guard let person = content.person(id) else { return nil }
            let favorite = person.favorite
            let isFavorite = person.isFavorite
            let muted = isMuted?(id) ?? false
            return UIMenu(
                title: favorite.handle.map { "\(favorite.title)\n@\($0)" } ?? favorite.title,
                children: [
                    UIAction(title: "Profile", image: AppSymbol.profileCircle.image(role: .control)) { [weak self] _ in
                        self?.onOpenProfile?(favorite)
                    },
                    UIAction(
                        title: isFavorite ? "Remove from Favourites" : "Add to Favourites",
                        image: (isFavorite ? AppSymbol.mappinCircleSlash : .mappinCircle).image(role: .control)
                    ) { [weak self] _ in
                        self?.onToggleFavorite?(.person(id))
                    },
                    UIAction(
                        title: muted ? "Unmute" : "Mute",
                        image: UIImage.symbol(named: MuteMenu.symbol(muted: !muted).rawValue)
                    ) { [weak self] _ in
                        self?.onToggleMute?(id)
                    }
                ]
            )
        case .place(let url):
            guard let place = content.place(url) else { return nil }
            return UIMenu(title: place.name, children: [
                UIAction(title: "Open Place", image: AppSymbol.mappinGround.image(role: .control)) { [weak self] _ in
                    self?.onOpenPlace?(place)
                },
                UIAction(title: "Remove from Favourites", image: AppSymbol.mappinCircleSlash.image(role: .control)) { [weak self] _ in
                    self?.onToggleFavorite?(.place(place))
                }
            ])
        }
    }

    #if DEBUG
    /// The row's scroller. Tests.
    var debugScrollView: UICollectionView { collectionView }
    /// The row's items, in order. Tests and QA.
    var debugItems: [MapRowContent.Item] { dataSource.snapshot().itemIdentifiers }
    /// The cell an item is drawn in, when on screen. Tests.
    func debugCell(of item: MapRowContent.Item) -> MapRowCell? {
        guard let indexPath = dataSource.indexPath(for: item) else { return nil }
        collectionView.layoutIfNeeded()
        return collectionView.cellForItem(at: indexPath) as? MapRowCell
    }
    #endif
}

extension MapFilterBarView: UICollectionViewDelegateFlowLayout {
    func collectionView(
        _ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
        sizeForItemAt indexPath: IndexPath
    ) -> CGSize {
        CGSize(width: MapRowCell.side, height: Self.itemHeight)
    }

    /// The next page, as the scroll nears the end (#2712): appended after
    /// the items on show, so the offset never jumps.
    func collectionView(
        _ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath
    ) {
        if let cell = cell as? MapRowCell {
            // Its name is laid before it is asked where it stands.
            cell.layoutIfNeeded()
            refreshNameInk(of: cell, animated: false)
        }
        let count = dataSource.snapshot().numberOfItems
        guard indexPath.item >= count - Self.prefetchDistance else { return }
        onNearEnd?()
    }

    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        // The row keeps its own selection (`selection`); a tap is the
        // bubble's own action (#2757), the collection view's selection state
        // is never used.
        false
    }

    /// The names slide past the globe's edge (#3137): it stays where it is
    /// on the screen, so there is nothing to follow, but Reduce Motion's fade.
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        refreshNameInks(animated: MotionPreference.reducesMotion)
    }

    /// Magnetic snap: the release lands the nearest item's leading edge flush
    /// against the bar's leading margin (`MapBarSnap`).
    func scrollViewWillEndDragging(
        _ scrollView: UIScrollView, withVelocity velocity: CGPoint,
        targetContentOffset: UnsafeMutablePointer<CGPoint>
    ) {
        targetContentOffset.pointee.x = MapBarSnap.offsetX(
            snapping: collectionView, proposedX: targetContentOffset.pointee.x, velocityX: velocity.x
        )
    }

    /// A drag stops any snap still animating: an animated offset keeps
    /// running under a drag, and the two would share every frame.
    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        scrollView.setContentOffset(scrollView.contentOffset, animated: false)
    }

    /// A release too slow to decelerate never honours the retargeted offset —
    /// snap it home, a turn later: UIKit still reports the finger down here.
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        guard !decelerate else { return }
        settleNextTurn()
    }

    /// A finger landed on the row: a snap still animating stops under it.
    /// A deceleration UIKit stops itself.
    private func touchLanded() {
        guard !collectionView.isDecelerating, !collectionView.isDragging else { return }
        collectionView.setContentOffset(collectionView.contentOffset, animated: false)
    }

    /// Snaps home once the touch is over. `MapBarSnap.settle` refuses while
    /// a finger is down or the row moves, so a flick's release is left to
    /// its retargeted deceleration.
    private func settleNextTurn() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            MapBarSnap.settle(collectionView)
        }
    }

    /// ⚠️ ALSO CALLED WHEN A FINGER STOPS THE DECELERATION, the finger still
    /// down: `settle` refuses then, and that touch's release snaps.
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        MapBarSnap.settle(collectionView)
    }
}

/// The row's scroller: a drag that starts on a bubble still scrolls the row.
/// The bubbles are buttons (#2757), and a scroll view by default lets a
/// control keep a touch that turns into a pan.
private final class MapRowCollectionView: UICollectionView {
    override func touchesShouldCancel(in view: UIView) -> Bool { true }
}
