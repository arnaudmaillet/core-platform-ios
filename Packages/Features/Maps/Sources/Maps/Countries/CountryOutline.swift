import CoreLocation
import Foundation

/// The geometry a country and a disputed area share: polygons (an outer ring
/// then its holes) in longitude/latitude, and their bounds for a cheap first
/// test.
enum CountryOutline {
    typealias Bounds = (minLon: Double, minLat: Double, maxLon: Double, maxLat: Double)

    /// The polygons of a record, `[longitude, latitude]` points, and their bounds.
    static func coordinates(of records: [[[[Double]]]]) -> ([[[CLLocationCoordinate2D]]], Bounds) {
        var minLon = 180.0, minLat = 90.0, maxLon = -180.0, maxLat = -90.0
        let polygons = records.map { polygon in
            polygon.map { ring in
                ring.map { point -> CLLocationCoordinate2D in
                    minLon = min(minLon, point[0]); maxLon = max(maxLon, point[0])
                    minLat = min(minLat, point[1]); maxLat = max(maxLat, point[1])
                    return CLLocationCoordinate2D(latitude: point[1], longitude: point[0])
                }
            }
        }
        return (polygons, (minLon, minLat, maxLon, maxLat))
    }

    /// Whether `coordinate` falls inside `polygons`: even-odd over every ring,
    /// so a hole (a lake, an enclave) is outside.
    static func polygons(
        _ polygons: [[[CLLocationCoordinate2D]]],
        within bounds: Bounds,
        contain coordinate: CLLocationCoordinate2D
    ) -> Bool {
        let x = coordinate.longitude, y = coordinate.latitude
        guard x >= bounds.minLon, x <= bounds.maxLon, y >= bounds.minLat, y <= bounds.maxLat else {
            return false
        }
        for polygon in polygons {
            var inside = false
            for ring in polygon where Self.ring(ring, contains: x, y) { inside.toggle() }
            if inside { return true }
        }
        return false
    }

    /// How far `coordinate` is from the outer rings of `polygons`, in degrees
    /// of latitude (longitude scaled by the latitude's cosine), or nil when it
    /// is farther than `limit` from the bounds.
    static func distance(
        from polygons: [[[CLLocationCoordinate2D]]],
        within bounds: Bounds,
        to coordinate: CLLocationCoordinate2D,
        limit: Double
    ) -> Double? {
        let x = coordinate.longitude, y = coordinate.latitude
        let scale = cos(y * .pi / 180)
        guard y >= bounds.minLat - limit, y <= bounds.maxLat + limit,
              (x - bounds.maxLon) * scale <= limit, (bounds.minLon - x) * scale <= limit else { return nil }
        var best = Double.infinity
        for polygon in polygons {
            guard let ring = polygon.first, ring.count > 1 else { continue }
            var previous = ring[ring.count - 1]
            for point in ring {
                let (ax, ay) = ((previous.longitude - x) * scale, previous.latitude - y)
                let (bx, by) = ((point.longitude - x) * scale, point.latitude - y)
                let (dx, dy) = (bx - ax, by - ay)
                let length = dx * dx + dy * dy
                let t = length == 0 ? 0 : min(1, max(0, -(ax * dx + ay * dy) / length))
                let (px, py) = (ax + t * dx, ay + t * dy)
                best = min(best, px * px + py * py)
                previous = point
            }
        }
        return best.squareRoot()
    }

    static func ring(_ ring: [CLLocationCoordinate2D], contains x: Double, _ y: Double) -> Bool {
        var inside = false
        var j = ring.count - 1
        for i in 0..<ring.count {
            let (xi, yi) = (ring[i].longitude, ring[i].latitude)
            let (xj, yj) = (ring[j].longitude, ring[j].latitude)
            if (yi > y) != (yj > y), x < (xj - xi) * (y - yi) / (yj - yi) + xi {
                inside.toggle()
            }
            j = i
        }
        return inside
    }
}

/// An area a post belongs to no country in (#2772): disputed, breakaway or
/// indeterminate, from Natural Earth 1:50m "Admin 0 – Breakaway, disputed
/// areas" (`Resources/disputed-areas.json`). The map draws its own disputed
/// areas from Mapbox's tiles; this list only decides ownership.
public struct DisputedArea: Sendable {
    /// Natural Earth's English name ("Crimea", "W. Sahara").
    public let name: String
    /// The countries covering part of it or touching it (ISO alpha-2), worked
    /// out at import (`Scripts/import-disputed-areas.py`). A post in the area
    /// opens once ANY of them is unlocked: no area is open for free, and none
    /// is given to one side.
    public let neighbours: [String]
    let polygons: [[[CLLocationCoordinate2D]]]
    let bounds: CountryOutline.Bounds

    public func contains(_ coordinate: CLLocationCoordinate2D) -> Bool {
        CountryOutline.polygons(polygons, within: bounds, contain: coordinate)
    }

    func distance(to coordinate: CLLocationCoordinate2D, within limit: Double) -> Double? {
        CountryOutline.distance(from: polygons, within: bounds, to: coordinate, limit: limit)
    }

    private struct Record: Decodable {
        let name: String
        let neighbours: [String]?
        let polygons: [[[[Double]]]]
    }

    static func load(from url: URL?) -> [DisputedArea] {
        guard let url, let data = try? Data(contentsOf: url),
              let records = try? JSONDecoder().decode([Record].self, from: data) else { return [] }
        return records.map { record in
            let (polygons, bounds) = CountryOutline.coordinates(of: record.polygons)
            return DisputedArea(
                name: record.name, neighbours: record.neighbours ?? [], polygons: polygons, bounds: bounds
            )
        }
    }
}

/// Where a post stands, for its lock (#2772): in a country, in a disputed
/// area, or nowhere (the open sea).
public enum PostTerritory: Sendable, Equatable {
    case country(String)
    /// A disputed area, with its neighbours: open once any of them is.
    case disputed(neighbours: [String])
    case nowhere

    /// The country a locked post offers, "" when it offers none: a disputed
    /// area's post offers no country, so the map never picks a side.
    public var countryCode: String {
        if case .country(let code) = self { return code }
        return ""
    }

    /// Whether the post opens for an account that has unlocked what
    /// `isUnlocked` says. A disputed area with no neighbour is open: nothing
    /// could ever unlock it.
    public func isOpen(_ isUnlocked: (String) -> Bool) -> Bool {
        switch self {
        case .country(let code): isUnlocked(code)
        case .disputed(let neighbours): neighbours.isEmpty || neighbours.contains(where: isUnlocked)
        case .nowhere: true
        }
    }
}
