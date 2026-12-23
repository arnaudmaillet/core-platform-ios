import CoreModels
import Foundation
import SwiftProtobuf

/// A post's map level on the wire (#3100, #3101), until the backend's own
/// field lands (core-platform-backend#1014: the author's choice kept with
/// the post, and a pin that says which city or country it stands for).
///
/// ⚠️ **NEVER SENT TO THE REAL SERVER.** It cannot hold a level yet, so the
/// composer writes this only where `PostPlaceRules.serverKeepsLevels` is
/// true: the mock. City and Country are not offered anywhere else.
///
/// It rides as ONE length-delimited field the contracts don't declare
/// (`fieldNumber`), as `PostVoiceWire` carries a voice:
/// `cpplace://v1?l=<level>&w=<1 waits>&i=<area id>&n=<name>&k=<country code>`.
/// The point itself stays in the message's own fields.
///
/// - **On a create request:** the level, and whether the server holds the
///   exact place back a while (#3104); it finds the area itself.
/// - **On a map pin:** the level, and the city or country it stands for.
public enum PostPlaceWire {
    /// Far from every declared field and from the other proposals.
    public static let fieldNumber = 9_510

    /// The level `message` carries; nil from a server that keeps none.
    public static func level(in message: some SwiftProtobuf.Message) -> PostPlacePrecision? {
        components(in: message).flatMap { value("l", in: $0) }.flatMap(PostPlacePrecision.init(rawValue:))
    }

    /// Whether a create request asks for its exact place to be held back.
    public static func waitsForDeparture(in message: some SwiftProtobuf.Message) -> Bool {
        components(in: message).flatMap { value("w", in: $0) } == "1"
    }

    /// The city or the country a pin standing at `latitude`, `longitude`
    /// stands for; nil for a post at a point.
    public static func area(
        in message: some SwiftProtobuf.Message, latitude: Double, longitude: Double
    ) -> PostPlaceArea? {
        guard let components = components(in: message), let id = value("i", in: components) else { return nil }
        let kind: PostPlaceArea.Kind
        switch level(in: message) {
        case .city: kind = .city
        case .country: kind = .country
        default: return nil
        }
        return PostPlaceArea(
            id: id, kind: kind, name: value("n", in: components), countryCode: value("k", in: components),
            latitude: latitude, longitude: longitude
        )
    }

    /// Adds `level`, and the area it stands for on a pin, to `message`.
    public static func write<Message: SwiftProtobuf.Message>(
        _ level: PostPlacePrecision, area: PostPlaceArea? = nil, waitsForDeparture: Bool = false,
        to message: inout Message
    ) {
        var components = URLComponents()
        components.scheme = scheme
        components.host = "v1"
        var items = [URLQueryItem(name: "l", value: level.rawValue)]
        if waitsForDeparture { items.append(URLQueryItem(name: "w", value: "1")) }
        if let area {
            items.append(URLQueryItem(name: "i", value: area.id))
            if let name = area.name { items.append(URLQueryItem(name: "n", value: name)) }
            if let code = area.countryCode { items.append(URLQueryItem(name: "k", value: code)) }
        }
        components.queryItems = items
        UnknownFieldWire.write(components.string ?? "", field: fieldNumber, to: &message)
    }

    private static let scheme = "cpplace"

    private static func components(in message: some SwiftProtobuf.Message) -> URLComponents? {
        UnknownFieldWire.string(field: fieldNumber, in: message)
            .flatMap(URLComponents.init(string:))
            .flatMap { $0.scheme == scheme ? $0 : nil }
    }

    private static func value(_ name: String, in components: URLComponents) -> String? {
        components.queryItems?.first { $0.name == name }?.value
    }
}
