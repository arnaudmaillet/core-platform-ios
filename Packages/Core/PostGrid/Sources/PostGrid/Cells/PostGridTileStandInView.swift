import CoreModels
import CoreNavigation
import MediaCore
import Transitions
import UIKit

/// A tile's TWIN: one free-standing brick on its own fill, the tile's own
/// component (`PostGridTileCell`) bound to the live post — what a hero flies
/// for a tile of words (`ZoomTwinContent`, #2988).
///
/// A real tile rather than an image view pretending to be one: a cell already
/// knows how to draw its post (`PostGridTileCell.configure(with:imagePipeline:)`
/// asks the cache, then loads and cross-dissolves), and its words are live —
/// their emotes keep moving through the flight (#2986).
public final class PostGridTileStandInView: UIView {
    private let tile: PostGridTileCell

    /// `size` is the LANDING CELL's — what the tile is built and configured at,
    /// so its cover is fetched for the right scale — but the tile then FILLS
    /// this view and travels with it.
    ///
    /// `cornerRadius` is the page's, not the cell default: the two grids that
    /// share `PostGridTileCell` space their tiles differently, and gap and
    /// curve are one decision (see `ChaoticSliceLayout.harmonisedGutter`).
    ///
    /// `viewerStake`: what the viewer has staked on `post`, on a surface
    /// whose tiles show it — the heart is red once there is any, as on the
    /// tile it lands on (`PostGridTileCell.setViewerStake`).
    ///
    /// `showsInfo`: the tile it lands on wears its author and caption
    /// (`PostGridTileCell.showsInfo`), so the twin does
    /// too — decided and wrapped at `size`, the LANDING tile's, and only
    /// posed as the window carries it (`PostCardCaptionOverlay`): words
    /// re-wrapped at every size of a travelling window grew out of its
    /// top-left corner on the Following cards, and a variant decided at the
    /// window's size would swap from two lines to none mid-close.
    public init(
        post: GalleryPost,
        size: CGSize,
        cornerRadius: CGFloat = PostGridTileCell.mosaicCornerRadius,
        imagePipeline: ImagePipeline,
        viewerStake: Int = 0,
        showsInfo: Bool = false
    ) {
        tile = PostGridTileCell(frame: CGRect(origin: .zero, size: size))
        super.init(frame: CGRect(origin: .zero, size: size))
        // The tile's OWN floor, so the empty beat is the colour the brick would
        // have shown anyway rather than a second opinion about it.
        backgroundColor = PostGridTileCell.fillColor(for: post)
        isUserInteractionEnabled = false

        tile.cornerRadius = cornerRadius
        tile.configure(
            with: post, imagePipeline: imagePipeline,
            showsInfo: showsInfo, infoReferenceSize: showsInfo ? size : nil
        )
        tile.setViewerStake(viewerStake)
        // Laid out now, at the landing size and outside any animation: the
        // words' first pass must never run inside the window's block.
        UIView.performWithoutAnimation { tile.layoutIfNeeded() }

        clipsToBounds = true
        tile.translatesAutoresizingMaskIntoConstraints = false
        addSubview(tile)
        NSLayoutConstraint.activate([
            tile.leadingAnchor.constraint(equalTo: leadingAnchor),
            tile.trailingAnchor.constraint(equalTo: trailingAnchor),
            tile.topAnchor.constraint(equalTo: topAnchor),
            tile.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override public func layoutSubviews() {
        super.layoutSubviews()
        // The window's rounding, so the stand-in is the window's shape at every
        // size rather than a rectangle inside it.
        layer.cornerCurve = .continuous
    }

    #if DEBUG
    /// Whether the tile's heart is the points' red.
    var debugIsStaked: Bool { tile.debugIsStaked }
    /// The count the twin draws, as drawn.
    public var debugCounterText: String? { tile.debugCounterText }
    #endif
}
