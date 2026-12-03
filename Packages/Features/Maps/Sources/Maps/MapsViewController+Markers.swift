import CoreModels
import CoreNavigation
import DesignSystem
import FeedInterface
import LaunchArguments
import LocalStore
import MapsInterface
import MediaCore
import MediaPlayback
import PostGrid
import Transitions
import UIKit

// Querying and the markers (#2388, out of the map's file)
extension MapsViewController {
    // MARK: - Querying

    func scheduleQuery() {
        pendingQuery?.cancel()
        // Nothing to fetch for the guest without location: they roam the
        // countries' own layer (#564, #1907). Unlocking flies somewhere, and
        // that settle queries.
        guard !isGuestLocked else { return }
        let work = DispatchWorkItem { [weak self] in self?.runQuery() }
        pendingQuery = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.settleDelay, execute: work)
    }

    private func runQuery() {
        let region = canvas.region
        let viewport = MapViewport.make(
            centerLat: region.center.latitude,
            centerLng: region.center.longitude,
            latitudeSpan: region.span.latitudeDelta,
            longitudeSpan: region.span.longitudeDelta
        )
        viewModel.viewportChanged(viewport)
    }

    // MARK: - Markers

    /// Re-lays-out the map from the current pin model: one marker per pin (a
    /// `MapAnnotation`), reconciled against what's on the map — a surviving
    /// marker updated in place, the new added, the gone removed. The packed
    /// faces (#2628, the map's only markers since #2676) take every pin on its
    /// own: their placement packs, shrinks and dots them, with no counts and no
    /// groups.
    ///
    /// Stable markers are LEFT ON THE MAP and updated in place — never removed
    /// and re-added — so they don't flicker. A marker keys off its post id.
    func reconcileMarkers() {
        #if DEBUG
        MapChurnCounters.reconciles += 1
        let reconcileStart = DispatchTime.now().uptimeNanoseconds
        let pinFingerprint = pins.count &* 31 &+ (pins.keys.first?.rawValue.hashValue ?? 0)
        if pinFingerprint == lastReconciledPinFingerprint { MapChurnCounters.withUnchangedPins += 1 }
        lastReconciledPinFingerprint = pinFingerprint
        defer {
            MapChurnCounters.recordReconcile(
                micros: Int((DispatchTime.now().uptimeNanoseconds - reconcileStart) / 1_000)
            )
        }
        #endif
        // ⚠️ A ZERO SCALE IS NOT A ZOOM, IT IS A NOT-YET: the map is re-attached
        // and its rect has not resolved. Deferred: `layoutPending` is what the
        // next real layout drains.
        guard currentZoomScale > 0 else {
            layoutPending = true
            return
        }
        // ⚠️ SORTED: a dictionary's values re-order whenever it is mutated, and
        // the markers' order is the faces' placement order.
        let ordered = pins.values.sorted { $0.postID.rawValue < $1.postID.rawValue }
        // The ceiling reads the bands from the same spans (#1907).
        depthClamp.spans = MapDepthClamp.spansByKind(of: ordered)
        reportCountriesWithMarkers(ordered)
        reconcile(ordered)
    }

    /// Tells the country layer which countries a post marker now stands for,
    /// so a country with posts does not also wear an empty country's disc.
    private func reportCountriesWithMarkers(_ ordered: [MapPin]) {
        var codes = Set<String>()
        for pin in ordered {
            let code = countryCode(of: pin)
            if !code.isEmpty { codes.insert(code) }
        }
        countryLayer.setCountriesWithMarkers(codes)
    }

    /// Reconciles `ordered` against the markers on the map. See
    /// `reconcileMarkers`.
    private func reconcile(_ ordered: [MapPin]) {
        var target = Set<String>()
        target.reserveCapacity(ordered.count)
        var toAdd: [any MapMarker] = []

        // One pin, one identity — reuse or reclaim by post id.
        for pin in ordered {
            let id = Self.singleIdentity(pin.postID)
            target.insert(id)
            if let existing = displayed[id] {
                update(existing, to: pin)
            } else if let reclaimed = canvas.reclaimMarker(id) {
                update(reclaimed, to: pin)
                displayed[id] = reclaimed
            } else {
                let annotation = MapAnnotation(pin: pin)
                displayed[id] = annotation
                toAdd.append(annotation)
            }
        }

        // Departures: the still-shown markers no pin claimed. Hand them to
        // the canvas, which removes them from the map. They leave `displayed`
        // now — the canvas is their sole owner until then.
        let departing = displayed.filter { !target.contains($0.key) }
        for id in departing.keys { displayed[id] = nil }
        canvas.removeMarkers(departing.map { (id: $0.key, marker: $0.value) })

        #if DEBUG
        MapChurnCounters.added += toAdd.count
        MapChurnCounters.departed += departing.count
        #endif
        if !toAdd.isEmpty {
            canvas.addMarkers(toAdd)
        }
    }

    static func singleIdentity(_ postID: PostID) -> String { "p:" + postID.rawValue }
}
