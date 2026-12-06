import UIKit

/// What a marker wears AROUND its face: the neutral ring and, for a locked
/// country's marker, the lock — as opposed to the post it shows.
///
/// ```
///   open      neutral ring           no badge
///   locked    neutral ring, its face darkened under a lock
/// ```
///
/// ⚠️ NO MARKER IS A PLACE ANY MORE (#2689, #2699): the map resolves every
/// marker's dress to the neutral ring and, for a locked country's, the lock
/// (`MapsViewController.dress(for:)`). The place looks — a country's flag
/// badge, a city's badge, the flag-gradient border — had their one producer
/// in the hierarchy band, gone with the clusters, and their drawing went
/// after it. The empty country's flag disc, the badge's other wearer, went too
/// (#2729).
///
/// One value, resolved by the map and read back off the marker by every
/// transition (`MapCanvas.markerCard(for:)?.dress`), so the card that flies or the
/// window that opens takes off wearing the marker's exact look.
///
/// The face decides one thing on its own, and the card applies it: a DRESSED
/// icon (an emote or GIF, which has no card around it) wears no border of any
/// kind, only the badge — see `PinCardView.applyFaceVisibility`.
struct MapMarkerDress: Equatable {
    /// The corner badge.
    enum Badge: Equatable {
        /// A locked country with nothing to show: the lock moves into the
        /// corner, because the flag already IS the face.
        case lock
    }

    /// The corner badge, or none.
    var badge: Badge?
    /// A locked country's marker: its face darkened, a lock over it, and a tap
    /// that offers the country instead of opening anything.
    var isLocked: Bool

    init(badge: Badge? = nil, isLocked: Bool = false) {
        self.badge = badge
        self.isLocked = isLocked
    }

    /// An open marker: the neutral ring, no badge.
    static let neutral = MapMarkerDress()

    /// The same look, openable — what a transition card wears. A locked marker
    /// never opens, so a card that somehow inherited the lock would be
    /// drawing a state no flight can be in.
    var unlocked: MapMarkerDress {
        var dress = self
        dress.isLocked = false
        return dress
    }
}
