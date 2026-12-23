import Foundation

/// Where a post was made (#2216, #3100): a place the author picked, where the
/// camera shot it, where the imported picture was taken, or where the device
/// is. Every kind of post may carry one.
///
/// ⚠️ **THE EXACT POINT, SO IT STAYS ON THE DEVICE.** It may be kept in a
/// draft; what is sent is what `PostPlaceRules.sent(_:in:)` makes of it.
/// Never log it, never ask a service to name it: name the point that may be
/// sent instead.
public struct PostPlace: Sendable, Equatable, Hashable, Codable {
    /// Who said so. A place the author picked is kept until they change it;
    /// the others follow the post's pictures and the device.
    public enum Origin: String, Sendable, Codable {
        /// The author: found by its name, or touched on the map.
        case picked
        /// The post's picture or clip: where it was taken, or shot.
        case media
        /// The device's position.
        case device
    }

    /// What the author picked, as the composer shows it: "Skatepark de
    /// Bercy". Nil for a point no one named.
    public let name: String?
    public let latitude: Double
    public let longitude: Double
    public let origin: Origin

    public init(name: String? = nil, latitude: Double, longitude: Double, origin: Origin = .picked) {
        self.origin = origin
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
    }
}

/// What the author chose for a post on the map (#3100): the place, if one is
/// known, and how precisely others see it. What a composer holds, a draft
/// keeps and a publish is handed.
public struct PostPlaceChoice: Sendable, Equatable, Hashable, Codable {
    /// Nil: none known (yet). The post publishes off the map.
    public var place: PostPlace?
    public var level: PostPlacePrecision
    /// "Show it after I leave" (#3104): an exact place first shows around its
    /// neighbourhood, and becomes exact `departureDelay` later, by the
    /// server's clock. Means nothing at another level.
    public var waitsForDeparture: Bool

    /// How long an exact place waits for its author to have gone.
    public static let departureDelay: TimeInterval = 3 * 60 * 60

    public init(place: PostPlace? = nil, level: PostPlacePrecision = .standard, waitsForDeparture: Bool = false) {
        self.place = place
        self.level = level
        self.waitsForDeparture = waitsForDeparture
    }

    /// A draft kept before the wait existed has none.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        place = try values.decodeIfPresent(PostPlace.self, forKey: .place)
        level = try values.decode(PostPlacePrecision.self, forKey: .level)
        waitsForDeparture = try values.decodeIfPresent(Bool.self, forKey: .waitsForDeparture) ?? false
    }

    /// The author wants the post on no map.
    public static let offMap = PostPlaceChoice(level: .offMap)

    /// What a CreatePost key covers of the choice (#795): another place, or
    /// another level, is another post. Empty when nothing is sent.
    public var intentContent: String {
        guard let place, level != .offMap else { return "" }
        let wait = level == .precise && waitsForDeparture ? "+wait" : ""
        return "\(level.rawValue)\(wait):\(place.latitude),\(place.longitude)"
    }
}
