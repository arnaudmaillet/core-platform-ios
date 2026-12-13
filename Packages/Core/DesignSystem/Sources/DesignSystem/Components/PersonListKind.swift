import UIKit

/// What a vertical list of people, queries or hashtags IS, declared once by
/// the list (#2902). Everything that follows from it is decided here: the
/// rows' density, the section header, the separators, the skeleton rows and
/// where the empty state stands.
///
/// ⚠️ **A LIST DECLARES ITS KIND ONCE; A ROW NEVER MEASURES ITSELF PER HOST.**
/// The rows come from the kind's `rowRegistration`, which lays every cell it
/// makes out to the kind before the host's handler runs, so the handler
/// passes the row's content and its one trailing slot (`PersonRowTrailing`)
/// and nothing about its size. Two kinds, two densities: a screen never picks
/// a height or a third density.
///
/// - `people` — a list where the person is the content (followers, a picker,
///   a list of blocked accounts): `PersonRowDensity.standard`, the 56 pt face
///   in a 72 pt row (#2420).
/// - `shortcuts` — Search's resting and typing lists (#2853): scanned, not
///   read, so `PersonRowDensity.compact`.
///
/// A list inside a grouped form (Settings' account lists, a channel's join
/// requests) keeps the form's own layout — its card, its hairlines, its
/// footers — and takes the rows, the skeleton and the trailing slot from
/// here: the form is not a list of items, the rows in it are.
public enum PersonListKind: Equatable, Sendable, CaseIterable {
    case people
    case shortcuts

    /// How tightly the rows are packed.
    public var density: PersonRowDensity {
        switch self {
        case .people: .standard
        case .shortcuts: .compact
        }
    }

    /// No hairlines between the rows, in either kind (#2420): every row
    /// already reads as its own object — a face, a name, a handle — and the
    /// rules drew a grid round content that did not need one.
    public var showsSeparators: Bool { false }

    /// The loading rows stand at the loaded rows' density, so nothing jumps
    /// when they land (#2853).
    public var skeletonDensity: PersonRowDensity { density }

    /// Where the list says it has nothing.
    public var emptyState: PersonListEmptyState {
        switch self {
        case .people: .inList
        case .shortcuts: .sectionLeaves
        }
    }

    /// The list's section: plain, no hairlines, the shared header when
    /// `headed`; the first section's header flush with the top of the list,
    /// every later one the app's section gap below the rows above it.
    ///
    /// `footed`: a paging spinner closes the section while a page is on its
    /// way. Returned as a configuration so a host can add its swipe actions.
    @MainActor
    public func listConfiguration(
        section index: Int = 0, headed: Bool = false, footed: Bool = false, traits: UITraitCollection? = nil
    ) -> UICollectionLayoutListConfiguration {
        var configuration = UICollectionLayoutListConfiguration(appearance: .plain)
        configuration.showsSeparators = showsSeparators
        configuration.headerMode = headed ? .supplementary : .none
        configuration.footerMode = footed ? .supplementary : .none
        if headed {
            // That padding is what separates a header from the rows above
            // it; at the top of the list there is nothing above to separate
            // from, and the gap only pushed the first title down.
            configuration.headerTopPadding = index == 0
                ? 0
                : SectionHeaderPillButton.sectionGap(traits: traits ?? UITraitCollection.current)
        }
        return configuration
    }

    /// `listConfiguration` as a compositional layout's section.
    @MainActor
    public func section(
        at index: Int, headed: Bool = false, footed: Bool = false, environment: any NSCollectionLayoutEnvironment
    ) -> NSCollectionLayoutSection {
        NSCollectionLayoutSection.list(
            using: listConfiguration(
                section: index, headed: headed, footed: footed, traits: environment.traitCollection
            ),
            layoutEnvironment: environment
        )
    }

    /// The rows of a list of this kind. Every cell it makes is laid out to
    /// the kind before `handler` configures it: the handler gives the row its
    /// content and its trailing slot, never a density or a height.
    @MainActor
    public func rowRegistration<Item>(
        of _: Item.Type = Item.self, handler: @escaping @MainActor (PersonListCell, IndexPath, Item) -> Void
    ) -> UICollectionView.CellRegistration<PersonListCell, Item> {
        UICollectionView.CellRegistration { cell, indexPath, item in
            cell.kind = self
            handler(cell, indexPath, item)
        }
    }

    /// The loading rows of a list of this kind, at its density, wearing the
    /// loaded rows' trailing furniture (`trailing`). Laid out before any
    /// animation sees them (#717): their bones are sized off the text
    /// column's width, and an insertion animated from nothing grew them in
    /// front of the viewer.
    @MainActor
    public func skeletonRegistration(
        trailing: PersonListSkeletonView.Trailing = .none
    ) -> UICollectionView.CellRegistration<PersonSkeletonCell, Int> {
        UICollectionView.CellRegistration { cell, _, index in
            cell.kind = self
            cell.configure(at: index, trailing: trailing)
            UIView.performWithoutAnimation { cell.layoutIfNeeded() }
        }
    }

    /// The section headers of a list of this kind: the app's pinned title
    /// pill, with an optional trailing action ("Clear all"). `header` names
    /// the section at `indexPath`; nil draws no title.
    @MainActor
    public func headerRegistration(
        _ header: @escaping @MainActor (IndexPath) -> PersonListHeader?
    ) -> UICollectionView.SupplementaryRegistration<PersonListHeaderView> {
        UICollectionView.SupplementaryRegistration(elementKind: UICollectionView.elementKindSectionHeader) {
            view, _, indexPath in
            view.configure(header(indexPath))
        }
    }
}

/// Where a list of people, queries or hashtags says it has nothing.
public enum PersonListEmptyState: Equatable, Sendable {
    /// In the list's own place: the platform's content-unavailable view, or
    /// the screen's status view, centred in what the keyboard leaves. A list
    /// of people with no one in it says so.
    case inList
    /// Nowhere: a list of shortcuts with nothing in it is a section that
    /// leaves, its header with it, and the list closes up (Search's Recent,
    /// #2853).
    case sectionLeaves
}

/// A section's header in a list of people, queries or hashtags: its title,
/// and an optional action on the trailing edge.
public struct PersonListHeader {
    public var title: String?
    /// The trailing action ("Clear all"), nil for none.
    public var action: Action?
    /// A tap on the title itself (the inbox's search scrolls to its
    /// section); nil for none.
    public var onTitleTap: (() -> Void)?

    public struct Action {
        public var title: String
        public var handler: () -> Void

        public init(title: String, handler: @escaping () -> Void) {
            self.title = title
            self.handler = handler
        }
    }

    public init(title: String?, action: Action? = nil, onTitleTap: (() -> Void)? = nil) {
        self.title = title
        self.action = action
        self.onTitleTap = onTitleTap
    }
}
