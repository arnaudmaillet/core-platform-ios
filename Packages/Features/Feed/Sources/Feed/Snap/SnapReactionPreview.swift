import DesignSystem
import EmoteKit
import MediaPlayback
import PostGrid
import UIKit

/// The copy the reaction rail lifts into its preview (#3086), made from the
/// page — and kept the page's, the owner: « si on fait une copie dans la
/// preview, vérifier qu'elle soit bien synchronisée à 100 % ».
///
/// - **A clip**: a SECOND SURFACE ON THE PAGE'S OWN PLAYER
///   (`attachSurface(_:alongsideSurface:)`, the side list's clone of the
///   card, #1581), never a second player: one playback, two pictures — the
///   same frame (primed with the last one at once), the same pause, the same
///   scrub, the same loop. It holds no pool loan, so letting it go
///   (`release`) leaves the page's playback as it was.
/// - **A photo, or a carousel's page**: the picture the page is drawing
///   (`SnapMediaCardView.renderedStill`: the current page's, for a
///   carousel, whose pages cannot turn under the overlay).
/// - **The text page**: a still of its card, on the page's ground, drawn
///   again when its like moves (`refresh`).
/// - **Where the page shows it**: the picture's window on the page and the
///   whole picture, from the card's framing (`currentFraming`): a filling
///   picture is seen through the whole page and runs past it; a fitted one
///   is seen whole.
/// - **Its corner at rest**: the media cards' (`cornerRadius`), for every
///   preview, the text page's card too (the owner, 2026-12-22).
@MainActor
final class SnapReactionPreview {
    /// Every preview's corner at rest, a media's or a card's: the media
    /// cards' (`Surface.mediaCornerRadius`).
    static let cornerRadius = Surface.mediaCornerRadius

    let content: ReactionPreviewContent
    /// The copy's surface on the page's player, for a clip.
    let mirror: VideoRenderView?
    /// The page's surface the mirror joined.
    private weak var source: VideoRenderView?
    private weak var pool: VideoPlaybackController?
    /// A card's still, and how to draw it again.
    private weak var still: UIImageView?
    private let redraw: (() -> UIImage?)?

    private init(
        content: ReactionPreviewContent, mirror: VideoRenderView? = nil, source: VideoRenderView? = nil,
        pool: VideoPlaybackController? = nil, still: UIImageView? = nil, redraw: (() -> UIImage?)? = nil
    ) {
        self.content = content
        self.mirror = mirror
        self.source = source
        self.pool = pool
        self.still = still
        self.redraw = redraw
    }

    /// The card's still drawn again (its like moved, #3077).
    func refresh() {
        guard let still, let image = redraw?() else { return }
        still.image = image
    }

    /// The copy given back: a mirror off the page's player — and, under
    /// `-avplayer-render`, the render slot back to the page's surface.
    func release() {
        guard let mirror else { return }
        pool?.detachSurface(mirror, reason: "reaction preview")
        if !VideoRenderFlags.usesSampleBufferLayer, let source { pool?.reclaim(source) }
    }

    #if DEBUG
    /// What was lifted, for the demo's log: a clip on the page's player, a
    /// still of a picture or a card.
    var debugKind: String { mirror != nil ? "clip" : (redraw != nil ? "card" : "still") }
    #endif

    // MARK: - Making one

    /// The media page's picture: `card`'s, a clip's copy joining `surface`
    /// (the one the viewer is watching) on `pool`. Nil when the page shows
    /// nothing yet.
    static func media(
        of card: SnapMediaCardView, surface: VideoRenderView?, pool: VideoPlaybackController?
    ) -> SnapReactionPreview? {
        let page = card.bounds
        let still = card.renderedStill
        guard card.window != nil, page.width > 0, page.height > 0,
              let aspect = card.currentFramingAspect ?? still?.size, aspect.width > 0, aspect.height > 0
        else { return nil }
        let frames = pictureFrames(aspect: aspect, framing: card.currentFraming, in: page)
        func content(_ view: UIView) -> ReactionPreviewContent {
            ReactionPreviewContent(
                view: view, visibleFrame: card.convert(frames.visible, to: nil),
                pictureFrame: card.convert(frames.whole, to: nil), restCornerRadius: cornerRadius
            )
        }
        if let surface, let pool {
            let mirror = VideoRenderView()
            #if DEBUG
            mirror.debugLabel = "reaction-preview"
            #endif
            mirror.setPoster(still)
            if pool.attachSurface(mirror, alongsideSurface: surface) {
                return SnapReactionPreview(content: content(mirror), mirror: mirror, source: surface, pool: pool)
            }
        }
        guard let still else { return nil }
        return SnapReactionPreview(content: content(pictureView(still)))
    }

    /// The text page's `card`, lifted whole on the page's ground: never
    /// larger than the page shows it, the media's corner.
    static func card(_ card: UIView) -> SnapReactionPreview? {
        guard card.window != nil, card.bounds.width > 0, card.bounds.height > 0 else { return nil }
        let ground = pageGround(behind: card)
        let draw = { [weak card] in card.map { stillImage(of: $0, on: ground) } }
        let view = pictureView(stillImage(of: card, on: ground))
        let frame = card.convert(card.bounds, to: nil)
        let content = ReactionPreviewContent(
            view: view, visibleFrame: frame, pictureFrame: frame,
            restCornerRadius: cornerRadius, growsPastPage: false
        )
        return SnapReactionPreview(content: content, still: view, redraw: draw)
    }

    /// The picture seen on a page of `page`'s bounds (`visible`) and the
    /// whole of it (`whole`), for a picture of `aspect` drawn with `framing`:
    /// a filling picture covers the page and runs past it on two sides; a
    /// fitted one is seen whole, centred.
    static func pictureFrames(
        aspect: CGSize, framing: MediaFraming, in page: CGRect
    ) -> (visible: CGRect, whole: CGRect) {
        let fitted = MediaFraming.fittedRect(aspect: aspect, in: page)
        guard !framing.fits, aspect.width > 0, aspect.height > 0 else { return (fitted, fitted) }
        let scale = max(page.width / aspect.width, page.height / aspect.height)
        let size = CGSize(width: aspect.width * scale, height: aspect.height * scale)
        let whole = CGRect(
            x: page.midX - size.width / 2, y: page.midY - size.height / 2, width: size.width, height: size.height
        )
        return (page, whole)
    }

    private static func pictureView(_ image: UIImage) -> UIImageView {
        let view = UIImageView(image: image)
        view.contentMode = .scaleAspectFill
        view.clipsToBounds = true
        return view
    }

    /// The colour the page draws behind `view`: its nearest opaque
    /// ancestor's, as `view`'s look resolves it.
    private static func pageGround(behind view: UIView) -> UIColor {
        var ancestor = view.superview
        while let current = ancestor {
            if let colour = current.backgroundColor?.resolvedColor(with: view.traitCollection),
               colour.cgColor.alpha > 0.99 {
                return colour
            }
            ancestor = current.superview
        }
        return UIColor.systemBackground.resolvedColor(with: view.traitCollection)
    }

    /// `view` drawn from its model — no press state, no animation caught
    /// mid-way — on `ground`.
    private static func stillImage(of view: UIView, on ground: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = view.window?.traitCollection.displayScale ?? view.traitCollection.displayScale
        format.opaque = true
        return UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { context in
            ground.setFill()
            context.fill(view.bounds)
            view.layer.render(in: context.cgContext)
        }
    }
}
