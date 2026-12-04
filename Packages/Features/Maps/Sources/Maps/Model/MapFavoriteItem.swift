import CoreModels
import Foundation

/// A place among the map's favourites (#1598, then #2703): what the place
/// page's "Add to Map Favourites" keeps.
///
/// The place's public link (`PlaceLink.url`, what its QR code carries) is its
/// identity: the one every route agrees on, the one no other device or mode
/// misreads. The name is what the row's long press and the sheet say.
public struct MapFavoritePlace: Codable, Hashable, Sendable {
    /// `PlaceLink.url`'s string: the place's identity.
    public let url: String
    /// What the row's long press and the sheet say: the place's name.
    public let name: String

    public init(url: String, name: String) {
        self.url = url
        self.name = name
    }
}

/// One favourite in the map's row (#2703): a person or a place, in the
/// viewer's order. The row draws a person round and a place square — the
/// map's own rule, squares for media and circles for the rest.
public enum MapFavoriteItem: Hashable, Sendable {
    case person(ProfileID)
    case place(MapFavoritePlace)

    /// What makes two favourites the same one: a person by id, a place by its
    /// link alone, so a place saved again under another spelling of its name
    /// is not a second favourite.
    public var key: String {
        switch self {
        case .person(let id): "person:" + id.rawValue
        case .place(let place): "place:" + place.url
        }
    }

    /// The person, when this favourite is one.
    public var profileID: ProfileID? {
        if case .person(let id) = self { return id }
        return nil
    }

    /// The place, when this favourite is one.
    public var place: MapFavoritePlace? {
        if case .place(let place) = self { return place }
        return nil
    }

    /// `items` with every repeat after the first dropped, in order: the list
    /// holds each favourite once, however it was written.
    static func unique(_ items: [MapFavoriteItem]) -> [MapFavoriteItem] {
        var seen = Set<String>()
        return items.filter { seen.insert($0.key).inserted }
    }
}

extension MapFavoriteItem {
    /// The stored form: one flat record per favourite, so the list is one
    /// JSON array in the defaults whatever kinds it mixes.
    struct Record: Codable, Equatable {
        var kind: String
        var id: String
        var name: String?

        init(_ item: MapFavoriteItem) {
            switch item {
            case .person(let id):
                kind = "person"
                self.id = id.rawValue
                name = nil
            case .place(let place):
                kind = "place"
                id = place.url
                name = place.name
            }
        }

        /// Nil for a kind this build does not know: a later build's favourite
        /// is skipped, not misread.
        var item: MapFavoriteItem? {
            switch kind {
            case "person": .person(ProfileID(id))
            case "place": .place(MapFavoritePlace(url: id, name: name ?? ""))
            default: nil
            }
        }
    }
}
