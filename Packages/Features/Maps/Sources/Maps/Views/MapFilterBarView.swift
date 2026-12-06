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
/// a person or a place (its bubble fills with the primary colour), a tap on
/// another switches, a second tap on the selected one returns to everyone
/// (`MapRowSelection.afterTap`). No names in the row: a long press says who
/// or what, with the item's menu.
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
    /// Decodes the faces (`AvatarView`).
    var imagePipeline: ImagePipeline?

    private(set) var content = MapRowContent.empty
    private(set) var selection: MapRowSelection?

    /// The bubbles' side plus a little room above and below for the glass's
    /// rim light.
    static let verticalPadding: CGFloat = 2
    /// What the owner constrains the bar to — the height the filter bar had.
    static var barHeight: CGFloat { MapRowCell.side + verticalPadding * 2 }
    /// How many items before the end the next page is asked for: about half
    /// a screen of bubbles, so it lands before the finger gets there.
    static let prefetchDistance = 4

    private enum Section: Hashable { case main }
    private var collectionView: UICollectionView!
    /// The row's claim on its touches, ahead of every drag around it.
    let touchPriority = MapRowTouchPriority()
    private var dataSource: UICollectionViewDiffableDataSource<Section, MapRowContent.Item>!

    init() {
        super.init(frame: .zero)
        configureCollectionView()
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
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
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
        cell.configure(kind, selected: MapRowSelection(item) == selection, pipeline: imagePipeline)
    }

    private func kind(for item: MapRowContent.Item) -> MapRowCell.Kind? {
        switch item {
        case .person(let id):
            return content.person(id).map { .person($0.favorite, isFriend: $0.isFriend) }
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
            reconfigureVisible()
            onSelectionChanged?(nil)
        }
    }

    // MARK: - Selection

    /// Programmatic selection (no callback), revealing the item.
    func setSelection(_ selection: MapRowSelection?, animated: Bool = true) {
        guard selection != self.selection else { return }
        self.selection = selection
        reconfigureVisible()
        guard let selection, let indexPath = dataSource.indexPath(for: selection.item), !isUserScrolling else { return }
        collectionView.layoutIfNeeded()
        if let frame = collectionView.layoutAttributesForItem(at: indexPath)?.frame {
            collectionView.scrollRectToVisible(frame.insetBy(dx: -Spacing.lg, dy: 0), animated: animated)
        }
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

    /// A tap, as a finger reaches it.
    func tap(_ item: MapRowContent.Item) {
        let next = MapRowSelection.afterTap(MapRowSelection(item), current: selection)
        // A choice, as in a settings list (#1886).
        Haptics.play(.tick)
        setSelection(next)
        onSelectionChanged?(next)
    }

    // MARK: - Long press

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
                    UIAction(title: "Profile", image: UIImage.symbol(named: "person.crop.circle")) { [weak self] _ in
                        self?.onOpenProfile?(favorite)
                    },
                    UIAction(
                        title: isFavorite ? "Remove from Favourites" : "Add to Favourites",
                        image: UIImage.symbol(named: isFavorite ? "mappin.slash.circle" : "mappin.circle")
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
                UIAction(title: "Open Place", image: UIImage.symbol(named: "mappin.and.ellipse")) { [weak self] _ in
                    self?.onOpenPlace?(place)
                },
                UIAction(title: "Remove from Favourites", image: UIImage.symbol(named: "mappin.slash.circle")) { [weak self] _ in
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
        CGSize(width: MapRowCell.side, height: MapRowCell.side)
    }

    /// The next page, as the scroll nears the end (#2712): appended after
    /// the items on show, so the offset never jumps.
    func collectionView(
        _ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath
    ) {
        let count = dataSource.snapshot().numberOfItems
        guard indexPath.item >= count - Self.prefetchDistance else { return }
        onNearEnd?()
    }

    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        // The row keeps its own selection (`selection`); a tap is routed, the
        // collection view's selection state is never used.
        if let item = dataSource.itemIdentifier(for: indexPath) { tap(item) }
        return false
    }

    func collectionView(
        _ collectionView: UICollectionView, contextMenuConfigurationForItemsAt indexPaths: [IndexPath],
        point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let indexPath = indexPaths.first, let item = dataSource.itemIdentifier(for: indexPath),
              menu(for: item) != nil else { return nil }
        // Built at presentation, so the mute and favourite titles are live.
        return UIContextMenuConfiguration(identifier: indexPath as NSIndexPath, previewProvider: nil) { [weak self] _ in
            self?.menu(for: item)
        }
    }

    /// The lift and the drop take the bubble itself, round and whole, rather
    /// than UIKit's snapshot of the whole cell on a rounded-rect platter
    /// (#2757). Nil, an item no longer on show, falls back to UIKit's own.
    func collectionView(
        _ collectionView: UICollectionView, contextMenuConfiguration configuration: UIContextMenuConfiguration,
        highlightPreviewForItemAt indexPath: IndexPath
    ) -> UITargetedPreview? {
        (collectionView.cellForItem(at: indexPath) as? MapRowCell)?.liftPreview()
    }

    func collectionView(
        _ collectionView: UICollectionView, contextMenuConfiguration configuration: UIContextMenuConfiguration,
        dismissalPreviewForItemAt indexPath: IndexPath
    ) -> UITargetedPreview? {
        (collectionView.cellForItem(at: indexPath) as? MapRowCell)?.liftPreview()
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
