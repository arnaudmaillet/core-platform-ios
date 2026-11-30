#if DEBUG
@preconcurrency import MapboxMaps
import UIKit

/// Where the marker store draws its markers (#2628): #2624's symbol layer
/// (`MapboxMarkerLayer`), or — `-map-packed-markers` — the packed faces in
/// Metal (`MapFacesScene`). The store keeps every marker's entry, model view,
/// picture watch and redraw queue either way; only the drawing differs.
@MainActor
protocol MapboxMarkerSurface: AnyObject {
    /// Whether its layer is in the style yet.
    var isInstalled: Bool { get }
    /// Adds its layer, once the style has loaded.
    func install() throws
    /// Markers join, by their features (`MapboxMarkerLayerSpec.feature`).
    func add(_ features: [Feature])
    /// Markers moved or changed order.
    func update(_ features: [Feature])
    /// Markers left.
    func remove(_ ids: [String])
    /// `entry`'s picture, new or redrawn; `render` is its model view drawn
    /// to a bitmap, which the symbol layer shows.
    func setPicture(of entry: MapboxMarkerStore.Entry, render: () -> UIImage) throws
    /// One state flag (`featured`, `concealed`) on a marker; `applied` once
    /// the next frame will draw it.
    func setState(_ key: String, _ on: Bool, for id: String, applied: (@MainActor () -> Void)?)
}

extension MapboxMarkerLayer: MapboxMarkerSurface {
    func setPicture(of entry: MapboxMarkerStore.Entry, render: () -> UIImage) throws {
        try setImage(render(), for: entry.id)
    }
}
#endif
