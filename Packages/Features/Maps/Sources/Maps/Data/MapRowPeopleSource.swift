import CoreModels
import Foundation

/// One person the map's row can show (#2712): who, and what decides their
/// seat — a follow's date, a friendship, their latest post on the map.
public struct MapRowPerson: Equatable, Sendable {
    public let person: MapFavorite
    /// A mutual follow: wears the friends glyph (`core.friends.fill`, #2603).
    public var isFriend: Bool
    /// The viewer follows them. A favourite the viewer does not follow is
    /// still in the row; anyone else is not.
    public var isFollowing: Bool
    /// When the viewer followed them, when known: a follow younger than 24 h
    /// leads the row (`MapRowOrder.recentWindow`).
    public var followedAt: Date?
    /// Their latest geotagged post, when known: the most recently active on
    /// the map come first within a group.
    public var lastActive: Date?

    public var id: ProfileID { person.profileID }

    public init(
        person: MapFavorite, isFriend: Bool, isFollowing: Bool = true, followedAt: Date? = nil, lastActive: Date? = nil
    ) {
        self.person = person
        self.isFriend = isFriend
        self.isFollowing = isFollowing
        self.followedAt = followedAt
        self.lastActive = lastActive
    }
}

/// One page of the row's people, and the cursor of the next (nil: the end).
public struct MapRowPeoplePage: Equatable, Sendable {
    public let people: [MapRowPerson]
    public let next: String?

    public init(people: [MapRowPerson], next: String?) {
        self.people = people
        self.next = next
    }
}

/// Where the map's row reads its people (#2712, the owner 2026-12-04: "la
/// liste affiche tous les favoris, friends et follow (sans tous charger, avec
/// pagination et appel au backend)").
///
/// **What a page carries, in the row's order** (`MapRowOrder`): people
/// followed in the last 24 h, newest first, then friends, then everyone
/// else followed, each group most recently active on the map first. The
/// favourites are NOT placed by the source: they live on the device
/// (`MapFavoritesStore`, no backend contract), so the client seats them
/// itself (`MapRowRoster`) and a favourite changed never shifts the source's
/// cursor.
///
/// ⚠️ NO ENDPOINT YET. The need is asked of the backend in
/// arnaudmaillet/core-platform-backend#1000; until it lands the composition
/// root hands `MapRowPeopleOverGraph`, which pages the follow graph on the
/// device (the mock's on the mock).
public protocol MapRowPeopleSource: Sendable {
    /// The page after `cursor` (nil: the first), at most `limit` people.
    /// Nil when it could not be read: a failure is not "no one" (#1767).
    func page(after cursor: String?, limit: Int) async -> MapRowPeoplePage?
    /// These people, whoever they are to the viewer: a favourite's face, or
    /// someone just followed. Unresolvable ids are dropped.
    func people(_ ids: [ProfileID]) async -> [MapRowPerson]
    /// The whole follow graph as ids, or nil when it could not be read: whom
    /// the map's marks name (#2925, `MapKnownPeople`).
    func followGraph() async -> MapFollowGraph?
}

public extension MapRowPeopleSource {
    /// A source with no graph to give: nobody is known.
    func followGraph() async -> MapFollowGraph? { nil }
}
