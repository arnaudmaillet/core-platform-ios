import CoreModels
import Foundation

/// How many posts each city and each country holds on the map (#3103): what
/// the centre label's number says.
///
/// ⚠️ COUNTED BY THE SERVER, NEVER HERE: the app receives an area's
/// best-ranked posts only, so a count of the pins it holds would be a wrong
/// number. Until core-platform-backend#1014 lands, only the mock answers
/// (`MockGeoDiscoveryService.placeCounts`); a real server counts nothing, and
/// the map shows names alone (`MapPlaceCountsUnavailable`).
public protocol MapPlaceCounting: Sendable {
    /// Every place with a post published from `since` on, and how many. Nil:
    /// this server counts nothing.
    func placeCounts(since: Date) async -> [PostPlaceCount]?
}

/// A server that counts nothing yet.
public struct MapPlaceCountsUnavailable: MapPlaceCounting {
    public init() {}

    public func placeCounts(since: Date) async -> [PostPlaceCount]? { nil }
}
