import Foundation

/// What an author may publish on the map (#3098): the ceilings above their
/// own choice, and what the server can keep. The one answer to "what may be
/// sent for this place at this level".
public struct PostPlaceRules: Sendable, Equatable {
    /// Why a level is refused — what the author's screen says beside it
    /// (#3102).
    public enum Cap: Sendable, Equatable {
        /// 13–17: never finer than a neighbourhood (#2930).
        case under18
        /// Settings → Privacy → Location Sharing, City Level (#398).
        case cityLevel
        /// The same, Ghost Mode: on nobody's map.
        case ghostMode
    }

    public let isMinor: Bool
    /// The profile's own City Level (#398).
    public let isCityLevel: Bool
    /// The profile's Ghost Mode (#398).
    public let isGhost: Bool
    /// Whether the server keeps a post's level (core-platform-backend#1014).
    /// One that doesn't holds a bare point: a City post would show on a
    /// street, so City and Country are not offered there, nor ever sent.
    public let serverKeepsLevels: Bool

    public init(isMinor: Bool, isCityLevel: Bool, isGhost: Bool, serverKeepsLevels: Bool) {
        self.isMinor = isMinor
        self.isCityLevel = isCityLevel
        self.isGhost = isGhost
        self.serverKeepsLevels = serverKeepsLevels
    }

    /// The levels this server can hold, finest first: what the author is
    /// shown. One of them may still be refused (`cap(on:)`).
    public var offered: [PostPlacePrecision] {
        PostPlacePrecision.allCases.filter(serverHolds)
    }

    /// What refuses `level`, the strictest first; nil when it is allowed.
    public func cap(on level: PostPlacePrecision) -> Cap? {
        if isGhost, level.isFiner(than: .offMap) { return .ghostMode }
        if isCityLevel, level.isFiner(than: .city) { return .cityLevel }
        if isMinor, level.isFiner(than: .neighbourhood) { return .under18 }
        return nil
    }

    /// The level a post is published at when its author asked for
    /// `requested`: brought down to the ceilings, never up. A level the
    /// server cannot hold is off the map, never a finer one.
    public func published(_ requested: PostPlacePrecision) -> PostPlacePrecision {
        let allowed = PostPlacePrecision.allCases.first { level in
            !level.isFiner(than: requested) && cap(on: level) == nil
        }
        guard let allowed, serverHolds(allowed) else { return .offMap }
        return allowed
    }

    /// The level `choice` is published at. A wait the server can't keep is a
    /// neighbourhood for good, never the exact place at once.
    public func publishedLevel(of choice: PostPlaceChoice) -> PostPlacePrecision {
        let level = published(choice.level)
        guard level == .precise, choice.waitsForDeparture, !serverKeepsLevels else { return level }
        return .neighbourhood
    }

    /// Whether the exact place is sent for the server to hold back (#3104).
    public func waits(_ choice: PostPlaceChoice) -> Bool {
        choice.waitsForDeparture && choice.place != nil && publishedLevel(of: choice) == .precise
    }

    /// All that may leave the device about `choice`'s place: nil sends no
    /// place.
    public func sent(_ choice: PostPlaceChoice, in areas: PostPlaceAreas) -> PostPlacePoint? {
        guard let place = choice.place else { return nil }
        return areas.point(
            latitude: place.latitude, longitude: place.longitude, at: publishedLevel(of: choice)
        )
    }

    private func serverHolds(_ level: PostPlacePrecision) -> Bool {
        switch level {
        case .precise, .neighbourhood, .offMap: true
        case .city, .country: serverKeepsLevels
        }
    }
}
