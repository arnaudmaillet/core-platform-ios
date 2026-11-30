import MapKit
import UIKit

// MapKit's callbacks, turned into the canvas's events (#2611): the region's
// moves into "starts moving" and "at rest", the realized views into markers
// shown (after their pop), the taps into one `didTap` each. Out of the map's
// controller, where they lived as its `MKMapViewDelegate` (#2388).

extension MapKitCanvas: MKMapViewDelegate {
    func mapView(_ mapView: MKMapView, rendererFor overlay: any MKOverlay) -> MKOverlayRenderer {
        countryLayer.renderer(for: overlay) ?? MKOverlayRenderer(overlay: overlay)
    }

    /// A zoom or a pan started: the map starts moving, and its motion is
    /// measured every frame until it rests (#2621).
    func mapView(_ mapView: MKMapView, regionWillChangeAnimated animated: Bool) {
        delegate?.canvasWillMove(self)
        motionMeter.start()
    }

    /// Settled: the gesture is over and so is MapKit's animation — at rest.
    func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
        motionMeter.stop()
        delegate?.canvasDidRest(self)
    }

    func mapView(_ mapView: MKMapView, didAdd views: [MKAnnotationView]) {
        // Land the ARRIVALS: scale-and-fade in, staggered across the batch.
        // This still fires for pins panning into the rendered region, not only
        // for a fresh query — which is what makes the map feel populated rather
        // than stamped.
        //
        // ⚠️ BUT NOT FOR EVERY VIEW MapKit HANDS OVER. It realizes the whole
        // visible set when the map comes back from a push, so popping the batch
        // meant the entire map re-landed on every return with nothing having
        // changed. The others are settled instead — explicitly, because a
        // recycled view can still be carrying a cancelled pop's alpha.
        let batch = MapAnnotationPop.partition(views, pending: pendingPopIn) { view in
            view.annotation.map { ObjectIdentifier($0 as AnyObject) }
        }
        for view in batch.arriving {
            if let annotation = view.annotation { pendingPopIn.remove(ObjectIdentifier(annotation as AnyObject)) }
        }
        // ⚠️ ONLY WHAT HAS SOMETHING TO SHOW LANDS. The map adds annotations
        // first and fetches their pictures second, never awaited, so popping
        // the whole batch lands bare squares that fill in afterwards. A marker
        // that is not dressed yet is held at zero and let in by its own report
        // — see `MapMarkerDressing` and `MapAnnotationPop.hold`.
        let dressed = batch.arriving.filter { ($0 as? any MapMarkerDressing)?.isDressed ?? true }
        let undressed = batch.arriving.filter { !(($0 as? any MapMarkerDressing)?.isDressed ?? true) }
        popChoreographer.popIn(dressed)
        popChoreographer.hold(undressed)
        popChoreographer.settle(batch.settled)
        delegate?.canvas(self, didShow: views.compactMap { $0.annotation as? any MapMarker })
    }

    func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
        #if DEBUG
        MapChurnCounters.viewFor += 1
        #endif
        if let flag = annotation as? CountryFlagAnnotation {
            return countryLayer.view(for: flag, in: mapView)
        }
        if let cluster = annotation as? MapComputedCluster {
            let view = mapView.dequeueReusableAnnotationView(
                withIdentifier: MapClusterAnnotationView.reuseIdentifier,
                for: annotation
            ) as? MapClusterAnnotationView
            view?.configure(
                with: cluster, dress: dress(for: cluster), imagePipeline: imagePipeline,
                iconCatalog: iconCatalog, previewCatalog: previewCatalog
            )
            // Instant tap — bypasses MapKit's ~0.3s selection delay.
            view?.onSelect = { [weak self, weak view] in
                guard let self else { return }
                noteInstantTap(on: cluster)
                delegate?.canvas(self, didTap: cluster, picture: view?.heroImage)
            }
            view?.onDressed = { [weak self, weak view] in
                guard let self, let view else { return }
                popChoreographer.release(view)
            }
            // Back from a flight: reclaim the place a flag disc took while
            // the marker was hidden (see `MapAnnotationView.onReappear`).
            view?.onReappear = { [weak self] view in self?.countryLayer.giveWay(to: view.frame) }
            return view
        }
        guard let pinAnnotation = annotation as? MapAnnotation else { return nil }
        let view = mapView.dequeueReusableAnnotationView(
            withIdentifier: MapAnnotationView.reuseIdentifier,
            for: annotation
        ) as? MapAnnotationView
        view?.configure(
            with: pinAnnotation.pin, dress: dress(for: pinAnnotation), imagePipeline: imagePipeline,
            iconCatalog: iconCatalog, previewCatalog: previewCatalog
        )
        view?.onSelect = { [weak self, weak view] in
            guard let self else { return }
            noteInstantTap(on: pinAnnotation)
            delegate?.canvas(self, didTap: pinAnnotation, picture: view?.heroImage)
        }
        view?.onTouchDown = { [weak self] in
            guard let self else { return }
            delegate?.canvas(self, touchDownOn: pinAnnotation)
        }
        view?.onTouchEnd = { [weak self] cancelled in
            guard let self else { return }
            delegate?.canvas(self, touchEndedOn: pinAnnotation, cancelled: cancelled)
        }
        view?.onDressed = { [weak self, weak view] in
            guard let self, let view else { return }
            popChoreographer.release(view)
        }
        view?.onReappear = { [weak self] view in self?.countryLayer.giveWay(to: view.frame) }
        return view
    }

    func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
        // Deselect immediately so the pin can be tapped again after dismissal.
        // The instant-tap recognizer normally fires first; this is the fallback
        // (and clears MapKit's own selection either way).
        guard let annotation = view.annotation else { return }
        mapView.deselectAnnotation(annotation, animated: false)
        // ⚠️ A COUNTRY'S FLAG DISC HAS TAKEN ITS TAP ALREADY (#760): its own
        // recognizer offered the country; MapKit's selection, landing a beat
        // later, read as a tap under the open offer and CLOSED it — the zoom
        // in and straight back out.
        guard Self.mapSelectionOpens(annotation), !isEchoOfInstantTap(annotation),
              let marker = annotation as? any MapMarker else { return }

        let thumbnail = (view as? MapAnnotationView)?.heroImage
            ?? (view as? MapClusterAnnotationView)?.heroImage
        delegate?.canvas(self, didTap: marker, picture: thumbnail)
    }

    // MARK: - The instant tap's echo (#760)

    /// Whether MapKit's selection of `annotation` opens it: never a country's
    /// flag disc, whose own recognizer took the tap (#760).
    static func mapSelectionOpens(_ annotation: any MKAnnotation) -> Bool {
        !(annotation is CountryFlagAnnotation)
    }

    private func noteInstantTap(on annotation: any MKAnnotation) {
        instantTap = (ObjectIdentifier(annotation as AnyObject), CACurrentMediaTime())
    }

    /// Whether `didSelect` for `annotation` is the echo of an instant tap
    /// already handled. ⚠️ (#760) The echo used to reach the feature's open
    /// with the offer the tap had just opened, and CLOSE it: the map zoomed
    /// in and straight back out.
    private func isEchoOfInstantTap(_ annotation: any MKAnnotation) -> Bool {
        guard let instantTap, instantTap.annotation == ObjectIdentifier(annotation as AnyObject) else { return false }
        return Self.isSelectionEcho(tappedAt: instantTap.at, now: CACurrentMediaTime())
    }

    /// MapKit selects ~0.3 s after the touch; a second deliberate tap on the
    /// same marker comes later than this. Pure, for tests.
    static func isSelectionEcho(tappedAt: CFTimeInterval, now: CFTimeInterval) -> Bool {
        now - tappedAt < 1.0
    }
}
