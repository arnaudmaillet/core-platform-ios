import CoreModels
import Foundation

/// What the map's one row shows, item by item (#2703, #2712):
///
/// ```
/// [◉ new follow] [◉ fav] [▢ fav place] [◉ friend·👥] [◉ follow] …
/// ```
///
/// People round, places square (the map's own rule: squares for media,
/// circles for the rest), each in its own glass bubble, in the order
/// `MapRowRoster` derives (`MapRowOrder`). No search and no separator any
/// more (#2712, the owner 2026-12-04: the 🔍 sheet goes, the row is
/// navigation only). Each person appears once.
struct MapRowContent: Equatable {
    /// One person in the row.
    struct Person: Equatable {
        let favorite: MapFavorite
        /// A mutual follow: wears the friends glyph on the avatar's corner
        /// (`core.friends.fill`, #2603). A one-way follow wears nothing.
        let isFriend: Bool
        /// A map favourite: the long press offers "Remove from Favourites".
        let isFavorite: Bool
        /// They have a map post the viewer hasn't seen (#2813): the face wears
        /// the brand ring (`MapRowUnseen`).
        var hasUnseen = false
        /// How much of that ring is left (#2934, `-map-mvp`): it empties as
        /// the viewer watches their new posts (`MapRowStories.ringLeft`). 1:
        /// the closed ring.
        var ringLeft: Double = 1
        var id: ProfileID { favorite.profileID }
    }

    /// One seat of the row: a person or a favourite place.
    enum Entry: Equatable {
        case person(Person)
        case place(MapFavoritePlace)

        var item: Item {
            switch self {
            case .person(let person): .person(person.id)
            case .place(let place): .place(place.url)
            }
        }
    }

    /// One cell of the row, as the collection view keys it.
    enum Item: Hashable {
        case person(ProfileID)
        case place(String)
    }

    var entries: [Entry] = []

    static let empty = MapRowContent()

    /// The row, cell by cell.
    var items: [Item] { entries.map(\.item) }

    // MARK: - Lookups

    func person(_ id: ProfileID) -> Person? {
        for entry in entries {
            if case .person(let person) = entry, person.id == id { return person }
        }
        return nil
    }

    func place(_ url: String) -> MapFavoritePlace? {
        for entry in entries {
            if case .place(let place) = entry, place.url == url { return place }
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

    /// The selection a row item stands for.
    init(_ item: MapRowContent.Item) {
        switch item {
        case .person(let id): self = .person(id)
        case .place(let url): self = .place(url)
        }
    }

    /// The row item it points at.
    var item: MapRowContent.Item {
        switch self {
        case .person(let id): .person(id)
        case .place(let url): .place(url)
        }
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
