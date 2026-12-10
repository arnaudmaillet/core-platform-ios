import CoreModels
import DesignSystem
import MediaCore
import MediaUI
import UIKit

/// A shared carousel's grid in its bubble (#2820): square tiles in a full
/// rectangle whose shape follows the page count, the pages past it behind
/// the last tile's veil (`ThreadSharedGalleryLayout`).
///
/// - **A tile is its page's still,** cropped to the square from the centre;
///   a video page shows its poster and a small ▶, and PLAYS ITS PREVIEW
///   SHEET when it has one — the baked sample the map's annotations wear
///   (#2645), never a player (the owner, 2026-12-10). The still stays under
///   it until the sheet's first frame; Reduce Motion, Low Power and idle
///   calm still it (`AnimatedIconView`'s decoration policy).
/// - **Only while the gallery is the live media** (`setSheetsLive`, the
///   owner 2026-12-10): the conversation's one-at-a-time rule decides, as
///   for a video's bubble. Never live yet, the tiles keep their stills and
///   load nothing; live then not, they hold their frames; off the screen,
///   they let their sheets go (`unloadSheets`).
/// - **Each tile wears the bubble's hairline** (the owner, 2026-12-05: a
///   white picture on the white ground needs an edge).
/// - **A tile tapped opens the post at its page** (`onOpenPage`); the veiled
///   last opens its own.
@MainActor
final class ThreadSharedGalleryView: UIView {
    /// A tile tapped, or activated by VoiceOver: its page, 0-based.
    var onOpenPage: ((Int) -> Void)?

    private let tiles: [GalleryTile]
    private var pages: [SharedPostPreview.Media.Page] = []
    private var pageCount = 0
    private var concealedTile: Int?
    /// Whether the tiles' sheets play (`setSheetsLive`).
    private var sheetsLive = false

    /// The tiles drawn, in order.
    private var shown: ArraySlice<GalleryTile> { tiles.prefix(pages.count) }

