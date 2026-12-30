import MediaPlayback
import PostGrid
import UIKit

/// The card's side of the bar's blurred mirror (#3012): the picture under
/// the bottom bar is this card's band (`LiveMediaBackdrop`), flipped and
/// cropped by the bar's ground (`SnapBarGround`).
///
/// - A single picture: the band's still (the photo or the clip's poster,
///   blurred), and for the clip on the watched page its live frames, the
///   same refresh as the picture. A fitted picture's band is the blur around
///   it, so its mirror reflects that; black bands reflect nothing.
/// - A collection: the page in front of the viewer, changed with the page —
///   and LIVE on a clip page being watched, as a single clip's (#3012).
///   Still, it was the frame the page showed when the viewer arrived, or its
///   thumbnail: far brighter than the clip once it played on, until the
///   viewer left the page and came back (filmed by the owner, 2026-12-19).
extension SnapMediaCardView {
    /// Feeds `mirror` (the bar's mirror picture) from this card's band; nil
    /// detaches it. `area`: the page's picture area. ⚠️ Not read off the card's
    /// bounds, which the comments sheet spreads past the page.
    func setBarMirror(_ mirror: UIImageView?, area: CGSize) {
        guard liveBackdrop.mirror !== mirror || barMirrorArea != area else { return }
        let backdrop = SnapPageSignposts.begin(.backdrop)
        defer { SnapPageSignposts.end(backdrop) }
        liveBackdrop.mirror = mirror
        guard barMirrorArea != area else { return updateLiveBackdrop() }
        barMirrorArea = area
        applyFraming()
    }

    /// How far a picture drawn as `framing` is blurred (#3228): lightly where it
    /// fills the page and the bar reflects it, as the band around it where it is
    /// fitted, which its reflection carries on.
    func mirrorStrength(for framing: MediaFraming) -> MediaBackdrop.Strength {
        framing == .fill ? .reflection(filling: barMirrorArea) : .band
    }

    /// Lets the band follow the clip, or holds it on the frame it has — see
    /// `LiveMediaBackdrop.setActive`. The cell calls this exactly where it
    /// starts and stops feeding the playhead, which is the same question.
    func setLiveBackdropActive(_ active: Bool) {
        wantsLiveBackdrop = active
        SnapPageSignposts.measure(.backdrop) { updateLiveBackdrop() }
    }

    /// A clip's band, behind it or as the bar's mirror (#3012); a collection's: `collectionClipFeedsMirror`.
    func updateLiveBackdrop() {
        let shows = framing == .fitBlurred || (framing == .fill && liveBackdrop.mirror != nil)
        liveBackdrop.strength = mirrorStrength(for: currentFraming)
        liveBackdrop.setActive(wantsLiveBackdrop && feedsLiveBand(single: shows) && !renderView.isHidden)
        syncBarMirrorPages()
    }

    /// A collection's mirror: the current page's picture, blurred. Nil on a
    /// page fitted on black, or before the page has a picture.
    ///
    /// ⚠️ A CLIP PAGE IS REFLECTED BY ITS DECODED FRAME ONLY, never by its
    /// thumbnail (#3012, the owner's device check, 2026-12-19: the bar under a
    /// dark clip flashed light). A clip's cover is a thumbnail — often
    /// cropped, without the clip's own black bands — so it read far lighter
    /// than the clip on screen. Before its first frame, the bar stays black.
    var collectionMirrorStill: UIImage? {
        guard showsCollection, currentFraming != .fitBlack else { return nil }
        let blurred = { [strength = mirrorStrength(for: currentFraming)] in MediaBackdrop.blurred($0, strength) }
        guard videoURL(onPage: currentPage) != nil else { return renderedCover.flatMap(blurred) }
        return decodedFrame(onPage: currentPage).flatMap(blurred)
    }

    /// The current page's cover.
    private var renderedCover: UIImage? { carousel?.renderedCover(onPage: currentPage) }

    /// The frame a clip page's surface is showing, nil before its first one
    /// (its poster is the thumbnail, see `collectionMirrorStill`).
    func decodedFrame(onPage page: Int) -> UIImage? {
        guard let surface = carousel?.hostedSurface(onPage: page) as? VideoRenderView,
              surface.currentFrameBuffer != nil else { return nil }
        return surface.currentStill
    }

