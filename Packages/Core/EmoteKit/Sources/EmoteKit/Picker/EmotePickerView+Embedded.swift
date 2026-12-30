import DesignSystem
import UIKit

/// How an emote panel outside the keyboard differs from it (#3078: the
/// reaction rail's card).
public struct EmotePanelEmbedding: Equatable, Sendable {
    /// The grid cut as the reaction rail is — its slots as the columns, its
    /// pitch, its ends — so the rail's emotes are the panel's first row
    /// without a pixel moving.
    public let rail: ReactionRailLayout
    /// The first section's title, over the post's reactions.
    public let leadingTitle: String
    /// The section bar's insets from the panel's edges, with the room the
    /// container keeps beside it (#3215: the arrow's bubble).
    public let barInset: NSDirectionalEdgeInsets

    public init(rail: ReactionRailLayout, leadingTitle: String, barInset: NSDirectionalEdgeInsets) {
        self.rail = rail
        self.leadingTitle = leadingTitle
        self.barInset = barInset
    }
}

/// An end of the grid's scroll.
enum EmotePanelEdge {
    case top, bottom
}

/// The panel outside the keyboard (#3078).
///
/// - **No text field**, so no delete key and no magnifier (`:query` search
///   is typed in a composer).
/// - **A first section of its own**: a post's reactions with their counts,
///   drawn by the rail's own slots (`ReactionPanelCell`), then the
///   keyboard's sections — recent, house, Noto — with their tiles and the
///   floating section bar.
/// - **The grid cut as the rail**: as many columns as the rail has slots,
///   its pitch and its 2 pt ends; the first section's row as tall as the
///   rail's capsule, its counts included; every section starting where
///   the rail's row starts (`ReactionRailLayout.rowStart`, #3088), so the
///   first row stands on the grid and nothing moves as the panel grows.
/// - **The first section is ONE ROW that scrolls sideways** (#3086, the
///   owner's answer): the rail's row, the same emotes in the same order,
///   scrolled as far as the rail's was when it grew into the panel
///   (`setLeadingRowOffset`).
/// - **Its section bar** stands where the embedding says, its icons in a row
///   that scrolls (`EmoteSectionStrip`), and comes and goes as the container
///   says (`showBar`, `rideBar`).
extension EmotePickerView {
    /// The panel outside the keyboard, cut and led as `embedding` says.
    public convenience init(engine: EmoteEngine, embedding: EmotePanelEmbedding) {
        self.init(engine: engine, heights: .shared, embedding: embedding)
    }

    /// The first section's mark on the section bar: a post's reactions are
    /// its comments today (#3075).
    static let leadingSymbol = AppSymbol.comment.rawValue
    /// A pull past the end closes past this overscroll…
    static let pullCloseDistance: CGFloat = 40
    /// …or flicked this fast (points per millisecond, `UIScrollView`'s).
    static let pullCloseVelocity: CGFloat = 1

    /// Shows `leading` — a post's reactions, with their counts — first,
    /// then the catalogue's sections with `recents`.
    public func reload(recents: [Emote], leading: [ReactionRailItem]) {
        if leading != self.leading {
            self.leading = leading
            // A count changed with the same emotes: rebuild all the same.
            sections = []
        }
        if let embedding {
            collectionView.setCollectionViewLayout(
                Self.makeLayout(embedding.rail, leads: !leading.isEmpty), animated: false
            )
        }
        reload(recents: recents)
    }

    /// The embedding's first section, before the catalogue's; none as a
    /// keyboard, or with no reactions.
    var leadingSections: [EmoteComposing.Section] {
        guard let embedding, !leading.isEmpty else { return [] }
        return [EmoteComposing.Section(
            id: "reactions", title: embedding.leadingTitle, symbol: Self.leadingSymbol, emotes: leading.map(\.emote)
        )]
    }

    func isLeadingSection(_ section: Int) -> Bool {
        embedding != nil && !leading.isEmpty && section == 0
    }

    /// Set up once, from `init`.
    func adopt(_ embedding: EmotePanelEmbedding) {
        backgroundColor = .clear
        collectionView.register(ReactionPanelCell.self, forCellWithReuseIdentifier: ReactionPanelCell.reuseID)
        collectionView.setCollectionViewLayout(Self.makeLayout(embedding.rail, leads: false), animated: false)
    }

