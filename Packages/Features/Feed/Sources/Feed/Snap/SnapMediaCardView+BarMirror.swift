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
    /// detaches it.
    func setBarMirror(_ mirror: UIImageView?) {
        guard liveBackdrop.mirror !== mirror else { return }
        liveBackdrop.mirror = mirror
        updateLiveBackdrop()
    }

    /// A collection's mirror: the current page's picture, blurred. Nil on a
    /// page fitted on black, or before the page has a picture.
    var collectionMirrorStill: UIImage? {
        guard showsCollection, currentFraming != .fitBlack, let picture = renderedStill else { return nil }
        return MediaBackdrop.blurred(picture)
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
        if pageChanged { liveBackdrop.returnToStill() }
        liveBackdrop.setStill(collectionMirrorStill)
        updateLiveBackdrop()
    }

    #if DEBUG
    /// The band's state, for a spec.
    var debugLiveBackdrop: LiveMediaBackdrop { liveBackdrop }
    #endif
}
