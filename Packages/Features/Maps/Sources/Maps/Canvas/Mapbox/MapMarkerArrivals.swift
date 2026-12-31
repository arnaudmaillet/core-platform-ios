import CoreGraphics

/// The markers on their way to the map whose card is still to be built
/// (#3238): a few per frame, the nearest the middle of the map first.
///
/// ⚠️ ONE CARD IS CHEAP, A VIEWFUL IS A STALL. Zoomed right out, one move
/// brings about 60 posts; their cards built in the turn that brought them held
/// the main thread for up to 0.19 s on the owner's phone, about 2.4 ms each
/// (2026-12-31). The marker is in the store from the start; only its view
/// waits (`MapboxMarkerStore.Entry.view`).
///
/// Pure: the store keeps one, and builds what it says.
struct MapMarkerArrivals {
    /// A frame starts no other card once it has spent this on them.
    static let buildSeconds = 0.003
    /// The faces a frame draws beside the cards it built
    /// (`MapMarkerRedrawQueue`).
    static let drawsBeside = 1

    private struct Arrival {
        let id: String
        let point: MapPoint
    }

    /// In the order they came.
    private var waiting: [Arrival] = []

    var isEmpty: Bool { waiting.isEmpty }
    var count: Int { waiting.count }

    mutating func add(_ id: String, at point: MapPoint) {
        waiting.append(Arrival(id: id, point: point))
    }

    /// `ids` were built, or left before they were.
    mutating func remove(_ ids: Set<String>) {
        guard !waiting.isEmpty else { return }
        waiting.removeAll { ids.contains($0.id) }
    }

    /// The next to build, taken off: the nearest `centre` (nil: the first
    /// that came), the first that came between two as near.
    mutating func next(near centre: MapPoint?) -> String? {
        guard let centre else { return waiting.isEmpty ? nil : waiting.removeFirst().id }
        guard let nearest = waiting.indices.min(by: {
            Self.distance(waiting[$0].point, centre) < Self.distance(waiting[$1].point, centre)
        }) else { return nil }
        return waiting.remove(at: nearest).id
    }

    /// Squared, the short way round the globe.
    private static func distance(_ point: MapPoint, _ centre: MapPoint) -> Double {
        let across = abs(point.x - centre.x)
        let x = min(across, WebMercator.worldSide - across), y = point.y - centre.y
        return x * x + y * y
    }
}
