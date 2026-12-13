import Testing
import UIKit
@testable import DesignSystem

/// The shared person row's two named densities (#2853): `compact` for
/// Search's resting and typing lists (TikTok's search list: a 40 pt slot,
/// 56 pt person rows, 48 pt one-line rows for the rest, a 32 pt glyph disc), and
/// `standard`, every other people list, unchanged (#2420: 56 / 72).
@MainActor
struct PersonRowDensityTests {
    private func traits(_ size: UIContentSizeCategory) -> UITraitCollection {
        UITraitCollection(preferredContentSizeCategory: size)
    }

    // MARK: - The metrics

    @Test func compactIsA40PointSlotWithA32PointGlyphDisc() {
        #expect(PersonRowDensity.compact.slot == 40)
        #expect(PersonRowDensity.compact.glyphDisc == 32)
        #expect(PersonRowDensity.compact.textGap == 12)
    }

    @Test func compactRowsAre48ForOneLineAnd56ForTwo() {
        #expect(PersonRowDensity.compact.rowHeight(lines: 1, compatibleWith: traits(.large)) == 48)
        #expect(PersonRowDensity.compact.rowHeight(lines: 2, compatibleWith: traits(.large)) == 56)
    }

    /// #2420's numbers, untouched: a 56 pt face in a 72 pt row, every row
    /// on the one pitch, the 16 pt gap to the text.
    @Test func standardIsUnchanged() {
        #expect(PersonRowDensity.standard.slot == 56)
        #expect(PersonRowDensity.standard.glyphDisc == 56)
        #expect(PersonRowDensity.standard.textGap == 16)
        #expect(PersonRowDensity.standard.rowHeight(lines: 1, compatibleWith: traits(.large)) == 72)
        #expect(PersonRowDensity.standard.rowHeight(lines: 2, compatibleWith: traits(.large)) == 72)
        #expect(MonogramAvatarView.rowDiameter == PersonRowDensity.standard.slot)
        #expect(PersonListCell.comfortableRowHeight == PersonRowDensity.standard.rowHeight(lines: 2))
    }

    /// At the larger text sizes the type outgrows the slot and a compact row
    /// grows with it, as a standard one does: it never crops its text.
    @Test(arguments: [1, 2])
    func aCompactRowGrowsWithItsText(lines: Int) {
        let size = traits(.accessibilityExtraExtraExtraLarge)
        let height = PersonRowDensity.compact.rowHeight(lines: lines, compatibleWith: size)
        let text = PersonRowDensity.textHeight(lines: lines, compatibleWith: size)
        #expect(height > (lines == 1 ? 48 : 56), "the row did not grow with its text")
        #expect(height >= text + PersonRowDensity.compact.textMargin * 2, "the row is shorter than its text")
    }

    // MARK: - The row, laid out

    /// On the point, not a pixel or two over: a label rounds its height up to
    /// the pixel, and margins worked out from the fonts' line heights landed
    /// rows at 72.33 / 72.67 and 48.33 / 56.67 on a 3× screen.
    private func lands(_ heights: [CGFloat], on expected: [CGFloat]) -> Bool {
        heights.count == expected.count && zip(heights, expected).allSatisfy { abs($0 - $1) < 0.01 }
    }

    /// Rows of each kind in a real list, as a host lays them out.
    private func rowHeights(
        _ rows: [PersonRowContent], density: PersonRowDensity
    ) -> (heights: [CGFloat], cells: [PersonListCell]) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        let list = UICollectionView(
            frame: window.bounds,
            collectionViewLayout: UICollectionViewCompositionalLayout.list(
                using: UICollectionLayoutListConfiguration(appearance: .plain)
            )
        )
        let registration = UICollectionView.CellRegistration<PersonListCell, Int> { cell, _, index in
            cell.configure(with: rows[index], trailing: nil, density: density)
        }
        let source = UICollectionViewDiffableDataSource<Int, Int>(collectionView: list) { view, path, index in
            view.dequeueConfiguredReusableCell(using: registration, for: path, item: index)
        }
        var snapshot = NSDiffableDataSourceSnapshot<Int, Int>()
        snapshot.appendSections([0])
        snapshot.appendItems(Array(rows.indices))
        source.apply(snapshot, animatingDifferences: false)
        window.addSubview(list)
        window.isHidden = false
        list.layoutIfNeeded()
        let cells = rows.indices.compactMap { list.cellForItem(at: IndexPath(item: $0, section: 0)) as? PersonListCell }
        window.isHidden = true
        return (cells.map(\.frame.height), cells)
    }

    private let query = PersonRowContent(displayName: "jjk season", handle: "", monogram: "", subject: .symbol("clock"))
    private let person = PersonRowContent(displayName: "Ada Lovelace", handle: "ada", monogram: "AL")
    private let personOneLine = PersonRowContent(displayName: "ada", handle: "", monogram: "A")

    /// A person is 56 with or without a second line (#2853, the owner
    /// 2026-12-12; `PersonRowSteadyHeightTests`); a query is 48.
    @Test func aCompactListLaysQueriesAt48AndPeopleAt56() {
        let (heights, cells) = rowHeights([query, person, personOneLine], density: .compact)
        #expect(lands(heights, on: [48, 56, 56]), "\(heights)")
        // One slot, one text margin, whatever the row holds.
        #expect(cells.map(\.debugSlot) == [40, 40, 40])
        #expect(cells.map(\.debugTextGap) == [12, 12, 12])
    }

    @Test func aStandardListKeepsEveryRowAt72() {
        let (heights, cells) = rowHeights([query, person, personOneLine], density: .standard)
        #expect(lands(heights, on: [72, 72, 72]), "\(heights)")
        #expect(cells.map(\.debugSlot) == [56, 56, 56])
        #expect(cells.map(\.debugTextGap) == [16, 16, 16])
    }

    /// A face fills the compact slot; a glyph's disc is 32, centred in it.
    @Test func aCompactGlyphDiscIs32CentredInThe40Slot() {
        let host = MonogramAccessoryHost()
        host.setDensity(.compact)
        host.setSymbol("clock")
        host.layoutIfNeeded()
        let disc = host.subviews.compactMap { $0 as? MonogramAvatarView }.first
        #expect(host.frame.size == CGSize(width: 40, height: 40))
        #expect(disc?.frame == CGRect(x: 4, y: 4, width: 32, height: 32))

        host.setMonogram("AL")
        host.layoutIfNeeded()
        #expect(disc?.frame == CGRect(x: 0, y: 0, width: 40, height: 40))
    }

    /// Search's Suggested bones stand on the loaded compact person row: a
    /// 40 pt face, 8 pt above and below, 56 pt — no jump when the rows land.
    @Test func aCompactSkeletonRowMatchesTheLoadedRow() {
        let cell = PersonSkeletonCell(frame: CGRect(x: 0, y: 0, width: 440, height: 100))
        cell.configure(at: 0, density: .compact)
        let height = cell.contentView.systemLayoutSizeFitting(
            CGSize(width: 440, height: 0),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        ).height
        #expect(cell.debugAvatarSide == 40)
        #expect(height == PersonRowDensity.compact.rowHeight(lines: 2, compatibleWith: traits(.large)))
        // A person row's one height, second line or not (#2853, 2026-12-12).
        #expect(height == 56)

        cell.configure(at: 0)
        #expect(cell.debugAvatarSide == 56, "a recycled bone kept the compact face")
    }
}
