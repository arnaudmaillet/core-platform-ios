import Testing
import UIKit
@testable import DesignSystem

/// A person's row is one height whether its second line is there yet or not
/// (#2853, the owner 2026-12-12): the handle or the context ("Following")
/// often lands a beat after the row, and a compact row that grew from 48 to
/// 56 when it did moved the face and pushed every row below down. A compact
/// person row is 56 from its first frame, its name centred until the line
/// arrives, then gliding to the top line; a row that is not a person keeps
/// its 48.
@MainActor
struct PersonRowSteadyHeightTests {
    /// A live list of `rows`, configured at `category`'s text size, as a host
    /// lays them out.
    @MainActor
    private final class List {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        let view: UICollectionView
        var rows: [PersonRowContent]
        private var source: UICollectionViewDiffableDataSource<Int, Int>!

        init(_ rows: [PersonRowContent], density: PersonRowDensity, category: UIContentSizeCategory = .large) {
            self.rows = rows
            view = UICollectionView(
                frame: window.bounds,
                collectionViewLayout: UICollectionViewCompositionalLayout.list(
                    using: UICollectionLayoutListConfiguration(appearance: .plain)
                )
            )
            // The window's text size, and the size the row's fonts and
            // heights are made at: the app keeps the two equal
            // (`TextSizeCeiling`), which a test must not set globally.
            window.traitOverrides.preferredContentSizeCategory = category
            let traits = UITraitCollection(preferredContentSizeCategory: category)
            let registration = UICollectionView.CellRegistration<PersonListCell, Int> { [unowned self] cell, _, index in
                traits.performAsCurrent { cell.configure(with: self.rows[index], trailing: nil, density: density) }
            }
            source = UICollectionViewDiffableDataSource<Int, Int>(collectionView: view) { view, path, index in
                view.dequeueConfiguredReusableCell(using: registration, for: path, item: index)
            }
            var snapshot = NSDiffableDataSourceSnapshot<Int, Int>()
            snapshot.appendSections([0])
            snapshot.appendItems(Array(rows.indices))
            window.addSubview(view)
            window.isHidden = false
            source.apply(snapshot, animatingDifferences: false)
            view.layoutIfNeeded()
            // Once more, in place, now that every cell carries the window's
            // traits: the labels made at init took their size from wherever
            // the cell was dequeued, which in the app is the app's size
            // already (`TextSizeCeiling`) and in a test is not.
            snapshot.reconfigureItems(Array(rows.indices))
            source.apply(snapshot, animatingDifferences: false)
            view.layoutIfNeeded()
        }

        func cell(_ index: Int) -> PersonListCell? {
            view.cellForItem(at: IndexPath(item: index, section: 0)) as? PersonListCell
        }

        var heights: [CGFloat] { rows.indices.compactMap { cell($0)?.frame.height } }

        /// Row `index` now says `row`: the same item, reconfigured in place,
        /// as a host does when a row's context lands.
        func update(_ index: Int, to row: PersonRowContent, animated: Bool = true) {
            rows[index] = row
            var snapshot = source.snapshot()
            snapshot.reconfigureItems([index])
            source.apply(snapshot, animatingDifferences: animated)
            view.layoutIfNeeded()
        }

        func close() { window.isHidden = true }
    }

    nonisolated private static let bare = PersonRowContent(displayName: "lena_klein", handle: "", monogram: "L")
    nonisolated private static let handleOnly = PersonRowContent(
        displayName: "Lena Klein", handle: "lena_klein", monogram: "LK"
    )
    nonisolated private static let contextOnly = PersonRowContent(
        displayName: "lena_klein", handle: "", monogram: "L", context: .following
    )
    nonisolated private static let both = PersonRowContent(
        displayName: "Lena Klein", handle: "lena_klein", monogram: "LK", context: .followerCount(1_240)
    )
    nonisolated private static let query = PersonRowContent(
        displayName: "jjk season", handle: "", monogram: "", subject: .symbol("clock")
    )
    nonisolated private static let hashtag = PersonRowContent(
        displayName: "#jjk", handle: "", monogram: "", subject: .symbol("number")
    )

    private func near(_ height: CGFloat, _ expected: CGFloat) -> Bool { abs(height - expected) < 0.01 }

    // MARK: - The rule

    @Test func aPersonReservesTwoLinesAndTheRestKeepTheirOwn() {
        #expect(PersonRowDensity.compact.reservedLines(1, for: .person) == 2)
        #expect(PersonRowDensity.compact.reservedLines(2, for: .person) == 2)
        #expect(PersonRowDensity.compact.reservedLines(1, for: .symbol("clock")) == 1)
        #expect(PersonRowDensity.standard.reservedLines(1, for: .symbol("clock")) == 2)
    }

    // MARK: - The height

