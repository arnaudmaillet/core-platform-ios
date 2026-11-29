import MapKit
import MediaCore
import UIKit

/// A marker the calm map holds or lets move: a lone pin or a group, by the
/// face it shows — both wear a `PinCardView`.
@MainActor
protocol MapMotionMarker: MKAnnotationView {
    var card: PinCardView { get }
}

extension MapAnnotationView: MapMotionMarker {}
extension MapClusterAnnotationView: MapMotionMarker {}

/// The calm map: the map's motion (#2599, the owner, 2026-11-28: the map
/// made them seasick; made the map's behaviour on 2026-11-29, after their
/// device check). The map keeps a point of rest.
///
/// - **One media marker plays**: the one nearest the open part's centre,
///   picked by the map's centre pick (`MapCentrePick`: the text bubble's
///   rule, its give and its moment after the rest). A group counts as one
///   marker, by the face it shows. Every other preview stands on the frame
///   it shows (`PinCardView.holdsPreview`): no jump to the first.
/// - **One icon moves**: the featured text marker's, the one with the
///   bubble. Every other icon stands in its resting pose.
/// - **Nothing moves while the map does**: from the first frame of a pan, a
///   pinch or an animated region change (a zoom flight's included), through
///   the deceleration, to the pick after the rest.
/// - **Reduce Motion** stills everything, the picked marker included (a
///   hold lets go into the still policy). The hero flies the frame a marker
///   shows and holds what was held (`MKMapView.wornHolds(for:)`).
@MainActor
final class MapCalmMotion {
    typealias Marker = (annotation: any MKAnnotation, view: any MapMotionMarker)

    /// The pick after the rest.
    let restPick: MapRestPick
    /// The media marker that plays; nil while none does.
    private(set) var playing: (any MKAnnotation)?
    /// Whether the map rests and has picked: false from its first move to
    /// the pick after its rest — everything holds meanwhile.
    private(set) var hasPicked = false

    init(restPick: MapRestPick = MapRestPick()) {
        self.restPick = restPick
    }

    // MARK: - The map's moments

    /// The map starts to move: the pick waiting is dropped and every marker
    /// stands still, the playing one included.
    func mapWillMove(_ markers: [Marker]) {
        restPick.cancel()
        hasPicked = false
        apply(to: markers, featured: nil)
    }

    /// The pick after the rest: the media marker nearest `centre` plays —
    /// the one playing keeps it within the give — and the featured marker's
    /// icon moves.
    func rest(
        candidates: [(annotation: any MKAnnotation, point: CGPoint)], centre: CGPoint,
        markers: [Marker], featured: (any MKAnnotation)?
    ) {
        func id(_ annotation: any MKAnnotation) -> ObjectIdentifier { ObjectIdentifier(annotation as AnyObject) }
        let picked = MapCentrePick.pick(
            candidates: candidates.map { (id($0.annotation), $0.point) }, centre: centre, current: playing.map(id)
        )
        playing = candidates.first { id($0.annotation) == picked }?.annotation
        hasPicked = true
        apply(to: markers, featured: featured)
    }

    /// Holds or lets go each of `markers` — every marker the map shows, or
    /// those just added.
    func apply(to markers: [Marker], featured: (any MKAnnotation)?) {
        for marker in markers {
            let holds = Self.holds(marker.annotation, settled: hasPicked, playing: playing, featured: featured)
            marker.view.card.holdsPreview = holds.preview
            marker.view.card.holdsIcon = holds.icon
        }
    }

    // MARK: - The rules

    /// What a marker holds: everything while the map moves or before the
    /// pick; at rest, the preview unless it is the playing marker, the icon
    /// unless it is the featured one. Pure, for tests.
    static func holds(
        _ annotation: any MKAnnotation, settled: Bool, playing: (any MKAnnotation)?, featured: (any MKAnnotation)?
    ) -> (preview: Bool, icon: Bool) {
        let same = MapsViewController.same
        return (!settled || !same(annotation, playing), !settled || !same(annotation, featured))
    }

    /// The pin whose preview a marker plays: a lone media pin's, or a group's
    /// whose face is a media post — nil for a text or icon face, or a post
    /// with no baked preview.
    static func previewPin(of annotation: any MKAnnotation) -> MapPin? {
        let pin = (annotation as? MapAnnotation)?.pin ?? (annotation as? MapComputedCluster)?.representative
        guard let pin, PinCardView.Face.of(pin) == .media, pin.hasPreviewSheet else { return nil }
        return pin
    }
}

// MARK: - Transitions

extension MKMapView {
    /// The calm map's holds on the marker for `annotation`, read with the
    /// rest of what it wears: a transition card takes them, so a still flies
    /// as a still and lands on one.
    func wornHolds(for annotation: any MKAnnotation) -> (icon: Bool, preview: Bool)? {
        (view(for: annotation) as? any MapMotionMarker).map { ($0.card.holdsIcon, $0.card.holdsPreview) }
    }
}

extension PinCardView {
    /// The preview as it shows NOW: the one worn, or — held by the calm map —
    /// on the frame it stands on, for a transition card to take off on.
    var shownPreview: (art: AnimatedIconArt, phase: Int)? {
        guard holdsPreview, let preview = wornPreview else { return wornPreview }
        return (preview.art, previewDisplayedFrame ?? preview.phase)
    }

    /// Takes a marker's holds (`MKMapView.wornHolds(for:)`), before its icon
    /// and its preview are put on.
    func wearHolds(_ holds: (icon: Bool, preview: Bool)?) {
        holdsIcon = holds?.icon ?? false
        holdsPreview = holds?.preview ?? false
    }
}
