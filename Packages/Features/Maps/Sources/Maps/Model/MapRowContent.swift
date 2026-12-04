import CoreModels
import Foundation

/// What the map's one row holds (#2703, the owner 2026-12-03/04):
///
/// ```
/// [🔍] [◉ fav] [▢ fav place] [◉ fav] │ [◉ friend·👥] [◉ follow] [◉ follow] …
/// ```
///
/// The search first, then the favourites in the viewer's order (people round,
/// places square — the map's own rule: squares for media, circles for the
/// rest), a thin separator, then everyone else the viewer follows. Pure, so
/// the order is pinned without a window (`MapRowContentTests`).
struct MapRowContent: Equatable {
    /// One person in the row.
    struct Person: Equatable {
        let favorite: MapFavorite
        /// A mutual follow: wears the friends glyph on the avatar's corner
        /// (`core.friends.fill`, #2603). A one-way follow wears nothing.
        let isFriend: Bool
        var id: ProfileID { favorite.profileID }
    }

    /// One favourite: a person or a place.
    enum Favorite: Equatable {
        case person(Person)
        case place(MapFavoritePlace)
    }

    /// One cell of the row, as the collection view keys it.
    enum Item: Hashable {
        case search
        case favoritePerson(ProfileID)
        case favoritePlace(String)
        case separator
        case person(ProfileID)
    }

    var favorites: [Favorite] = []
    var everyone: [Person] = []

    static let empty = MapRowContent()

    /// The row, cell by cell. The separator stands only between two
    /// non-empty groups: alone, it would separate nothing.
    var items: [Item] {
        var items: [Item] = [.search]
        items += favorites.map {
            switch $0 {
            case .person(let person): .favoritePerson(person.id)
            case .place(let place): .favoritePlace(place.url)
            }
        }
        if !favorites.isEmpty, !everyone.isEmpty { items.append(.separator) }
        items += everyone.map { .person($0.id) }
        return items
    }

    /// The row from what the map knows:
    /// - `favorites`: the viewer's list, in order (`MapFavoritesStore`);
    /// - `profiles`: the favourite people's identities, as hydrated — a
    ///   favourite whose profile could not be read is left out rather than
    ///   drawn faceless;
    /// - `following` and `friends`: the graph (`MapFavoritesProviding`); a
    ///   friend is someone followed who follows back, so a friend the
    ///   following list does not carry is still in the row;
    /// - `lastActive`: each person's latest geotagged post, when known
    ///   (`MapAuthorPostLocating`): the most active on the map come first,
    ///   then everyone else in alphabetical order.
    static func build(
        favorites: [MapFavoriteItem],
        profiles: [MapFavorite],
        following: [MapFavorite],
        friends: [MapFavorite],
        lastActive: [ProfileID: Date] = [:]
    ) -> MapRowContent {
        let friendIDs = Set(friends.map(\.profileID))
        var known: [ProfileID: MapFavorite] = [:]
        for person in friends + following + profiles { known[person.profileID] = person }

        let favoriteRows: [Favorite] = MapFavoriteItem.unique(favorites).compactMap { item in
            switch item {
            case .person(let id):
                return known[id].map { .person(Person(favorite: $0, isFriend: friendIDs.contains(id))) }
            case .place(let place):
                return .place(place)
            }
        }
        let favoriteIDs = Set(favorites.compactMap(\.profileID))
        var seen = Set<ProfileID>()
        let others = (following + friends).filter {
            !favoriteIDs.contains($0.profileID) && seen.insert($0.profileID).inserted
        }
        let everyone = ordered(others, lastActive: lastActive)
            .map { Person(favorite: $0, isFriend: friendIDs.contains($0.profileID)) }
        return MapRowContent(favorites: favoriteRows, everyone: everyone)
    }

    /// The most recently active on the map first (latest geotagged post),
    /// then the rest alphabetically — a tie on the date too.
    static func ordered(_ people: [MapFavorite], lastActive: [ProfileID: Date]) -> [MapFavorite] {
        people.sorted { lhs, rhs in
            switch (lastActive[lhs.profileID], lastActive[rhs.profileID]) {
            case let (left?, right?) where left != right: return left > right
            case (.some, nil): return true
            case (nil, .some): return false
            default: return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
        }
    }

    // MARK: - Lookups

    func person(_ id: ProfileID) -> Person? {
        for favorite in favorites {
            if case .person(let person) = favorite, person.id == id { return person }
        }
        return everyone.first { $0.id == id }
    }

    func place(_ url: String) -> MapFavoritePlace? {
        for favorite in favorites {
            if case .place(let place) = favorite, place.url == url { return place }
        }
        return nil
    }

    /// Whether the row still carries what `selection` points at.
    func contains(_ selection: MapRowSelection) -> Bool {
        switch selection {
        case .person(let id): person(id) != nil
        case .place(let url): place(url) != nil
        }
    }
}

/// The row's ONE selection (#2703 §2). Nothing selected is everyone, the
/// default; there is no "All" cell, no ✕ and no reset button.
enum MapRowSelection: Hashable, Sendable {
    case person(ProfileID)
    /// A favourite place, by its link.
    case place(String)

    /// What a tap on `tapped` leaves selected: that item, or — a second tap
    /// on the item already selected — nothing, which is everyone again.
    static func afterTap(_ tapped: MapRowSelection, current: MapRowSelection?) -> MapRowSelection? {
        tapped == current ? nil : tapped
    }

    /// The filter the map's query carries for this selection. A person's
    /// posts (`MapFilter.profile`); a place selects without filtering, since
    /// no place filter exists on the wire (#2703: the camera flies there
    /// instead, and the map shows everyone's posts around it).
    var filter: MapFilter? {
        switch self {
        case .person(let id): .profile(id)
        case .place: nil
        }
    }
}