    override init(frame: CGRect) {
        tiles = (0..<SharedPostPreview.Media.gridPageLimit).map { GalleryTile(index: $0) }
        super.init(frame: frame)
        for tile in tiles {
            addSubview(tile)
            tile.onActivate = { [weak self] index in self?.onOpenPage?(index) }
        }
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: Self, _: UITraitCollection) in
            view.tiles.forEach { $0.refreshEdge() }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Draws the first of `pages` (the carousel's first nine) its shape has
    /// tiles for, for a post with `pageCount`; a video page's preview sheet
    /// from `previewSheets`.
    func configure(
        pages: [SharedPostPreview.Media.Page], pageCount: Int, pipeline: ImagePipeline?,
        previewSheets: (any AnimatedIconProviding)? = nil
    ) {
        let total = max(pageCount, pages.count)
        self.pages = Array(pages.prefix(ThreadSharedGalleryLayout.tileCount(pages: total)))
        self.pageCount = total
        concealedTile = nil
        let veil = ThreadSharedGalleryLayout.veil(pageCount: self.pageCount)
        for (index, tile) in tiles.enumerated() {
            guard index < self.pages.count else {
                tile.isHidden = true
                tile.reset()
                continue
            }
            let page = self.pages[index]
            let isVeiled = veil != nil && index == self.pages.count - 1
            tile.isHidden = false
            tile.alpha = 1
            tile.configure(
                page, veil: isVeiled ? veil : nil, pipeline: pipeline, previewSheets: previewSheets, live: sheetsLive
            )
            tile.accessibilityLabel = ThreadSharedGalleryLayout.accessibilityLabel(
                index: index, kind: page.kind, pageCount: self.pageCount, isVeiled: isVeiled
            )
        }
        setNeedsLayout()
    }

    /// Draws nothing.
    func reset() {
        configure(pages: [], pageCount: 0, pipeline: nil)
    }

    /// Whether any tile drawn has a preview sheet to play.
    var hasSheets: Bool {
        shown.contains { $0.hasSheet }
    }

    /// Plays the tiles' sheets (loading them the first time), or holds each
    /// on the frame it shows.
    func setSheetsLive(_ live: Bool) {
        sheetsLive = live
        for tile in shown { tile.setSheetLive(live) }
    }

    /// Lets every sheet go: the gallery left the screen, or shows another
    /// post. Back to the stills; the next live loads them again.
    func unloadSheets() {
        sheetsLive = false
        for tile in tiles { tile.unloadSheet() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let slots = ThreadSharedGalleryLayout.slots(pages: pageCount, width: bounds.width)
        for (index, tile) in shown.enumerated() where slots.indices.contains(index) {
            tile.frame = slots[index]
            tile.shape()
        }
    }

    /// The tiles, in order, for VoiceOver.
    var accessibilityTiles: [UIView] { Array(shown) }

    // MARK: - The hero source

    /// The tile that stands for `page`: its own, or the veiled last.
    func tileIndex(forPage page: Int) -> Int? {
        pages.isEmpty ? nil : min(ThreadSharedGalleryLayout.tile(forPage: page, pages: pageCount), pages.count - 1)
    }

    /// Whether `page` has a tile of its own (not behind the veil).
    func shows(page: Int) -> Bool {
        !pages.isEmpty && page >= 0 && page < pages.count
    }

    /// The page under `point` (in this view), if a tile is there.
    func page(at point: CGPoint) -> Int? {
        shown.firstIndex { !$0.isHidden && $0.frame.contains(point) }
    }

    /// `page`'s tile in `space`.
    func tileFrame(forPage page: Int, in space: UICoordinateSpace) -> CGRect? {
        guard let index = tileIndex(forPage: page) else { return nil }
        layoutIfNeeded()
        let tile = tiles[index]
        return tile.convert(tile.bounds, to: space)
    }

    /// `page`'s tile's picture as drawn now; nil while it loads.
    func image(forPage page: Int) -> UIImage? {
        tileIndex(forPage: page).flatMap { tiles[$0].image }
    }

    /// Hides `page`'s tile while the flight's card stands for it; nil shows
    /// every tile again.
    func conceal(page: Int?) {
        concealedTile = page.flatMap(tileIndex(forPage:))
        for (index, tile) in shown.enumerated() {
            tile.alpha = index == concealedTile ? 0 : 1
        }
    }

    #if DEBUG
    var debugTileFrames: [CGRect] { shown.map(\.frame) }
    var debugVeil: String? { shown.last?.debugVeil }
    var debugVideoTiles: [Int] { shown.enumerated().filter { $0.element.debugShowsPlay }.map(\.offset) }
    var debugConcealedTile: Int? { concealedTile }
    /// The sheet each tile plays, nil where it plays none.
    var debugTileSheets: [String?] { shown.map(\.debugSheetID) }
    var debugSheetsLive: Bool { sheetsLive }
    #endif
}

/// One tile of the grid: the page's still, its ▶, the veil on the last.
@MainActor
private final class GalleryTile: UIView {
    let index: Int
    var onActivate: ((Int) -> Void)?

    private let imageView = UIImageView()
    private lazy var cover = CoverSlot(view: imageView, size: .px512)
    /// A video page's preview sheet, over its still (#2820).
    private let sheetView = AnimatedIconView()
    private var sheetID: String?
    private var sheetProvider: (any AnimatedIconProviding)?
    private var sheetLoad: Task<Void, Never>?
    /// Whether `sheetView` holds the sheet's art.
    private var sheetLoaded = false
    private let play = UIImageView()
    private let veil = UIView()
    private let veilLabel = UILabel()
    private let outline = CAShapeLayer()
    private let edge = CAShapeLayer()
    private static let edgeInk = UIColor.label.withAlphaComponent(0.1)

    init(index: Int) {
        self.index = index
        super.init(frame: .zero)
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.backgroundColor = Surface.mediaGround
        imageView.frame = bounds
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(imageView)
        // Filled to the square, as the still is; hidden till its art is in.
        sheetView.contentGravity = .resizeAspectFill
        sheetView.frame = bounds
        sheetView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        sheetView.isHidden = true
        addSubview(sheetView)

        veil.backgroundColor = UIColor.black.withAlphaComponent(0.5)
        veil.frame = bounds
        veil.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        veilLabel.font = .monospacedDigitSystemFont(ofSize: 20, weight: .semibold)
        veilLabel.textColor = .white
        veilLabel.textAlignment = .center
        veilLabel.frame = veil.bounds
        veilLabel.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        veil.addSubview(veilLabel)
        addSubview(veil)

        play.image = AppSymbol.play.image(UIImage.SymbolConfiguration(pointSize: 11, weight: .bold))?
            .withTintColor(.white, renderingMode: .alwaysOriginal)
        play.layer.shadowColor = UIColor.black.cgColor
        play.layer.shadowOpacity = 0.35
        play.layer.shadowRadius = 2
        play.layer.shadowOffset = CGSize(width: 0, height: 1)
        addSubview(play)

        layer.mask = outline
        edge.fillColor = nil
        layer.addSublayer(edge)

        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityHint = "Double-tap to open the post at this page."
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    var image: UIImage? { imageView.image }

    func configure(
        _ page: SharedPostPreview.Media.Page, veil hidden: Int?, pipeline: ImagePipeline?,
        previewSheets: (any AnimatedIconProviding)?, live: Bool
    ) {
        play.isHidden = page.kind != .video || hidden != nil
        veil.isHidden = hidden == nil
        veilLabel.text = hidden.map { "+\($0)" }
        if page.previewSheetID != sheetID { unloadSheet() }
        sheetID = page.previewSheetID
        sheetProvider = previewSheets
        setSheetLive(live)
        guard let url = page.thumbnailURL else { return cover.reset() }
        cover.load(url, pipeline: pipeline, item: url)
    }

    func reset() {
        cover.reset()
        unloadSheet()
        sheetID = nil
        sheetProvider = nil
        veil.isHidden = true
        play.isHidden = true
    }

    /// Whether this tile has a sheet to play.
    var hasSheet: Bool { sheetID != nil && sheetProvider != nil }

    /// Plays the sheet — from memory at once, else once it loads — or holds
    /// it on the frame it shows. Each tile on its own phase, so a grid of
    /// clips is not N copies of one frame.
    func setSheetLive(_ live: Bool) {
        guard let id = sheetID, let provider = sheetProvider else { return }
        guard live else {
            sheetLoad?.cancel()
            sheetLoad = nil
            sheetView.pause()
            return
        }
        if sheetLoaded {
            sheetView.resume()
            return
        }
        if let art = provider.cached(id) {
            sheetView.setArt(art, phase: index)
            sheetView.isHidden = false
            sheetLoaded = true
            return
        }
        guard sheetLoad == nil else { return }
        sheetLoad = Task { [weak self] in
            let art = try? await provider.art(for: id)
            guard let self else { return }
            sheetLoad = nil
            guard let art, !Task.isCancelled, sheetID == id else { return }
            sheetView.setArt(art, phase: index)
            sheetView.isHidden = false
            sheetLoaded = true
        }
    }

    /// Lets the sheet go: back to the still.
    func unloadSheet() {
        sheetLoad?.cancel()
        sheetLoad = nil
        sheetView.setArt(nil)
        sheetView.isHidden = true
        sheetLoaded = false
    }

    /// The tile's outline: the same corner as every other tile.
    func shape() {
        let path = ThreadSharedGalleryLayout.outline(in: bounds)
        outline.frame = bounds
        outline.path = path
        edge.frame = bounds
        edge.path = path
        // The mask cuts the stroke's outer half: two pixels drawn, one seen,
        // as the bubble's own hairline.
        edge.lineWidth = 2 / max(traitCollection.displayScale, 1)
        refreshEdge()
        // Above the picture, the ▶ and the veil.
        layer.addSublayer(edge)
        let size = play.intrinsicContentSize
        play.frame = CGRect(
            x: Spacing.xs + 2, y: bounds.height - size.height - Spacing.xs - 2, width: size.width, height: size.height
        )
    }

    func refreshEdge() {
        edge.strokeColor = Self.edgeInk.resolvedColor(with: traitCollection).cgColor
    }

    override func accessibilityActivate() -> Bool {
        onActivate?(index)
        return true
    }

    #if DEBUG
    var debugVeil: String? { veil.isHidden ? nil : veilLabel.text }
    var debugShowsPlay: Bool { !play.isHidden }
    var debugSheetID: String? { sheetView.isHidden ? nil : sheetID }
    var debugSheetPlays: Bool { !sheetView.isHidden && !sheetView.isPaused }
    #endif
}
