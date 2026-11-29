import MediaCore
import UIKit

// What a marker is wearing NOW, read off the card it shows (`markerCard(for:)`)
// — what the transitions fly (`MapPinZoomSource`, `MapPinRevealSource`). Read
// through the canvas since #2611; they were `MKMapView` lookups before.
extension MapCanvas {
    /// The author face the marker for `annotation` is currently wearing.
    ///
    /// Asked of the VIEW rather than of the model, and asked late, because that
    /// is the picture on screen: the pin loads its avatar asynchronously, so the
    /// model can know a URL while the marker is still showing the fallback, and
    /// a transition must carry whichever of the two the viewer is looking at.
    func wornAvatar(for annotation: any MapMarker) -> UIImage? {
        markerCard(for: annotation)?.textAvatar
    }

    /// The marker's own picture — a media face's cover — read the same way and
    /// at the same moment as its author, and for the same reason: it arrives
    /// asynchronously, so an answer captured when the source was built is a
    /// guess about an image that had not loaded. Also the picture a tap hands
    /// the hero to fly.
    func wornCover(for annotation: any MapMarker) -> UIImage? {
        markerCard(for: annotation)?.imageView.image
    }

    /// The marker's ICON, read the same way and at the same moment as its author
    /// and its cover, and for the same reason.
    ///
    /// ⚠️ Without this a stand-in for an icon marker was BLANK: these builders
    /// make a fresh `PinCardView`, call `setFace(.icon)` — which hides the cover
    /// host, because an icon's alpha is its shape — and then never put any icon
    /// on it. The marker's own floor cannot help a card that was never told
    /// about the artwork, so the transition had a hole the resting marker did
    /// not. Now the stand-in carries the art when there is art, and falls to the
    /// same disc as the marker when there is not.
    func wornIcon(for annotation: any MapMarker) -> (art: AnimatedIconArt, phase: Int)? {
        markerCard(for: annotation)?.wornIcon
    }

    /// What the marker wears around its face — flag border, badge, lock — read
    /// off the view at the same moment as everything else it wears, so a
    /// transition carries the dress on screen rather than one recomputed.
    func wornDress(for annotation: any MapMarker) -> MapMarkerDress? {
        markerCard(for: annotation)?.dress
    }

    /// The marker's PREVIEW SHEET — a video marker's moving picture — read the
    /// same way and at the same moment as its cover, its author and its icon.
    ///
    /// ⚠️ Without it every flight off a video marker was a STILL. The card is
    /// documented as "the pin's exact twin", and it copied the face, the ring,
    /// the cover, the avatar and the icon — everything except the one layer
    /// that was moving. A marker visibly playing its clip froze the instant it
    /// was tapped, and the phase goes with the art so it freezes on the frame
    /// it was on rather than restarting.
    /// The frame the marker's preview sheet is showing right now (#625).
    func wornPreviewFrame(for annotation: any MapMarker) -> Int? {
        markerCard(for: annotation)?.previewDisplayedFrame
    }

    /// As it shows: held by the calm map, on the frame it stands on (#2599).
    func wornPreview(for annotation: any MapMarker) -> (art: AnimatedIconArt, phase: Int)? {
        markerCard(for: annotation)?.shownPreview
    }

    /// The calm map's holds on the marker for `annotation`, read with the
    /// rest of what it wears: a transition card takes them, so a still flies
    /// as a still and lands on one.
    func wornHolds(for annotation: any MapMarker) -> (icon: Bool, preview: Bool)? {
        markerCard(for: annotation).map { ($0.holdsIcon, $0.holdsPreview) }
    }
}