    /// The first section's cell, or nil for any other.
    func leadingCell(at indexPath: IndexPath) -> UICollectionViewCell? {
        guard let embedding, isLeadingSection(indexPath.section), leading.indices.contains(indexPath.item) else {
            return nil
        }
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: ReactionPanelCell.reuseID, for: indexPath)
        (cell as? ReactionPanelCell)?.configure(
            leading[indexPath.item], rail: embedding.rail, engine: engine, font: ReactionRailView.countFont()
        )
        if let cell = cell as? ReactionPanelCell, let repeatActions {
            let emote = leading[indexPath.item].emote
            cell.repeatActions = { repeatActions(emote) }
        }
        return cell
    }

    /// The emote at `point` (the panel's space) and its art; nil off the tiles
    /// and under the section bar.
    func emote(at point: CGPoint) -> (emote: Emote, tile: UIView)? {
        guard bounds.contains(point), !(showsBar && sectionBarGlass.frame.contains(point)) else { return nil }
        for cell in collectionView.visibleCells where cell.convert(cell.bounds, to: self).contains(point) {
            guard let path = collectionView.indexPath(for: cell), let tile = tile(at: path),
                  sections.indices.contains(path.section),
                  sections[path.section].emotes.indices.contains(path.item) else { continue }
            return (sections[path.section].emotes[path.item], tile)
        }
        return nil
    }

    /// The grid as the rail cuts it: `rail.slotCount` columns of
    /// `rail.pitch`, 2 pt ends; when it `leads`, the first section one row
    /// the capsule's height, scrolling sideways (#3086).
    static func makeLayout(_ rail: ReactionRailLayout, leads: Bool) -> UICollectionViewCompositionalLayout {
        UICollectionViewCompositionalLayout { index, _ in
            let leading = leads && index == 0
            let height = leading ? rail.size.height : rail.pitch
            let item = NSCollectionLayoutItem(layoutSize: .init(
                widthDimension: .absolute(rail.pitch), heightDimension: .absolute(height)
            ))
            let group = leading
                ? NSCollectionLayoutGroup.horizontal(
                    layoutSize: .init(widthDimension: .absolute(rail.pitch), heightDimension: .absolute(height)),
                    subitems: [item]
                )
                : NSCollectionLayoutGroup.horizontal(
                    layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .absolute(height)),
                    repeatingSubitem: item, count: max(1, rail.slotCount)
                )
            let section = NSCollectionLayoutSection(group: group)
            if leading { section.orthogonalScrollingBehavior = .continuous }
            section.contentInsets = NSDirectionalEdgeInsets(
                top: 0, leading: rail.rowStart, bottom: leading ? 0 : 8, trailing: ReactionRailLayout.endPadding
            )
            let header = NSCollectionLayoutBoundarySupplementaryItem(
                layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .absolute(26)),
                elementKind: UICollectionView.elementKindSectionHeader, alignment: .top
            )
            section.boundarySupplementaryItems = [header]
            return section
        }
    }

    /// The first section's ❤️, the page's like (#3077), when `emote` is it:
    /// a ❤️ anywhere in the panel is the like.
    func leadingLikeIndexPath(of emote: Emote) -> IndexPath? {
        guard embedding != nil else { return nil }
        return leading.firstIndex { $0.isLike && $0.emote == emote }.map { IndexPath(item: $0, section: 0) }
    }

    /// The first section's tile of `emote` (#3084): a tap on an emote the
    /// post's reactions show, anywhere in the panel, is that tile's, so
    /// taking one back reads where its count is.
    func leadingIndexPath(of emote: Emote) -> IndexPath? {
        guard embedding != nil else { return nil }
        return leading.firstIndex { $0.emote == emote }.map { IndexPath(item: $0, section: 0) }
    }

    /// The first section's ❤️ as the page's like stands (#3077): the post's
    /// like count, and whether the viewer likes it.
    func setLike(count: Int?, times: Int) {
        guard let index = leading.firstIndex(where: \.isLike) else { return }
        let item = leading[index].liked(count: count, times: times)
        guard item != leading[index] else { return }
        leading[index] = item
        let cell = collectionView.cellForItem(at: IndexPath(item: index, section: 0)) as? ReactionPanelCell
        cell?.apply(item, animated: window != nil)
    }

    /// The viewer's reactions as they stand (#3216), wherever the panel shows
    /// an emote they gave: the first section's count, tint and badge, and the
    /// tint and badge of every other tile on screen.
    func show(_ reactions: ViewerReactions, animated: Bool) {
        given = reactions
        for (index, item) in leading.enumerated() {
            let next = item.given(reactions.times(item.emote.id))
            guard next != item else { continue }
            leading[index] = next
            let cell = collectionView.cellForItem(at: IndexPath(item: index, section: 0)) as? ReactionPanelCell
            cell?.apply(next, animated: animated)
        }
        for case let cell as EmoteTileCell in collectionView.visibleCells {
            cell.showGiven(reactions, animated: animated)
        }
    }

    /// The emote's art at `indexPath`, while it is on screen.
    func tile(at indexPath: IndexPath) -> UIView? {
        let cell = collectionView.cellForItem(at: indexPath)
        return (cell as? ReactionPanelCell)?.slot.tile ?? (cell as? EmoteTileCell)?.tile
    }

    /// The tap's reaction on the tile at `indexPath`, as on the rail: its
    /// count one more and the reacted tint in the first section, the pop
    /// (none under Reduce Motion) and a tick — ❤️'s pop alone, the page's
    /// like playing its own haptic. One per viewer (`toggles`, #3084): the
    /// first section's own tile taken back, as on the rail. Nil for no tile
    /// there.
    @discardableResult
    func react(at indexPath: IndexPath, reducesMotion: Bool, toggles: Bool = false) -> ReactionRailItem? {
        guard sections.indices.contains(indexPath.section),
              sections[indexPath.section].emotes.indices.contains(indexPath.item) else { return nil }
        let emote = sections[indexPath.section].emotes[indexPath.item]
        let item: ReactionRailItem
        let tile: UIView?
        if isLeadingSection(indexPath.section), leading.indices.contains(indexPath.item) {
            item = toggles ? leading[indexPath.item].toggled() : leading[indexPath.item].reacted()
            leading[indexPath.item] = item
            let cell = collectionView.cellForItem(at: indexPath) as? ReactionPanelCell
            cell?.apply(item, animated: !reducesMotion)
            tile = cell?.slot.tile
        } else {
            item = ReactionRailItem(emote: emote, count: nil, isMine: true)
            tile = (collectionView.cellForItem(at: indexPath) as? EmoteTileCell)?.tile
        }
        if !item.isLike { Haptics.play(.tick) }
        if !reducesMotion, item.isMine { tile?.layer.add(ReactionRailView.reactPop(), forKey: "react") }
        return item
    }

    // MARK: - The grid's ends

    /// The grid's offset at `edge`: the same at both when it all fits.
    private func offset(at edge: EmotePanelEdge) -> CGFloat {
        let inset = collectionView.adjustedContentInset
        let top = -inset.top
        guard edge == .bottom else { return top }
        return max(top, collectionView.contentSize.height + inset.bottom - collectionView.bounds.height)
    }

    /// Whether the grid stands at `edge`, or past it: from there a swipe
    /// drives the panel itself (#3088).
    func isScrolled(to edge: EmotePanelEdge) -> Bool {
        let past = collectionView.contentOffset.y - offset(at: edge)
        return edge == .top ? past <= 0.5 : past >= -0.5
    }

    func scrollToTop() {
        collectionView.setContentOffset(CGPoint(x: 0, y: offset(at: .top)), animated: false)
        collectionView.layoutIfNeeded()
    }

    /// The grid stops where it is, its own finger let go.
    func stopScrolling() {
        collectionView.panGestureRecognizer.isEnabled = false
        collectionView.panGestureRecognizer.isEnabled = true
        let offset = min(max(collectionView.contentOffset.y, offset(at: .top)), offset(at: .bottom))
        collectionView.setContentOffset(CGPoint(x: 0, y: offset), animated: false)
    }

    /// A drag let go: pulled far enough past `pullEdge` or flicked past it,
    /// the panel asks to close (`onPullPastEnd`).
    func endDragging(velocity: CGPoint) {
        let past = collectionView.contentOffset.y - offset(at: pullEdge)
        let (overscroll, speed) = pullEdge == .top ? (-past, -velocity.y) : (past, velocity.y)
        guard overscroll > 0 else { return }
        if overscroll >= Self.pullCloseDistance || speed >= Self.pullCloseVelocity {
            onPullPastEnd?()
        }
    }

    // MARK: - The section bar

    /// The embedding's bar, from the panel's own edges — never its safe
    /// area, which moves as the panel grows over the screen's.
    func installSectionStrip(_ embedding: EmotePanelEmbedding) {
        let inset = embedding.barInset
        sectionStrip.translatesAutoresizingMaskIntoConstraints = false
        sectionBarGlass.contentView.alpha = 0
        sectionBarGlass.isUserInteractionEnabled = false
        sectionBarGlass.contentView.addSubview(sectionStrip)
        NSLayoutConstraint.activate([
            collectionView.leadingAnchor.constraint(equalTo: leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: trailingAnchor),
            sectionBarGlass.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset.leading),
            sectionBarGlass.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset.trailing),
            sectionBarGlass.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -inset.bottom),
            sectionBarGlass.heightAnchor.constraint(equalToConstant: Self.barHeight),
            sectionStrip.leadingAnchor.constraint(equalTo: sectionBarGlass.contentView.leadingAnchor),
            sectionStrip.trailingAnchor.constraint(equalTo: sectionBarGlass.contentView.trailingAnchor),
            sectionStrip.topAnchor.constraint(equalTo: sectionBarGlass.contentView.topAnchor),
            sectionStrip.bottomAnchor.constraint(equalTo: sectionBarGlass.contentView.bottomAnchor)
        ])
    }

    /// The bar comes in or goes: its glass materialises (the system's own
    /// appearance for an effect set in an animation).
    ///
    /// ⚠️ NOT AN OPACITY ANIMATION ON THE GLASS: a visual effect view under
    /// a fading alpha renders wrong; setting its effect is the glass's way in.
    func showBar(_ shows: Bool, animated: Bool = true) {
        guard embedding != nil, shows != showsBar else { return }
        showsBar = shows
        let glass = sectionBarGlass
        glass.isUserInteractionEnabled = shows
        // Frosted: the library is glass (#3216).
        let effect = UIBlurEffect(style: .systemThinMaterial)
        let change = {
            glass.effect = shows ? effect : nil
            glass.contentView.alpha = shows ? 1 : 0
        }
        guard animated, window != nil else { return change() }
        UIView.animate(
            withDuration: MotionPace.duration(of: .element, shows ? .arriving : .leaving), delay: 0,
            options: [.curveEaseOut, .allowUserInteraction, .beginFromCurrentState], animations: change
        )
    }

    /// Moves the bar `offset` points down from the panel's foot: onto the
    /// card's edge as the card uncovers the panel.
    func rideBar(by offset: CGFloat) {
        sectionBarGlass.transform = CGAffineTransform(translationX: 0, y: offset)
    }

    /// The first section's title, fading in with the growth.
    func setTitleAlpha(_ alpha: CGFloat) { leadingHeader?.alpha = alpha }

    /// The first section's title's top, in the panel's space, once laid out.
    var leadingTitleTop: CGFloat? {
        guard let header = leadingHeader as? EmoteSectionHeader else { return nil }
        header.layoutIfNeeded()
        return header.label.convert(header.label.bounds, to: self).minY
    }

    private var leadingHeader: UICollectionReusableView? {
        guard isLeadingSection(0) else { return nil }
        return collectionView.supplementaryView(
            forElementKind: UICollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: 0)
        )
    }

    /// Where the tile at `indexPath` stands, in the panel's space, once
    /// laid out; nil off the grid. The first section's as its row is
    /// scrolled.
    func frameOfItem(at indexPath: IndexPath) -> CGRect? {
        if let cell = collectionView.cellForItem(at: indexPath) { return cell.convert(cell.bounds, to: self) }
        guard let attributes = collectionView.layoutAttributesForItem(at: indexPath) else { return nil }
        return collectionView.convert(attributes.frame, to: self)
    }

    /// Scrolls the first section's row to `offset` (#3086): the rail's, as
    /// it grows into the panel, so its emotes stay where they were. Past the
    /// row's end too — the rail's window is a column shorter — so nothing
    /// moves; the row's own scrolling settles it at the next touch.
    func setLeadingRowOffset(_ offset: CGFloat) {
        guard isLeadingSection(0) else { return }
        layoutIfNeeded()
        collectionView.layoutIfNeeded()
        guard let row = leadingRow else { return }
        row.contentOffset = CGPoint(x: max(0, offset) - row.adjustedContentInset.left, y: row.contentOffset.y)
        collectionView.layoutIfNeeded()
    }

    /// How far the first section's row is scrolled; nil when the grid is
    /// scrolled past it.
    var shownLeadingRowOffset: CGFloat? {
        guard let row = leadingRow else { return nil }
        return row.contentOffset.x + row.adjustedContentInset.left
    }

    /// The first section's own scroll view: UIKit hosts an orthogonal
    /// section's cells in one, between them and the grid.
    private var leadingRow: UIScrollView? {
        let cells = collectionView.indexPathsForVisibleItems.filter { $0.section == 0 }
        for indexPath in cells {
            var view = collectionView.cellForItem(at: indexPath)?.superview
            while let current = view, current !== collectionView {
                if let row = current as? UIScrollView { return row }
                view = current.superview
            }
        }
        return nil
    }
}
