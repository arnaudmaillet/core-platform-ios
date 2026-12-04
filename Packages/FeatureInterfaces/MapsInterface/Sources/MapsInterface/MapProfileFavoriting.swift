import CoreModels

/// Whether a person is one of the map's favourites, for screens outside Maps
/// — today the profile's "Add to Map Favourites" row.
///
/// ⚠️ ONE LIST, NO RAILS (#2703, the owner 2026-12-04). The map kept three
/// lists of people (its dock and the Friends and Following rows) and a
/// favourite had to say which it wanted; the row above the tab bar now holds
/// one ordered list of favourites, people and places mixed, so a person
/// either is a favourite or is not. The categories went with the rows.
///
/// A favourite here is a SHORTCUT, not a location: the map renders posts from
/// `geo_discovery.v1`, and nothing carries a person's position. A favourite
/// stands first in the map's row, where a tap shows only their posts.
///
/// It lives behind the Maps interface because the list does
/// (`MapFavoritesStore`): a caller must not import the Maps feature to know
/// who is in it. Async so a later list kept on the server needs no new shape.
public protocol MapProfileFavoriting: Sendable {
    /// Whether this person is in the map's favourites.
    func isFavorite(_ id: ProfileID) async -> Bool

    /// Puts this person in the favourites (at the end) or takes them out.
    /// Idempotent: asking for the state the list is already in writes nothing.
    func setFavorite(_ favorite: Bool, for id: ProfileID) async
}
