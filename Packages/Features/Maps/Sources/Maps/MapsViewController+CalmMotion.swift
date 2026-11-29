import MapKit
import UIKit

// The map's centre picks at the map's moments — the text bubble's marker
// (#2203) and the calm map's (#2599, `MapCalmMotion`) — and the calm map's
// side of them.
extension MapsViewController {
    // MARK: - The map's moments

    /// The map starts to move.
    func centrePicksRegionWillChange() {
        textBubbleRegionWillChange()
        calmMotion.mapWillMove(calmMotionMarkers())
    }

    /// The map rests: each pick runs a moment later, unless it moves again.
    func centrePicksRegionSettled() {
        textBubbleRegionSettled()
        scheduleCalmMotionPick()
    }

    /// Markers arrived: they hold, or play, as the calm map's rule says —
    /// and once the map rests, the pick may find a nearer one.
    func centrePicksViewsAdded(_ views: [MKAnnotationView]) {
        textBubbleViewsAdded(views)
        let added = views.compactMap { view -> MapCalmMotion.Marker? in
            guard let marker = view as? any MapMotionMarker, let annotation = marker.annotation else { return nil }
            return (annotation, marker)
        }
        calmMotion.apply(to: added, featured: textBubbleFeatured)
        if !isRegionTransitioning { scheduleCalmMotionPick() }
    }

    // MARK: - The calm map

    /// The featured marker changed: its icon is the one that moves.
    func calmMotionFeaturedChanged(from before: (any MKAnnotation)?, to after: (any MKAnnotation)?) {
        let changed = [before, after].compactMap { annotation -> MapCalmMotion.Marker? in
            guard let annotation, let marker = mapView.view(for: annotation) as? any MapMotionMarker else { return nil }
            return (annotation, marker)
        }
        calmMotion.apply(to: changed, featured: after)
    }

    /// Every marker the map shows that can move: lone pins and groups.
    private func calmMotionMarkers() -> [MapCalmMotion.Marker] {
        mapView.annotations.compactMap { annotation -> MapCalmMotion.Marker? in
            guard let marker = mapView.view(for: annotation) as? any MapMotionMarker else { return nil }
            return (annotation, marker)
        }
    }

    /// The calm map's pick, `MapCentrePick.settleDelay` after the rest, once.
    private func scheduleCalmMotionPick() {
        calmMotion.restPick.schedule { [weak self] in
            guard let self, !isRegionTransitioning else { return }
            updateCalmMotion()
        }
    }

    /// The media marker nearest the open part's centre plays — a group by its
    /// face — and the featured marker's icon moves; the rest hold.
    private func updateCalmMotion() {
        let markers = calmMotionMarkers()
        let open = textBubbleOpenRect
        let candidates = markers.compactMap { marker -> (annotation: any MKAnnotation, point: CGPoint)? in
            guard MapCalmMotion.previewPin(of: marker.annotation) != nil else { return nil }
            let point = mapView.convert(marker.annotation.coordinate, toPointTo: mapView)
            return open.contains(point) ? (marker.annotation, point) : nil
        }
        calmMotion.rest(
            candidates: candidates, centre: CGPoint(x: open.midX, y: open.midY),
            markers: markers, featured: textBubbleFeatured
        )
    }
}
