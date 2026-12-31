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
        // An ask under the fingers already answers this rest (#2758): no
        // settle's wait, the query refreshes it at once.
        let delay = movingQueries.answersAtRest(currentViewport) ? 0 : Self.settleDelay
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// The new zoom's posts while the fingers move (#2758): asked whenever
    /// the camera changed the answer — a new zoom band, the screen out of the
    /// last area asked for — at most every `MapFollowConfig.movingQueryInterval`.
    func queryWhileMoving() {
        guard !isGuestLocked else { return }
        let viewport = currentViewport
        guard movingQueries.shouldAskWhileMoving(viewport, now: CACurrentMediaTime()) else { return }
        pendingQuery?.cancel()
        viewModel.viewportChanged(viewport)
    }

    private func runQuery() {
        let viewport = currentViewport
        movingQueries.noteAsked(viewport, at: CACurrentMediaTime())
        viewModel.viewportChanged(viewport, atRest: true)
    }

    /// The viewport the map shows now, as the wire asks for it.
    private var currentViewport: MapViewport { Self.viewport(showing: canvas.region) }

    static func viewport(showing region: MapRegion) -> MapViewport {
        MapViewport.make(
            centerLat: region.center.latitude,
            centerLng: region.center.longitude,
            latitudeSpan: region.span.latitudeDelta,
            longitudeSpan: region.span.longitudeDelta
        )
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
        // Less what the viewer corrected away (#2928).
        // And the City and Country posts at their scale (#3103), a ring's
        // worth a place (#3161).
        readPlaceScale()
        groupFaces()
        let ahead = aheadPins
        let known = (pins.values + ahead).sorted { $0.postID.rawValue < $1.postID.rawValue }
        // One person's posts are few, and looked for: all of them.
        let country = viewModel.activeFilter == nil
            ? { [self] in mvp.places.book.home(of: $0, naming: .countries)?.id } : nil
        let ordered = mvp.places.scale.shown(correctedPins(known), author: authorID(of:), country: country)
        // The ceiling reads the bands from the same spans (#1907) — the map's
        // own posts', never those past its answer (#3213).
        let own = ahead.isEmpty ? ordered : ordered.filter { pins[$0.postID] != nil }
        depthClamp.spans = MapDepthClamp.spansByKind(of: own)
        #if DEBUG || LOAD_SUITE
        MapLoadBlock.measure { reconcile(ordered) }
        #else
        reconcile(ordered)
        #endif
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
