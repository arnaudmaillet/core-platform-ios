import CoreModels
import Foundation

/// The floor of a country view (#3238): each country's own.
///
/// ⚠️ NOT THE VIEW'S. Counted over the whole view, a busy country silenced the
/// others: once France came into the area asked for, Asia's posts older than
/// 48 h all left the map together, and came back when France went out of it
/// (the owner's iPhone, 2026-12-31). A globe seen close asks for a very wide
/// area, or for the whole world once a pole is in its frame, so a short swipe
/// was enough.
///
/// Two questions, the window and the last widening, asked together: a country
/// with fewer than `floor` posts in the first shows the second's.
extension MapRecentWindow {
    /// Whether `viewport` is framed as countries (`MapPlaceScale`), the hold
    /// of its threshold included.
    static func isByCountry(_ viewport: MapViewport) -> Bool {
        viewport.neLat - viewport.swLat >= MapPlaceScale.countryNamesSpan * (1 - MapPlaceScale.hold)
    }

    /// The last widening's period: the furthest back a quiet place reaches.
    static var furthest: TimeInterval { periods[periods.count - 1] }
    var furthestSince: Date { since(step: Self.periods.count - 1) }

    /// The window's answer, and the last widening's.
    func recentAndOlder(
        _ fetch: @escaping @Sendable (Date) async throws -> TileResult
    ) async throws -> (recent: TileResult, older: TileResult) {
        async let recent = fetch(since(step: 0))
        async let older = fetch(furthestSince)
        return try await (recent, older)
    }

    /// The posts a country view shows: the recent ones, and the older ones of
    /// the countries with fewer than `floor` recent posts. Pure.
    static func byCountry(recent: TileResult, older: TileResult, country: (MapPin) -> String) -> TileResult {
        var held: [String: Int] = [:]
        for pin in recent.pins { held[country(pin), default: 0] += 1 }
        let known = Set(recent.pins.map(\.postID))
        let added = older.pins.filter { !known.contains($0.postID) && held[country($0), default: 0] < floor }
        var result = TileResult(pins: recent.pins + added, tileCount: max(recent.tileCount, older.tileCount))
        result.period = added.isEmpty ? length : furthest
        result.isByCountry = true
        return result
    }

    /// The counts said by the same rule, and the countries counted further
    /// back. The cities keep the window's: a country view names none. Pure.
    static func byCountry(
        recent: [PostPlaceCount], older: [PostPlaceCount]
    ) -> (counts: [PostPlaceCount], quiet: Set<String>) {
        let busy = recent.filter { $0.area.kind != .country || $0.posts >= floor }
        let known = Set(busy.map(\.area.id))
        let quiet = older.filter { $0.area.kind == .country && !known.contains($0.area.id) }
        return (busy + quiet, Set(quiet.map(\.area.id)))
    }

    /// The country `pin` counts for: its own, the one whose borders hold it,
    /// or, at sea and in a disputed area, the 10° of ground round it.
    static func country(of pin: MapPin) -> String {
        if let area = pin.area, area.kind == .country { return area.id }
        if let area = CountryAtlas.shared.postArea(latitude: pin.latitude, longitude: pin.longitude) { return area.id }
        return "ground:\(Int((pin.latitude / 10).rounded(.down))),\(Int((pin.longitude / 10).rounded(.down)))"
    }
}
