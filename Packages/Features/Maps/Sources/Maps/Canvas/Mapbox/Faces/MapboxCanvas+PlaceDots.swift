import CoreLocation
import Foundation
@preconcurrency import MapboxMaps

// A city or a country reduced to its small dot (#3161): too close to a bigger
// one's ring for a face, it opens as the map goes in.

extension MapboxCanvas {
    /// The place `id`'s dot stands for, while it is one.
    private func placeDot(_ id: String) -> PlacementPlaceDot? {
        faces.lastLayout?.placeDots[id]
    }

    /// The map goes to the place `id`'s dot stands for, just far enough for
    /// it to open. False: `id` is no place's dot.
    func openPlaceDot(_ id: String) -> Bool {
        guard let dot = placeDot(id) else { return false }
        countryLayer.onMapGesture?()
        // The viewer's own move, as a double tap's zoom: the face heard till
        // now goes out, and the rest looks in the viewfinder again.
        focusNav.viewerMoved()
        let zoom = Self.zoom(opening: dot, from: Double(map.cameraState.zoom))
        move(to: CameraOptions(center: dot.centre.coordinate, zoom: CGFloat(zoom)), motion: .standard, automatic: false)
        return true
    }

    /// The zoom at which `dot`'s place opens: one level doubles the map.
    nonisolated static func zoom(opening dot: PlacementPlaceDot, from zoom: Double) -> Double {
        zoom + max(log2(max(dot.opens, 1)), 0)
    }

    /// The place's dot as VoiceOver reads it: its name and its count.
    func placeDotWords(_ id: String) -> String? {
        guard let dot = placeDot(id) else { return nil }
        let hidden = faces.lastLayout?.groups[id]?.count ?? 0
        let place = store.entry(id).flatMap { placeNames.placeOf?($0.marker) }
        return Self.placeDotLabel(name: dot.place == place?.area.id ? place?.name : nil, posts: place?.posts ?? hidden + 1)
    }

    nonisolated static func placeDotLabel(name: String?, posts: Int) -> String {
        let count = posts == 1 ? "1 post" : "\(posts.formatted()) posts"
        return name.map { "\($0), \(count)" } ?? "\(count) here"
    }
}
