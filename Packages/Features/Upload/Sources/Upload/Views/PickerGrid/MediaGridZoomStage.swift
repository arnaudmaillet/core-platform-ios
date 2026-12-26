import UIKit

/// The album while a pinch changes how many photos stand per row (#3163): its
/// grids at each level, all lined up on the pinched photo, the one being left
/// fading into the one being reached.
///
/// ⚠️ **NOT `UICollectionView`'S INTERACTIVE LAYOUT TRANSITION.** That moves each
/// tile to its new place, so photos cross the screen from row to row. In Photos
/// none does: each grid only grows or shrinks, whole.
///
/// It stands over the album's own grid, which waits still beneath, and holds
/// only the tiles near the screen. The page takes it away once a level is
/// settled and the grid shows the same picture.
final class MediaGridZoomStage: UIView {
    let model: MediaGridZoomModel
    /// The level the gesture left.
    let origin: MediaGridLevel

    /// What the page lends: a tile's state and its picture are the picker's.
    struct Source {
        let ids: [String]
        let tile: (String) -> MediaAlbumPageView.Tile?
        let picture: (String) -> UIImage?
        let fill: (MediaPickerTileView, String, MediaGridLevel) -> Void
    }

    /// Settled on a level: the photo's height on the screen says where the
    /// grid scrolls to.
    var onSettled: ((MediaGridLevel, CGFloat) -> Void)?

    private let source: Source
    private var boards: [MediaGridLevel: Board] = [:]
    /// What is drawn.
    private(set) var pose: MediaGridZoomModel.Pose

    /// Where the fingers hold the photo: their middle, from the photo's own
    /// middle, as shares of its width and height, and where that middle is now.
    /// Nil once they have let go.
    private var hold: (offset: CGVector, logWidth: CGFloat, point: CGPoint)?
    /// A grid caught past its end (a scroll bouncing) starts where it was and
    /// comes back within a few frames, rather than jumping.
    private var slack = CGVector.zero
    private var landing: Landing?
    private var link: CADisplayLink?
    private var lastTick: CFTimeInterval = 0

    private struct Landing {
        let level: MediaGridLevel
        let from: MediaGridZoomModel.Pose
        let to: MediaGridZoomModel.Pose
        let velocity: CGFloat
        var elapsed: TimeInterval = 0
    }

    private enum Metrics {
        /// The landing's stiffness: a spring that settles in some 0.4 s and
        /// never passes its level.
        static let stiffness: CGFloat = 14
        /// What stays of `slack` after a sixtieth of a second.
        static let slackKept: CGFloat = 0.8
        /// Tiles made ahead of the screen's edges, as a share of its height.
        static let ahead: CGFloat = 0.3
        /// Tiles not yet needed that one frame may make.
        static let tilesPerFrame = 8
        /// How much a grid has to show to hide a tile missing under it.
        static let hiding: CGFloat = 0.9
        /// How far a grid may have come in with a tile of its own missing.
        static let barelyIn: CGFloat = 0.5
    }