    /// No second line, a handle, a context, both: one height at a given text
    /// size — 56 at the default size, and the text's height at the largest
    /// the app draws (XXXL, `TextSizeCeiling`), where the row grows with it.
    @Test(arguments: [UIContentSizeCategory.large, .extraExtraExtraLarge])
    func aCompactPersonRowIsOneHeightWithOrWithoutItsSecondLine(category: UIContentSizeCategory) {
        let rows = [Self.bare, Self.handleOnly, Self.contextOnly, Self.both]
        let list = List(rows, density: .compact, category: category)
        defer { list.close() }
        let heights = list.heights
        #expect(heights.count == 4)
        let first = heights.first ?? 0
        #expect(heights.allSatisfy { near($0, first) }, "\(heights)")
        if category == .large {
            #expect(near(first, 56), "\(heights)")
        } else {
            #expect(first > 56, "the row did not grow with its text: \(heights)")
            // The type did follow the size (this would pass on frozen fonts).
            let name = UIFont.appFont(forTextStyle: .headline, compatibleWith: UITraitCollection(
                preferredContentSizeCategory: category
            ))
            #expect(list.cell(0)?.debugNameFrame.height ?? 0 >= name.lineHeight - 0.5)
        }
    }

    /// A query, a hashtag: not people, never a second line, 48.
    @Test func aCompactRowThatIsNotAPersonStaysAt48() {
        let list = List([Self.query, Self.hashtag, Self.bare], density: .compact)
        defer { list.close() }
        let heights = list.heights
        #expect(heights.count == 3, "\(heights)")
        #expect(zip(heights, [48, 48, 56] as [CGFloat]).allSatisfy { near($0, $1) }, "\(heights)")
    }

    /// While the line is missing, the name sits in the row's middle — the
    /// face's middle — not on the top line it will take.
    @Test func aPersonWithoutItsSecondLineHasItsNameCentred() throws {
        let list = List([Self.bare], density: .compact)
        defer { list.close() }
        let cell = try #require(list.cell(0))
        #expect(abs(cell.debugNameFrame.midY - cell.bounds.midY) < 0.5, "\(cell.debugNameFrame) in \(cell.bounds)")
        #expect(abs(cell.debugFaceFrame.midY - cell.bounds.midY) < 0.5)
    }

    // MARK: - The line arriving

    /// The context lands on a row already on screen: the same cell, the same
    /// height, the face exactly where it was; the name moves to the top line
    /// and glides there rather than snapping.
    @Test(arguments: [Self.contextOnly, Self.handleOnly, Self.both])
    func theSecondLineArrivesWithoutMovingTheRowOrTheFace(arrived: PersonRowContent) throws {
        let list = List([Self.bare, Self.query], density: .compact)
        defer { list.close() }
        let cell = try #require(list.cell(0))
        let height = cell.frame.height, face = cell.debugFaceFrame, name = cell.debugNameFrame
        let below = try #require(list.cell(1)).frame
        #expect(!cell.debugIsGliding, "a row's first display glided")

        list.update(0, to: arrived)
        let after = try #require(list.cell(0))
        #expect(after === cell, "the reconfigure dequeued another cell")
        #expect(near(after.frame.height, height), "\(height) → \(after.frame.height)")
        #expect(after.debugFaceFrame == face, "the face moved: \(face) → \(after.debugFaceFrame)")
        #expect(list.cell(1)?.frame == below, "the row below moved")
        #expect(after.debugNameFrame.minY < name.minY - 1, "the name did not move to the top line")
        #expect(after.debugIsGliding, "the name snapped")

        // And back: a line that goes glides the name back to the centre.
        list.update(0, to: Self.bare)
        #expect(near(after.frame.height, height))
        #expect(after.debugFaceFrame == face)
        #expect(abs(after.debugNameFrame.minY - name.minY) < 0.01)
    }

    /// A fresh row and a recycled one never glide: only a row the viewer is
    /// already looking at does.
    @Test func aRecycledRowDoesNotGlide() throws {
        let list = List([Self.bare], density: .compact)
        defer { list.close() }
        let cell = try #require(list.cell(0))
        cell.prepareForReuse()
        cell.configure(with: Self.both, trailing: nil, density: .compact)
        cell.layoutIfNeeded()
        #expect(!cell.debugIsGliding, "a recycled row glided from its previous person's layout")
    }

    /// A reconfigure that keeps the line count (a picture, a new count) moves
    /// nothing.
    @Test func aReconfigureThatKeepsTheLinesDoesNotGlide() throws {
        let list = List([Self.both], density: .compact)
        defer { list.close() }
        let cell = try #require(list.cell(0))
        list.update(0, to: PersonRowContent(
            displayName: "Lena Klein", handle: "lena_klein", monogram: "LK", context: .following
        ))
        #expect(!cell.debugIsGliding)
    }

    /// The standard rows already stand on one pitch: the same glide, the same
    /// still face.
    @Test func aStandardPersonRowKeepsItsHeightAndFaceToo() throws {
        let list = List([Self.bare], density: .standard)
        defer { list.close() }
        let cell = try #require(list.cell(0))
        let face = cell.debugFaceFrame
        #expect(near(cell.frame.height, 72))
        list.update(0, to: Self.contextOnly)
        #expect(near(cell.frame.height, 72))
        #expect(cell.debugFaceFrame == face)
    }
}
