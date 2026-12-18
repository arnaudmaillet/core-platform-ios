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
/// - A collection: the page in front of the viewer, still, changed with the
///   page.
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

    /// A collection's page changed, or its cover arrived: its mirror follows.
    func refreshCollectionMirror() {
        guard showsCollection else { return }
        liveBackdrop.setStill(collectionMirrorStill)
    }

    #if DEBUG
    /// The band's state, for a spec.
    var debugLiveBackdrop: LiveMediaBackdrop { liveBackdrop }
    #endif
}
