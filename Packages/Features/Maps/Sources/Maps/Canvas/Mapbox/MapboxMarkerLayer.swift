#if DEBUG
import CoreLocation
@preconcurrency import MapboxMaps
import UIKit

/// The markers' layer on Mapbox (#2612, epic #2607's model): every marker a
/// still bitmap in a `SymbolLayer`, fed by a `GeoJSONSource` — one feature per
/// marker, its picture an image added under its own id.
///
/// - **Always drawn** (the owner's density decision, option (a), 2026-11-29):
///   the layer allows overlap and ignores placement, so `MapClusterEngine`
///   decides what shows, as on MapKit. Mapbox's own placement drew 4–6
///   markers where MapKit shows 7–13: the basemap's labels won.
/// - **Order:** `symbol-sort-key` — an open marker over a locked one, then
///   the most liked on top (`sortKey`).
/// - **Hidden by feature state**, at once: `featured` while the featured view
///   stands on it, `concealed` while a transition's twin flies. No opacity
///   transition, or the hide would be a fade.
/// - **Appearing and leaving** are Mapbox's own: a feature added draws, a
///   feature removed is gone. No custom fade or pop (the owner).
enum MapboxMarkerLayerSpec {
    static let sourceID = "map-markers"
    static let layerID = "map-markers-layer"
    static let featuredKey = "featured"
    static let concealedKey = "concealed"

    static func imageID(_ markerID: String) -> String { "map-marker-\(markerID)" }

    /// A locked country's marker under every open one; among either, the
    /// most liked on top. Higher draws over lower when markers overlap.
    static func sortKey(isLocked: Bool, likes: Int) -> Double {
        (isLocked ? 0 : 1_000_000) + Double(min(max(likes, 0), 999_999))
    }

    /// One marker's feature: its id (feature state is keyed by it), its
    /// picture's image id, its order.
    static func feature(id: String, coordinate: CLLocationCoordinate2D, sortKey: Double) -> Feature {
        var feature = Feature(geometry: .point(Point(coordinate)))
        feature.identifier = .string(id)
        feature.properties = [
            "id": .string(id),
            "icon": .string(imageID(id)),
            "rank": .number(sortKey),
        ]
        return feature
    }

    static func source() -> GeoJSONSource {
        var source = GeoJSONSource(id: sourceID)
        source.data = .featureCollection(FeatureCollection(features: []))
        source.promoteId2 = .constant("id")
        return source
    }

    static func layer() -> SymbolLayer {
        var layer = SymbolLayer(id: layerID, source: sourceID)
        // ⚠️ NO SLOT: over the whole basemap, its place labels included. The
        // Standard style's `top` slot is still under its place and transit
        // labels — the district names were drawn across the markers.
        layer.iconImage = .expression(Exp(.get) { "icon" })
        layer.iconAllowOverlap = .constant(true)
        layer.iconIgnorePlacement = .constant(true)
        layer.symbolSortKey = .expression(Exp(.get) { "rank" })
        layer.iconOpacity = .expression(Exp(.switchCase) {
            Exp(.any) {
                Exp(.boolean) { Exp(.featureState) { featuredKey }; false }
                Exp(.boolean) { Exp(.featureState) { concealedKey }; false }
            }
            0
            1
        })
        layer.iconOpacityTransition = StyleTransition(duration: 0, delay: 0)
        return layer
    }
}

/// The layer's side effects on a live map: the source and the layer, the
/// features, the images and the feature state.
@MainActor
final class MapboxMarkerLayer {
    private weak var map: MapboxMap?
    /// Pending feature-state operations, held until they report.
    private var pending: [any Cancelable] = []
    private(set) var isInstalled = false

    init(map: MapboxMap) {
        self.map = map
    }

    /// Adds the source and the layer, once the style has loaded.
    func install() throws {
        guard let map, !isInstalled else { return }
        try map.addSource(MapboxMarkerLayerSpec.source())
        try map.addLayer(MapboxMarkerLayerSpec.layer())
        isInstalled = true
    }

    func add(_ features: [Feature]) {
        guard isInstalled, !features.isEmpty else { return }
        map?.addGeoJSONSourceFeatures(forSourceId: MapboxMarkerLayerSpec.sourceID, features: features)
    }

    func update(_ features: [Feature]) {
        guard isInstalled, !features.isEmpty else { return }
        map?.updateGeoJSONSourceFeatures(forSourceId: MapboxMarkerLayerSpec.sourceID, features: features)
    }

    func remove(_ ids: [String]) {
        guard isInstalled, !ids.isEmpty else { return }
        map?.removeGeoJSONSourceFeatures(forSourceId: MapboxMarkerLayerSpec.sourceID, featureIds: ids)
        for id in ids {
            try? map?.removeImage(withId: MapboxMarkerLayerSpec.imageID(id))
        }
    }

    /// Hands Mapbox `id`'s picture, new or redrawn.
    func setImage(_ image: UIImage, for id: String) throws {
        try map?.addImage(image, id: MapboxMarkerLayerSpec.imageID(id))
    }

    /// Sets one feature-state flag on `id`'s marker; `applied` once Mapbox has
    /// it.
    ///
    /// ⚠️ AN IDLE MAP DRAWS NOTHING NEW until something asks for a frame: the
    /// spike's fold waited forever for a marker shown back on a resting map.
    /// Every change asks for one (`triggerRepaint`), and the operation's handle
    /// is kept until it reports.
    func setState(_ key: String, _ on: Bool, for id: String, applied: (@MainActor () -> Void)? = nil) {
        guard let map, isInstalled else {
            applied?()
            return
        }
        let operation = map.setFeatureState(
            sourceId: MapboxMarkerLayerSpec.sourceID, featureId: id, state: [key: on]
        ) { _ in
            // Mapbox calls back on the main queue.
            MainActor.assumeIsolated { applied?() }
        }
        pending.append(operation)
        if pending.count > 32 { pending.removeFirst(pending.count - 32) }
        map.triggerRepaint()
    }
}
#endif
