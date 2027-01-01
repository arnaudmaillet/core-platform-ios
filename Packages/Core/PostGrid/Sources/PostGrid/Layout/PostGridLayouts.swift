import DesignSystem
import UIKit

/// The 1-column timeline shape (Activity, Short): rows self-size to
/// their content, with reading margins instead of the grid's full bleed.
public enum PostGridListLayout {
    /// The element kind a sectioned list's header is registered and dequeued
    /// under. Stated here, beside the layout that asks for it, so a host cannot
    /// register one string and supply another.
    public static let headerElementKind = "PostGridListLayout.header"

    /// The page's reading margin: where the tiles, Discover's paired cards
    /// and the shelves start, and where a row's words stand (`rowInset` plus
    /// the row's own content inset). Stated once so a surface that
    /// interleaves other content with these rows (`DiscoverListLayout`) lines
    /// it up rather than guessing.
    public static let sideMargin: CGFloat = 16

    /// The gap between two CARDS: Discover's paired cards, side by side and
    /// row to row (`DiscoverListLayout.pairGutter`). It was the cards style's
    /// gap between two rows, which the rows no longer have (#2290); the
    /// pairs kept it, so the value stays as it was. The rows' own gap is
    /// `rowSpacing`.
    public static let cardSpacing: CGFloat = 10

    /// A row's inset from the screen's edge (#2243): the page's side margin
    /// less the row's own content inset (`PostGridListRowCell.contentInset`,
    /// 12), so the row's words, its author and a media row's preview stand on
    /// the page's margin — 16pt, the tiles' edge — while the row itself (its
    /// press wash) runs nearly edge to edge. Written as a number because the
    /// cell's static is the main actor's; `ListRowStyleTests` holds the two
    /// together.
    ///
    /// ⚠️ THE ROW'S OWN INSETS DO NOT MOVE, and that is why the section's do.
    /// The cell's 12pt is shared with the post's page, the shelves' cards and
    /// every window's geometry; narrowing the section instead leaves all of
    /// that untouched.
    public static let rowInset: CGFloat = 4

    /// The gap between two rows (#2243): their hairline sits in its middle
    /// (`PostGridListRowCell.separatorOffset`), so each post gets half of it
    /// as air on top of its own padding — 16pt above the author band, 18pt
    /// under the closing line. The line does the separating.
    public static let rowSpacing: CGFloat = 8

    /// The bottom inset of a HEADED section: `Spacing.section` from its last
    /// row to the next header's title LINE, less the room that header holds
    /// above its line (`SectionHeaderPillButton.inlineTitleTop`). Its rows
    /// start `Spacing.sectionTitle` under the line — the header's half of the
    /// rule, which it keeps on its own. `SectionHeaderPillButton.sectionGap`,
    /// the one the inbox's and the search screen's lists leave too.
    @MainActor
    public static func sectionGap(traits: UITraitCollection) -> CGFloat {
        SectionHeaderPillButton.sectionGap(traits: traits)
    }

    /// Headers FLOAT over the rows rather than pushing them down: the header is
    /// a capsule, not a band, and a pinned capsule reads as an object sitting on
    /// the list — the same treatment the inbox's plain tables give theirs.
    ///
    /// `hasHeader` is asked PER SECTION, not set once for the layout, because
    /// whether a list is titled at all is content-dependent: a list with
    /// nothing new in it is one unlabelled run of rows, and a layout that
    /// reserved header space anyway would leave a gap above the first row that
    /// no header ever fills. Nil means no section is titled.
    ///
    /// The rows stand `rowInset` from the screen's edges, `rowSpacing`
    /// apart (#2243).
    public static func layout(
        hasHeader: (@MainActor (Int) -> Bool)? = nil
    ) -> UICollectionViewCompositionalLayout {
        UICollectionViewCompositionalLayout { index, environment in
            let isHeaded = hasHeader?(index) == true
            let item = NSCollectionLayoutItem(layoutSize: .init(
                widthDimension: .fractionalWidth(1),
                heightDimension: .estimated(88)
            ))
            let group = NSCollectionLayoutGroup.vertical(
                layoutSize: .init(
                    widthDimension: .fractionalWidth(1),
                    heightDimension: .estimated(88)
                ),
                subitems: [item]
            )
            let section = NSCollectionLayoutSection(group: group)
            section.interGroupSpacing = rowSpacing
            // The margin that separates two sections is on the TRAILING edge of
            // the one above, never the leading edge of the one below.
            //
            // ⚠️ A top inset does not do this, and looks like it should. It was
            // tried: `supplementariesFollowContentInsets` defaults to true, so a
            // top inset reads as if it will carry the header down with the rows —
            // and measured in-sim it moved the ROWS 15pt and left the header
            // exactly where it was, opening the gap *under* the pill instead of
            // above it. The pill went on crowding the card it was supposed to be
            // separated from. A pinned boundary item resolves its own position
            // against the section's content, not against the inset.
            //
            // A bottom inset has no such ambiguity: it is space after the last
            // row, which is precisely where the separation belongs. It also
            // leaves the FIRST header flush under the navigation bar's tab
            // capsule — there is nothing above it to be separated from, and a
            // gap there reads as the screen failing to fill.
            //
            // Only for a HEADED section. The profile gallery hosts this same
            // layout as a non-scrolling self-sizing grid, where a trailing
            // margin is height it did not ask for — and so is a list that
            // CAN be sectioned but currently is one unlabelled run (the place
            // page's Activity list, the pushed Following list with nothing
            // new): asked per section, it gets no stray band at its foot.
            //
            // HOW MUCH: the app's one section gap (`Spacing.section`,
            // 2026-09-30) — from this section's last row to the next title's
            // LINE — less what the next header holds above that line
            // (`sectionGap`). The sound sheet and For You's rows keep the same
            // distance through their own bars, the inbox's tables through
            // their footers.
            section.contentInsets = NSDirectionalEdgeInsets(
                top: 0,
                leading: rowInset,
                bottom: isHeaded ? sectionGap(traits: environment.traitCollection) : 0,
                trailing: rowInset
            )
            if isHeaded {
                let header = NSCollectionLayoutBoundarySupplementaryItem(
                    layoutSize: .init(
                        widthDimension: .fractionalWidth(1),
                        heightDimension: .estimated(44)
                    ),
                    elementKind: headerElementKind,
                    alignment: .top
                )
                header.pinToVisibleBounds = true
                // Above the cells, or the rows scrolling under a glass capsule
                // would draw on top of it.
                header.zIndex = 2
                header.contentInsets = headerInsets
                section.boundarySupplementaryItems = [header]
            }
            return section
        }
    }

    /// A run's section title's own side insets: what keeps the title on the
    /// page's margin although the section's insets narrowed to `rowInset`
    /// (#2243) — a title follows its section's insets. Horizontal only: the
    /// title's height is estimated, and an inset on an estimated axis is
    /// ignored.
    public static var headerInsets: NSDirectionalEdgeInsets {
        let extra = sideMargin - rowInset
        return NSDirectionalEdgeInsets(top: 0, leading: extra, bottom: 0, trailing: extra)
    }
}