    /// Whether a collection's mirror follows the clip on the page in front of
    /// the viewer: that page is a clip, hosted on the watched surface
    /// (`hostRenderViewOnCurrentPage`), and the bar has a mirror to feed.
    var collectionClipFeedsMirror: Bool {
        showsCollection && liveBackdrop.mirror != nil && currentFraming != .fitBlack
            && videoURL(onPage: currentPage) != nil && renderView === currentPageSurface
    }

    /// A collection's page changed, or its cover arrived: its mirror follows.
    /// A new page puts its own still back first: the band's live frame is the
    /// page the viewer left.
    func refreshCollectionMirror(pageChanged: Bool = false) {
        guard showsCollection else { return }
        let backdrop = SnapPageSignposts.begin(.backdrop)
        defer { SnapPageSignposts.end(backdrop) }
        if pageChanged {
            // The page left keeps, beside the new one, the very picture its
            // mirror was showing — its live frame for a clip — so the strip
            // reads as the pages do (#3012).
            if let strip = barMirrorView {
                if let shown = strip.picture.image { strip.hold(shown, onPage: strip.slots.current) }
                holdNeighbourFrames(in: strip)
            }
            liveBackdrop.returnToStill()
        }
        liveBackdrop.setStill(collectionMirrorStill)
        updateLiveBackdrop()
    }

    /// Whether the live band has a picture to feed: a single clip's band
    /// that shows, or a collection's playing page (`collectionClipFeedsMirror`).
    func feedsLiveBand(single shows: Bool) -> Bool {
        showsCollection ? collectionClipFeedsMirror : shows
    }

    /// The bar's mirror the band feeds, the strip that holds a collection's
    /// pages: the mirror's picture lives in it by construction
    /// (`SnapBarGround.MirrorView.picture`).
    var barMirrorView: SnapBarGround.MirrorView? {
        liveBackdrop.mirror?.superview as? SnapBarGround.MirrorView
    }

    /// The mirror's strip of pages (#3012): every page of a collection beside
    /// the one in front of the viewer, so the reflection slides with the
    /// pages; none for a single picture.
    func syncBarMirrorPages() {
        guard let strip = barMirrorView else { return }
        guard showsCollection, let carousel else { return strip.setPages([], current: 0, stride: 0) }
        strip.setPages(collectionPageCovers, current: currentPage, stride: carousel.pageStride) { page in
            self.mirrorStrength(for: carousel.framing(onPage: page) ?? .fill)
        }
    }

    /// Each photo page's cover; nil for a page fitted on black, which
    /// reflects nothing, and for a CLIP page, whose cover is a thumbnail
    /// lighter than the clip (`collectionMirrorStill`). A clip page beside the
    /// current one is reflected by the frame it shows, held when the page
    /// changes (`refreshCollectionMirror`, `MirrorView.hold`).
    ///
    /// ⚠️ COVERS, NEVER A SURFACE'S `currentStill` HERE: this runs on every
    /// live-band update, and a surface's still is a fresh picture made from
    /// its decoded frame each time it is asked.
    var collectionPageCovers: [UIImage?] {
        guard let carousel else { return [] }
        return (0..<carousel.pageCount).map { page in
            guard carousel.framing(onPage: page) != .fitBlack, carousel.videoURL(onPage: page) == nil else { return nil }
            return carousel.renderedCover(onPage: page)
        }
    }

    /// The clip pages either side of the current one keep, in the mirror's
    /// strip, the frame their surface shows now — once per page change, the
    /// only moment it is worth decoding a still for them.
    private func holdNeighbourFrames(in strip: SnapBarGround.MirrorView) {
        for page in [currentPage - 1, currentPage + 1] where videoURL(onPage: page) != nil {
            guard let framing = carousel?.framing(onPage: page), framing != .fitBlack,
                  let frame = decodedFrame(onPage: page),
                  let frame = MediaBackdrop.blurred(frame, mirrorStrength(for: framing)) else { continue }
            strip.hold(frame, onPage: page)
        }
    }

    /// The carousel moved between its pages: the mirror's strip moves in the
    /// same turn, then the page strip under the caption hears it.
    func carouselScrolled(to position: CGFloat) {
        barMirrorView?.setScrollPosition(position)
        onScrollPosition?(position)
    }

    #if DEBUG
    /// The band's state, for a spec.
    var debugLiveBackdrop: LiveMediaBackdrop { liveBackdrop }
    #endif
}
