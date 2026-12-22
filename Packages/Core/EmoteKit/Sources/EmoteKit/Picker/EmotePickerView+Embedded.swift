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

    public init(rail: ReactionRailLayout, leadingTitle: String) {
        self.rail = rail
        self.leadingTitle = leadingTitle
    }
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
extension EmotePickerView {
    /// The panel outside the keyboard, cut and led as `embedding` says.
    public convenience init(engine: EmoteEngine, embedding: EmotePanelEmbedding) {
        self.init(engine: engine, heights: .shared, embedding: embedding)
    }

    /// The first section's mark on the section bar: a post's reactions are
    /// its comments today (#3075).
    static let leadingSymbol = AppSymbol.comment.rawValue
    /// A downward swipe at the top closes past this overscroll…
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
        return cell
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
    func setLike(count: Int?, isMine: Bool) {
        guard let index = leading.firstIndex(where: \.isLike) else { return }
        let item = leading[index].liked(count: count, isMine: isMine)
        guard item != leading[index] else { return }
        leading[index] = item
        let cell = collectionView.cellForItem(at: IndexPath(item: index, section: 0)) as? ReactionPanelCell
        cell?.apply(item, animated: window != nil)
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

    /// Whether the grid stands at its top: a swipe down from here closes
    /// the reaction panel in step with the finger (#3088).
    var isScrolledToTop: Bool {
        collectionView.contentOffset.y <= -collectionView.adjustedContentInset.top + 0.5
    }

    /// A drag let go: past the top, pulled far enough or flicked down, the
    /// panel asks to close (`onPullDownAtTop`).
    func endDragging(velocity: CGPoint) {
        let overscroll = -(collectionView.contentOffset.y + collectionView.adjustedContentInset.top)
        guard overscroll > 0 else { return }
        if overscroll >= Self.pullCloseDistance || velocity.y <= -Self.pullCloseVelocity {
            onPullDownAtTop?()
        }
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

    /// How far the first section's row is scrolled.
    var leadingRowOffset: CGFloat {
        guard let row = leadingRow else { return 0 }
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
