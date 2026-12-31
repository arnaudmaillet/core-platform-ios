import UIKit

/// A grid's layout that says how round its tiles are.
@MainActor
public protocol PostGridTileRounding {
    var tileCornerRadius: CGFloat { get }
}

/// The media wall's layout (#3244): `MediaWallGrid`'s places, drawn at three
/// columns to the screen, on a canvas wide and tall enough for the whole visit.
///
/// ⚠️ THE CANVAS NEVER GROWS AND NEVER MOVES. The wall grows upwards and to the
/// left as well: making its content larger there would shift every offset under
/// a finger. The canvas is fixed, and the host lets the viewer scroll over
/// `reach` alone (`MediaWallScroll`).
public final class MediaWallLayout: UICollectionViewLayout, PostGridTileRounding {
    /// Between two tiles.
    public static let gap: CGFloat = 2
    /// Bare tiles, edge to edge (#3244).
    public let tileCornerRadius: CGFloat = 0
    /// How many rows the canvas holds above the first post, and below it.
    private static let rowsEachWay = 600

    private var frames: [CGRect] = []
    private var bands: [Int: [Int]] = [:]
    private var laid: (count: Int, width: CGFloat, vacated: Set<Int>) = (0, 0, [])
    /// The ranks of the posts that left the wall: their places stay empty, or
    /// every post after them would move. Set just before the posts are given.
    public var vacated: Set<Int> = []
    /// The posts were laid again: the wall may reach farther.
    public var onLaid: (() -> Void)?
    /// The places filled without a hole; the first screen's under one.
    public private(set) var whole: MediaWallGrid.Extent?

    /// A tile and its gap: three of them and two gaps make the screen's width.
    public private(set) var pitch = CGSize.zero

    override public func prepare() {
        super.prepare()
        guard let collectionView, collectionView.bounds.width > 0 else { return }
        let count = collectionView.numberOfSections > 0 ? collectionView.numberOfItems(inSection: 0) : 0
        let width = collectionView.bounds.width
        guard laid != (count, width, vacated) else { return }
        laid = (count, width, vacated)
        let tile = (width - 2 * Self.gap) / 3
        pitch = CGSize(width: tile + Self.gap, height: tile * 4 / 3 + Self.gap)
        let places = MediaWallGrid.places(for: count + vacated.count, pitch: pitch)
        whole = places.whole
        frames = places.slots.indices.filter { !vacated.contains($0) }.map { frame(of: places.slots[$0]) }
        bands = [:]
        for (index, frame) in frames.enumerated() {
            for band in Self.bands(of: frame) { bands[band, default: []].append(index) }
        }
        // Once this pass is over: it cannot change the insets from inside.
        DispatchQueue.main.async { [weak self] in self?.onLaid?() }
    }

    override public var collectionViewContentSize: CGSize {
        CGSize(
            width: CGFloat(2 * columnsEachWay + 1) * pitch.width - (pitch.width > 0 ? Self.gap : 0),
            height: CGFloat(2 * Self.rowsEachWay + 1) * pitch.height
        )
    }

    /// The widest the wall gets, to each side of the first post's column.
    private var columnsEachWay: Int { 1 + 3 * MediaWallGrid.sidesAtMost }

    // MARK: - Where things are

    /// The x of the screen's left edge at the rest whose left column is `column`.
    public func offsetX(ofRest column: Int) -> CGFloat { CGFloat(column + columnsEachWay) * pitch.width }

    /// The first post's centre, in the canvas.
    public var middle: CGPoint {
        let frame = frame(of: .init(column: 0, row: 0, span: 1))
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    /// What the viewer may scroll over: the filled block, the first screen's
    /// while even that is not full.
    public var reach: CGRect {
        let extent = whole ?? MediaWallGrid.extent(atStage: 0)
        let first = frame(of: .init(column: extent.columns.lowerBound, row: extent.rows.lowerBound, span: 1))
        let last = frame(of: .init(column: extent.columns.upperBound, row: extent.rows.upperBound, span: 1))
        return first.union(last)
    }

    /// The widest `reach` gets: what is past its sides is never loaded.
    public var farthest: CGRect {
        CGRect(x: 0, y: 0, width: collectionViewContentSize.width, height: collectionViewContentSize.height)
    }

    /// The rests a side swipe goes through, left to right.
    public var rests: [Int] { MediaWallGrid.rests(in: whole ?? MediaWallGrid.extent(atStage: 0)) }

    private func frame(of slot: MediaWallGrid.Slot) -> CGRect {
        let span = CGFloat(slot.span)
        return CGRect(
            x: CGFloat(slot.column + columnsEachWay) * pitch.width,
            y: CGFloat(slot.row + Self.rowsEachWay) * pitch.height,
            width: span * pitch.width - Self.gap, height: span * pitch.height - Self.gap
        )
    }

    // MARK: - UICollectionViewLayout

    private static let bandHeight: CGFloat = 1_000
    private static func bands(of rect: CGRect) -> ClosedRange<Int> {
        Int((rect.minY / bandHeight).rounded(.down))...Int((rect.maxY / bandHeight).rounded(.down))
    }

    override public func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        guard !frames.isEmpty, !rect.isNull, !rect.isInfinite else { return [] }
        var found: Set<Int> = []
        for band in Self.bands(of: rect) { found.formUnion(bands[band] ?? []) }
        return found.sorted().filter { frames[$0].intersects(rect) }.compactMap {
            layoutAttributesForItem(at: IndexPath(item: $0, section: 0))
        }
    }

    override public func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        guard frames.indices.contains(indexPath.item) else { return nil }
        let attributes = UICollectionViewLayoutAttributes(forCellWith: indexPath)
        attributes.frame = frames[indexPath.item]
        return attributes
    }

    override public func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
        newBounds.width != laid.width
    }
}
