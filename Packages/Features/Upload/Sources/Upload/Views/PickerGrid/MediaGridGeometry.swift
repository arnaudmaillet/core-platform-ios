import UIKit

/// Where every tile of an album stands at one level: pure arithmetic, so the
/// grid, the two grids of a pinch (#3163) and a test all read the same places.
///
/// Rows of squares are computed; one photo per row keeps a running total of the
/// heights, which is what a lookup in an album of several thousand needs.
struct MediaGridGeometry {
    /// ⚠️ ONE NUMBER FOR BOTH GAPS. The space around the grid and the space
    /// between two tiles are the same measurement, so a tile is never closer to
    /// its neighbour than it is to the edge — which is what makes a grid read as
    /// a grid rather than as a block that has been nudged.
    /// ⚠️ **DELIBERATELY TINY.** At `Spacing.sm` the grid read as a set of
    /// separated cards; a library is a contact sheet, and the pictures are the
    /// subject, not the spaces between them. Because this ONE number is both the
    /// margin and the gutter, shrinking it closes the screen edges by exactly as
    /// much as it closes the gaps — which is what keeps it uniform.
    static let gutter: CGFloat = 2

    /// Three tiles and FOUR gaps: one at each edge and one between each pair,
    /// and likewise at the other levels. Cut on a pixel: at five per row whole
    /// points would leave a visible strip on the right.
    static func tileSide(
        forWidth width: CGFloat, level: MediaGridLevel = .initial, displayScale: CGFloat = 1
    ) -> CGFloat {
        let columns = CGFloat(level.columns)
        let gaps = gutter * (columns + 1)
        let scale = max(displayScale, 1)
        return max(((width - gaps) / columns * scale).rounded(.down) / scale, 40)
    }

    let level: MediaGridLevel
    let width: CGFloat
    let count: Int
    /// A tile's width, and its height too except where whole photos are shown.
    let side: CGFloat

    private let isMirrored: Bool
    /// One per row only: each photo's top, and after the last one its bottom.
    private let tops: [CGFloat]

    private var gutter: CGFloat { Self.gutter }
    private var pitch: CGFloat { side + gutter }

    /// - Parameter aspects: each photo's width over its height, in album order.
    init(
        level: MediaGridLevel, width: CGFloat, aspects: [CGFloat],
        displayScale: CGFloat = 1, isMirrored: Bool = false
    ) {
        self.level = level
        self.width = width
        self.isMirrored = isMirrored
        count = aspects.count
        let side = Self.tileSide(forWidth: width, level: level, displayScale: displayScale)
        self.side = side
        guard level.showsWholePhotos else {
            tops = []
            return
        }
        let gutter = Self.gutter
        var tops: [CGFloat] = []
        tops.reserveCapacity(aspects.count + 1)
        var y = gutter
        for aspect in aspects {
            tops.append(y)
            y += Self.height(ofWidth: side, aspect: aspect, displayScale: displayScale) + gutter
        }
        tops.append(y)
        self.tops = tops
    }

    /// A whole photo's height, on a pixel. Never nothing: a picture with no
    /// known shape is square, and the longest panorama still has a line.
    static func height(ofWidth width: CGFloat, aspect: CGFloat, displayScale: CGFloat) -> CGFloat {
        guard aspect > 0, aspect.isFinite else { return width }
        let scale = max(displayScale, 1)
        return max((width / aspect * scale).rounded() / scale, 1)
    }

    private var rows: Int { (count + level.columns - 1) / level.columns }

    var contentHeight: CGFloat {
        guard count > 0 else { return 0 }
        if level.showsWholePhotos { return tops[count] }
        return gutter + CGFloat(rows) * pitch
    }

    func frame(at index: Int) -> CGRect {
        if level.showsWholePhotos {
            return CGRect(x: gutter, y: tops[index], width: side, height: tops[index + 1] - tops[index] - gutter)
        }
        let column = index % level.columns
        let slot = isMirrored ? level.columns - 1 - column : column
        return CGRect(
            x: gutter + CGFloat(slot) * pitch,
            y: gutter + CGFloat(index / level.columns) * pitch,
            width: side, height: side
        )
    }

    /// The tiles whose rows cross these heights.
    func indexes(from top: CGFloat, to bottom: CGFloat) -> Range<Int> {
        guard count > 0, bottom > top else { return 0..<0 }
        let first = row(at: top)
        let last = row(at: bottom)
        let start = min(first * level.columns, count)
        let end = min((last + 1) * level.columns, count)
        return start..<max(start, end)
    }

    /// The tile nearest a point of the album.
    func index(nearest point: CGPoint) -> Int? {
        guard count > 0 else { return nil }
        guard !level.showsWholePhotos else { return row(at: point.y) }
        let slot = min(max(Int(((point.x - gutter) / pitch).rounded(.down)), 0), level.columns - 1)
        let column = isMirrored ? level.columns - 1 - slot : slot
        return min(row(at: point.y) * level.columns + column, count - 1)
    }

    /// The row at this height, the first and the last standing for all beyond.
    private func row(at y: CGFloat) -> Int {
        guard level.showsWholePhotos else {
            return min(max(Int(((y - gutter) / pitch).rounded(.down)), 0), max(rows - 1, 0))
        }
        // The last photo whose top is at or above `y`.
        var low = 0
        var high = count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if tops[middle] <= y { low = middle } else { high = middle - 1 }
        }
        return low
    }
}

/// The album's grid at rest, laid out by `MediaGridGeometry`.
final class MediaGridLayout: UICollectionViewLayout {
    var level: MediaGridLevel {
        didSet { if level != oldValue { invalidate() } }
    }
    /// Each photo's width over its height, in album order.
    var aspects: [CGFloat] = [] {
        didSet { invalidate() }
    }

    private var cached: MediaGridGeometry?

    init(level: MediaGridLevel) {
        self.level = level
        super.init()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func invalidate() {
        cached = nil
        invalidateLayout()
    }

    /// The album at `level`, at the grid's width.
    func geometry(at level: MediaGridLevel) -> MediaGridGeometry {
        let view = collectionView
        return MediaGridGeometry(
            level: level, width: view?.bounds.width ?? 0, aspects: aspects,
            displayScale: view?.traitCollection.displayScale ?? 1,
            isMirrored: view?.effectiveUserInterfaceLayoutDirection == .rightToLeft
        )
    }

    var geometry: MediaGridGeometry {
        if let cached, cached.width == collectionView?.bounds.width { return cached }
        let made = geometry(at: level)
        cached = made
        return made
    }

    override var collectionViewContentSize: CGSize {
        CGSize(width: geometry.width, height: geometry.contentHeight)
    }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        itemRange(in: rect).map { attributes(at: IndexPath(item: $0, section: 0)) }
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        guard indexPath.item < itemCount else { return nil }
        return attributes(at: indexPath)
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
        newBounds.width != cached?.width
    }

    /// ⚠️ The data source's count, not only ours: a layout pass between the
    /// snapshot and `aspects` must never name a tile the grid does not have.
    private var itemCount: Int {
        guard let collectionView, collectionView.numberOfSections > 0 else { return 0 }
        return min(collectionView.numberOfItems(inSection: 0), geometry.count)
    }

    private func itemRange(in rect: CGRect) -> Range<Int> {
        let count = itemCount
        guard count > 0 else { return 0..<0 }
        return geometry.indexes(from: rect.minY, to: rect.maxY).clamped(to: 0..<count)
    }

    private func attributes(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes {
        let made = UICollectionViewLayoutAttributes(forCellWith: indexPath)
        made.frame = geometry.frame(at: indexPath.item)
        return made
    }
}
