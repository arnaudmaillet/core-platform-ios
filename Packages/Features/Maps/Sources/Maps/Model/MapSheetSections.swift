import CoreModels
import Foundation

/// What the 🔍 sheet lists (#2703 §4): two sections, People and Places,
/// searched together. Pure, so the sections, the search and the reorder are
/// pinned without a screen (`MapSheetSectionsTests`).
///
/// - **People** are the favourite people first, in the viewer's order, then
///   everyone else the viewer follows, in the row's order (friends and
///   follows together, most active on the map first).
/// - **Places** are the favourite places, in the viewer's order: a place is
///   only known to the map once it is a favourite.
///
/// The Active and Available sections and their capacity went with the
/// second row (`MapSubFilterSections`, max 6).
struct MapSheetSections: Equatable {
    struct PersonRow: Equatable {
        let person: MapRowContent.Person
        let isFavorite: Bool
    }

    var people: [PersonRow] = []
    var places: [MapFavoritePlace] = []

    /// The sections for `favorites` (the viewer's list) over everyone `row`
    /// knows, narrowed to `query`.
    static func make(row: MapRowContent, favorites: [MapFavoriteItem], query: String = "") -> MapSheetSections {
        var known: [ProfileID: MapRowContent.Person] = [:]
        var order: [ProfileID] = []
        for favorite in row.favorites {
            if case .person(let person) = favorite, known[person.id] == nil {
                known[person.id] = person
                order.append(person.id)
            }
        }
        for person in row.everyone where known[person.id] == nil {
            known[person.id] = person
            order.append(person.id)
        }
        let favoriteIDs = favorites.compactMap(\.profileID).filter { known[$0] != nil }
        let favoriteSet = Set(favoriteIDs)
        let people = favoriteIDs.compactMap { known[$0].map { PersonRow(person: $0, isFavorite: true) } }
            + order.filter { !favoriteSet.contains($0) }.compactMap { known[$0].map { PersonRow(person: $0, isFavorite: false) } }
        let places = favorites.compactMap(\.place)
        let terms = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !terms.isEmpty else { return MapSheetSections(people: people, places: places) }
        return MapSheetSections(
            people: people.filter { matches(terms, $0.person.favorite.title, $0.person.favorite.handle) },
            places: places.filter { matches(terms, $0.name, nil) }
        )
    }

    /// A row matches when its name or its handle holds the query, ignoring
    /// case and accents; a leading "@" searches handles the way they are
    /// written.
    static func matches(_ query: String, _ title: String, _ handle: String?) -> Bool {
        let needle = query.hasPrefix("@") ? String(query.dropFirst()) : query
        guard !needle.isEmpty else { return true }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return title.range(of: needle, options: options) != nil
            || (handle?.range(of: needle, options: options) != nil)
    }

    /// How many of `people` are favourites: they lead the section, and only
    /// they can be dragged.
    var favoritePeopleCount: Int { people.prefix { $0.isFavorite }.count }

    /// The favourites after a drag within one kind: the person (or place) at
    /// `from` among the favourites OF THAT KIND moves to `to`, and the other
    /// kind keeps its seats in the mixed list.
    static func reordered(
        _ favorites: [MapFavoriteItem], people: Bool, from: Int, to: Int
    ) -> [MapFavoriteItem] {
        let isKind: (MapFavoriteItem) -> Bool = { people ? $0.profileID != nil : $0.place != nil }
        var kind = favorites.filter(isKind)
        guard kind.indices.contains(from), kind.indices.contains(to), from != to else { return favorites }
        kind.insert(kind.remove(at: from), at: to)
        var next = kind.makeIterator()
        return favorites.map { isKind($0) ? next.next() ?? $0 : $0 }
    }
}