    init(model: MediaGridZoomModel, origin: MediaGridLevel, offset: CGFloat, source: Source) {
        self.model = model
        self.origin = origin
        self.source = source
        let start = model.pose(at: origin, offset: offset)
        pose = start
        super.init(frame: CGRect(origin: .zero, size: model.viewport))
        clipsToBounds = true
        backgroundColor = .systemBackground
        // VoiceOver stays on the grid beneath.
        accessibilityElementsHidden = true

        takeSlack()
        for level in MediaGridLevel.allCases {
            guard let geometry = model.geometries[level] else { continue }
            let board = Board(level: level, geometry: geometry, anchor: model.anchor)
            boards[level] = board
            addSubview(board)
        }
        draw()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stopLink() } else { startLink() }
    }

    // MARK: - The fingers

    /// Two fingers take the album, `point` their middle: at the start, or again
    /// while it was landing.
    func grab(at point: CGPoint) {
        hold = (
            CGVector(
                dx: (point.x - pose.center.x) / max(pose.width, 1),
                dy: (point.y - pose.center.y) / max(model.photoHeight(at: pose.logWidth), 1)
            ),
            model.unresisted(pose.logWidth),
            point
        )
        landing = nil
        takeSlack()
    }

    private func takeSlack() {
        let allowed = model.clamped(pose)
        slack = CGVector(dx: pose.center.x - allowed.center.x, dy: pose.center.y - allowed.center.y)
    }

    /// The fingers spread by `scale` since `grab`, their middle now at `point`.
    func move(to point: CGPoint, scale: CGFloat) {
        guard let hold, scale > 0 else { return }
        self.hold?.point = point
        var moved = pose
        moved.logWidth = model.resisted(hold.logWidth + log(scale))
        moved.center = CGPoint(
            x: point.x - hold.offset.dx * moved.width,
            y: point.y - hold.offset.dy * model.photoHeight(at: moved.logWidth)
        )
        moved = model.clamped(moved)
        moved.center.x += slack.dx
        moved.center.y += slack.dy
        pose = moved
        draw()
    }

    /// The fingers let go: lands on the level the gesture was heading for.
    /// - Parameter velocity: the log width's, per second.
    func release(velocity: CGFloat) {
        guard let hold else { return }
        let level = levelAhead(velocity: velocity)
        // The photo goes on growing or shrinking about the fingers, not about
        // its middle: out and back, it returns to where it was. ⚠️ From the
        // fingers, NOT from what is drawn: held back at the album's top and
        // pulled past five per row, it would land a little under the bar.
        let height = model.photoHeight(at: model.logWidth(of: level))
        land(on: level, centerY: hold.point.y - hold.offset.dy * height, velocity: velocity)
    }

    private func levelAhead(velocity: CGFloat) -> MediaGridLevel {
        MediaGridLanding.level(logWidth: pose.logWidth, velocity: velocity, from: origin, widths: model.logWidths)
    }

    /// - Parameter centerY: where the photo's middle should come to rest; nil,
    ///   where it is.
    func land(on level: MediaGridLevel, centerY: CGFloat? = nil, velocity: CGFloat = 0) {
        hold = nil
        let offset = model.restingOffset(at: level, keepingCenter: centerY ?? pose.center.y)
        let end = model.pose(at: level, offset: offset)
        let way = end.logWidth - pose.logWidth
        // A spring thrown harder than its distance would pass the level it is
        // landing on; one thrown the other way would first go back.
        let kept = way * velocity > 0 ? min(abs(velocity), abs(way) * Metrics.stiffness) : 0
        landing = Landing(level: level, from: pose, to: end, velocity: way < 0 ? -kept : kept)
        lastTick = 0
        if window == nil { finish() } else { startLink() }
    }

    /// Straight to the end of the landing, or to the nearest level: the page
    /// changed size, or is going away.
    func finish() {
        if landing == nil {
            land(on: levelAhead(velocity: 0))
        }
        guard let landing else { return }
        self.landing = nil
        stopLink()
        pose = landing.to
        draw()
        onSettled?(landing.level, landing.to.center.y)
    }

    // MARK: - Every frame

    private func startLink() {
        guard link == nil, window != nil else { return }
        let link = CADisplayLink(target: Tick(self), selector: #selector(Tick.fire))
        // As fast as the screen goes: these are the photos under the fingers.
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func stopLink() {
        link?.invalidate()
        link = nil
    }

    private func tick(at time: CFTimeInterval) {
        let step = lastTick == 0 ? 1 / 60 : min(time - lastTick, 1 / 20)
        lastTick = time
        if var landing {
            landing.elapsed += step
            self.landing = landing
            advance(landing)
            return
        }
        let isSlack = abs(slack.dx) > 0.5 || abs(slack.dy) > 0.5
        if isSlack {
            let kept = pow(Metrics.slackKept, CGFloat(step * 60))
            pose.center.x -= slack.dx * (1 - kept)
            pose.center.y -= slack.dy * (1 - kept)
            slack.dx *= kept
            slack.dy *= kept
        }
        if isSlack || isShortOfTiles { draw() }
    }

    /// A critically damped spring on the way to the level: nothing overshoots.
    private func advance(_ landing: Landing) {
        let rate = Metrics.stiffness
        let elapsed = CGFloat(landing.elapsed)
        let decay = exp(-rate * elapsed)
        func value(from: CGFloat, to: CGFloat, velocity: CGFloat) -> CGFloat {
            let away = from - to
            return to + (away + (velocity + rate * away) * elapsed) * decay
        }
        var next = pose
        next.logWidth = value(from: landing.from.logWidth, to: landing.to.logWidth, velocity: landing.velocity)
        next.center.x = value(from: landing.from.center.x, to: landing.to.center.x, velocity: 0)
        next.center.y = value(from: landing.from.center.y, to: landing.to.center.y, velocity: 0)
        let left = max(
            abs(next.center.x - landing.to.center.x), abs(next.center.y - landing.to.center.y),
            abs(next.width - landing.to.width)
        )
        guard left > 0.3 else { return finish() }
        pose = next
        draw()
    }

    // MARK: - Drawing

    private var isShortOfTiles = false

    private func draw() {
        isShortOfTiles = false
        var spare = Metrics.tilesPerFrame
        // From the bottom up: each grid is told what the ones under it cover.
        var covered = CGRect.null
        let area = drawnArea
        for level in MediaGridLevel.allCases {
            guard let board = boards[level], let placement = model.placement(of: level, at: pose) else { continue }
            let opacity = model.opacity(of: level, at: pose.logWidth)
            board.place(placement, center: pose.center)
            // The grid above is whole and hides this one, or this one doesn't
            // show and has nothing to make up for.
            if (opacity <= 0 && covered.contains(area)) || isUnderAWholeGrid(level, over: area) {
                board.removeAll()
            } else {
                layTiles(on: board, placement: placement, opacity: opacity, under: covered, spare: &spare)
            }
            covered = covered.isNull ? placement.extent : covered.union(placement.extent)
        }
    }

    /// The part of the screen the album reaches in the grids that show: under
    /// the bars, at its top, there is nothing to cover.
    private var drawnArea: CGRect {
        var reached = CGRect.null
        for level in MediaGridLevel.allCases where model.opacity(of: level, at: pose.logWidth) > 0 {
            guard let extent = model.placement(of: level, at: pose)?.extent else { continue }
            reached = reached.union(extent)
        }
        return reached.intersection(CGRect(origin: .zero, size: model.viewport))
    }

    /// Where a missing tile of this level would not be seen: behind the grid
    /// over it, or, while its own is barely in, over the ones under it.
    ///
    /// ⚠️ **WHAT IS DRAWN COUNTS, NOT WHERE THE GRIDS REACH.** A fast pinch goes
    /// from one level past the next between two frames: the grid being left
    /// still reaches over the screen, and no longer shows.
    private func hidingPlaces(of level: MediaGridLevel, opacity: CGFloat, under: CGRect) -> [CGRect] {
        var places: [CGRect] = []
        if let larger = level.larger, model.opacity(of: larger, at: pose.logWidth) > Metrics.hiding,
           let extent = model.placement(of: larger, at: pose)?.extent {
            places.append(extent)
        }
        if opacity < Metrics.barelyIn { places.append(under) }
        return places
    }

    /// Makes the tiles this level needs, drops the ones it has left, and fades
    /// each over what lies under it.
    private func layTiles(
        on board: Board, placement: MediaGridZoomModel.Placement,
        opacity: CGFloat, under: CGRect, spare: inout Int
    ) {
        let screen = CGRect(origin: .zero, size: model.viewport)
        let beside = model.besideOpacity(of: board.level, at: pose.logWidth)
        let joining = model.joining(of: board.level, at: pose.logWidth)
        let hidden = hidingPlaces(of: board.level, opacity: opacity, under: under)
        let margin = screen.height * Metrics.ahead
        let near = board.geometry.indexes(
            from: (screen.minY - margin - placement.origin.y) / placement.scale,
            to: (screen.maxY + margin - placement.origin.y) / placement.scale
        )
        board.keep(near)
        for index in near.sorted(by: { abs($0 - model.anchor) < abs($1 - model.anchor) }) {
            let rect = placement.rect(of: board.geometry.frame(at: index))
            let shown = rect.intersection(screen)
            let isOnScreen = !shown.isNull && shown.width > 0 && shown.height > 0
            let tile: MediaPickerTileView
            if let made = board.tiles[index] {
                tile = made
            } else {
                // What the eye is on is made at once. The rest comes a few a
                // frame.
                let isSeen = isOnScreen && !hidden.contains { $0.contains(shown) }
                if !isSeen {
                    guard spare > 0 else {
                        isShortOfTiles = true
                        continue
                    }
                    spare -= 1
                }
                guard let made = makeTile(at: index, on: board) else { continue }
                tile = made
            }
            guard isOnScreen else { continue }
            tile.chromeScale = 1 / placement.scale
            // Its share past the sides of the grids under it, and past their
            // first and last rows.
            let across = max(min(shown.maxX, under.maxX) - max(shown.minX, under.minX), 0) / shown.width
            let down = max(min(shown.maxY, under.maxY) - max(shown.minY, under.minY), 0) / shown.height
            let atEnds = (1 - down) * joining
            // Past a side and past an end at once, in a corner, it leaves with
            // the rows.
            tile.alpha = max(opacity, (1 - across) * beside * (down + atEnds), atEnds)
        }
    }

    private func isUnderAWholeGrid(_ level: MediaGridLevel, over area: CGRect) -> Bool {
        var above = level.larger
        while let next = above {
            if model.opacity(of: next, at: pose.logWidth) >= 1,
               let extent = model.placement(of: next, at: pose)?.extent,
               extent.contains(area) {
                return true
            }
            above = next.larger
        }
        return false
    }

    private func makeTile(at index: Int, on board: Board) -> MediaPickerTileView? {
        guard source.ids.indices.contains(index), let shown = source.tile(source.ids[index]) else { return nil }
        let id = source.ids[index]
        let tile = board.makeTile(at: index)
        tile.isOpaqueTile = true
        tile.configure(shown, level: board.level, standIn: source.picture(id))
        source.fill(tile, id, board.level)
        return tile
    }

    // MARK: - What the picker changes meanwhile

    /// The numbers and the rings again, in every grid: the strip of chosen media
    /// still answers a third finger.
    func refreshTiles() {
        for board in boards.values {
            for (index, tile) in board.tiles {
                guard let shown = source.tile(source.ids[index]) else { continue }
                tile.configure(shown, level: board.level)
            }
        }
    }

    /// The pictures shown at `level`, for the grid that takes over.
    func pictures(at level: MediaGridLevel) -> [String: UIImage] {
        var found: [String: UIImage] = [:]
        for (index, tile) in boards[level]?.tiles ?? [:] {
            if let picture = tile.picture { found[source.ids[index]] = picture }
        }
        return found
    }

    #if DEBUG
    /// Internal for tests: the tiles one level holds, by their place in the
    /// album.
    func debugTiles(at level: MediaGridLevel) -> [Int: MediaPickerTileView] { boards[level]?.tiles ?? [:] }
    var debugIsHeld: Bool { hold != nil }
    #endif

    /// The link holds its target, so it is given one that doesn't hold the stage.
    @MainActor
    private final class Tick: NSObject {
        private weak var stage: MediaGridZoomStage?
        init(_ stage: MediaGridZoomStage) { self.stage = stage }

        @objc func fire(_ link: CADisplayLink) {
            guard let stage else { return link.invalidate() }
            stage.tick(at: link.targetTimestamp)
        }
    }
}

// MARK: - One level

/// One level's tiles, set about the pinched photo and scaled as one.
private final class Board: UIView {
    let level: MediaGridLevel
    let geometry: MediaGridGeometry
    private(set) var tiles: [Int: MediaPickerTileView] = [:]
    private var unused: [MediaPickerTileView] = []

    /// The pinched photo's middle, in the album: the tiles are placed from it,
    /// so an album of thousands never puts a tile a million points away.
    private let center0: CGPoint

    init(level: MediaGridLevel, geometry: MediaGridGeometry, anchor: Int) {
        self.level = level
        self.geometry = geometry
        let photo = geometry.frame(at: anchor)
        center0 = CGPoint(x: photo.midX, y: photo.midY)
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func place(_ placement: MediaGridZoomModel.Placement, center: CGPoint) {
        self.center = center
        transform = CGAffineTransform(scaleX: placement.scale, y: placement.scale)
    }

    func makeTile(at index: Int) -> MediaPickerTileView {
        let tile = unused.popLast() ?? MediaPickerTileView()
        let frame = geometry.frame(at: index).offsetBy(dx: -center0.x, dy: -center0.y)
        tile.bounds = CGRect(origin: .zero, size: frame.size)
        tile.center = CGPoint(x: frame.midX, y: frame.midY)
        tile.isHidden = false
        if tile.superview == nil { addSubview(tile) }
        tiles[index] = tile
        return tile
    }

    func keep(_ near: Range<Int>) {
        for (index, tile) in tiles where !near.contains(index) { drop(tile, at: index) }
    }

    func removeAll() {
        for (index, tile) in tiles { drop(tile, at: index) }
    }

    private func drop(_ tile: MediaPickerTileView, at index: Int) {
        tiles[index] = nil
        tile.reset()
        tile.isHidden = true
        unused.append(tile)
    }
}
