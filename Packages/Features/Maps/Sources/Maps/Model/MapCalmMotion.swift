import MediaCore
import UIKit

/// A marker on the calm map: a lone pin or a group, by the face it shows —
/// both wear a `PinCardView`. A view, where the engine draws markers as views
/// (MapKit's `MapAnnotationView`, `MapClusterAnnotationView`).
@MainActor
protocol MapMotionMarker: UIView {
    var card: PinCardView { get }
    /// Dresses its icon again for the device's motion policy.
    func redressIcon()
}

/// The calm map: the map's motion (#2599, the owner, 2026-11-28: the map
/// made them seasick; #2610, 2026-11-29: one featured post of any type).
///
/// - **No marker moves.** Every marker stands on its still: a cover, an
///   avatar, an icon in its resting pose, a preview sheet on the frame it
///   shows. No sprite sheet advances and no icon animates, at rest or while
///   the map moves — the featured marker's included.
/// - **Only the featured post moves** (`MapsViewController+Featured`): its
///   preview unfolds out of its marker, and a video plays there, live — the
///   only player on the map — while the map rests or moves slowly (#2621:
///   the preview follows a slow map, `MapLivePick`).
/// - **Reduce Motion** stills the same things, as before.
/// - The hero flies the frame a marker shows and holds what was held
///   (`PinCardView.wornHolds`).
@MainActor
enum MapCalmMotion {
    /// Stills `card`: its preview sheet and its icon hold. A marker's card is
    /// stilled once, when its view is made: a recycled view keeps it.
    static func still(_ card: PinCardView) {
        card.holdsPreview = true
        card.holdsIcon = true
    }
}

extension PinCardView {
    /// The preview as it shows NOW: the one worn, or — held by the calm map —
    /// on the frame it stands on, for a transition card to take off on.
    var shownPreview: (art: AnimatedIconArt, phase: Int)? {
        guard holdsPreview, let preview = wornPreview else { return wornPreview }
        return (preview.art, previewDisplayedFrame ?? preview.phase)
    }

    /// The calm map's holds on this card, read with the rest of what it
    /// wears: a transition card takes them (`wearHolds`), so a still flies as
    /// a still and lands on one.
    var wornHolds: (icon: Bool, preview: Bool) { (holdsIcon, holdsPreview) }

    /// Takes a marker's holds (`PinCardView.wornHolds`), before its icon
    /// and its preview are put on.
    func wearHolds(_ holds: (icon: Bool, preview: Bool)?) {
        holdsIcon = holds?.icon ?? false
        holdsPreview = holds?.preview ?? false
    }
}
