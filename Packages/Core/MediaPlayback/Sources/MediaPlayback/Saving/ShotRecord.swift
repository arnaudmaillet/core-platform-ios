import AVFoundation
import CoreLocation

/// Where and when a clip was shot, as its own file says.
///
/// ⚠️ **READ ON THE PHONE, FOR THE AUTHOR'S OWN USE.** An exported file no
/// longer says either (#3099); this is how the copy that goes into the author's
/// photo library keeps them. Nothing here is ever sent.
public struct ShotRecord: Equatable, Sendable {
    public let latitude: Double?
    public let longitude: Double?
    public let moment: Date?

    public var location: CLLocation? {
        guard let latitude, let longitude else { return nil }
        return CLLocation(latitude: latitude, longitude: longitude)
    }

    public static func read(from file: URL) async -> ShotRecord {
        let asset = AVURLAsset(url: file)
        let items = (try? await asset.load(.metadata)) ?? []
        let places = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: .commonIdentifierLocation)
        let spelled = try? await places.first?.load(.stringValue)
        let point = spelled.flatMap(Self.point(iso6709:))
        let created = try? await asset.load(.creationDate)
        let moment = try? await created?.load(.dateValue)
        return ShotRecord(latitude: point?.latitude, longitude: point?.longitude, moment: moment)
    }

    /// The point `text` names in decimal degrees ("+48.8566+002.3522+035.000/"),
    /// which is how a phone writes it, or nil for anything else.
    public static func point(iso6709 text: String) -> (latitude: Double, longitude: Double)? {
        guard let match = text.wholeMatch(of: #/([+-]\d{1,2}(?:\.\d+)?)([+-]\d{1,3}(?:\.\d+)?)(?:[+-].*)?\/?/#),
              let latitude = Double(match.1), let longitude = Double(match.2),
              abs(latitude) <= 90, abs(longitude) <= 180
        else { return nil }
        return (latitude, longitude)
    }
}
