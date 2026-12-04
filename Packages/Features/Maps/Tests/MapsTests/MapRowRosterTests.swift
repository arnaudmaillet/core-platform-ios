import CoreModels
import Foundation
import Testing
@testable import Maps

/// The row's order and its paging (#2712, the owner 2026-12-04): recent
/// follows (24 h) → favourites → friends → following, the most active on the
/// map first within each; pages added after the people on show, nobody
/// twice; follows and favourites heard in between, in place.
struct MapRowRosterTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let hour: TimeInterval = 3_600
    static let paris = MapFavoritePlace(url: "https://example.test/place/city:paris", name: "Paris")

    static func person(
        _ id: String, friend: Bool = false, following: Bool = true, followed: TimeInterval? = nil,
        active: TimeInterval? = nil
    ) -> MapRowPerson {
        MapRowPerson(
            person: MapFavorite(profileID: ProfileID(id), title: id.capitalized, handle: id),
            isFriend: friend, isFollowing: following,
            followedAt: followed.map { now.addingTimeInterval(-$0) },
            lastActive: active.map { now.addingTimeInterval(-$0) }
        )
    }

    private func ids(_ content: MapRowContent) -> [String] {
        content.items.map {
            switch $0 {
            case .person(let id): id.rawValue
            case .place(let url): url == Self.paris.url ? "paris" : url
            }
        }
    }

    // MARK: - The order

    /// THE ORDER, with a clock: a follow of the last 24 h first (newest
    /// first), then the favourites (people, then places), then friends, then
    /// everyone else followed — each group most active on the map first, the
    /// unknown after.
    @Test func recentFollowsThenFavouritesThenFriendsThenFollowing() {
        var roster = MapRowRoster()
        roster.favorites = [.place(Self.paris), .person(ProfileID("fav")), .person(ProfileID("old"))]
        roster.learn([Self.person("fav", following: false, active: 5 * Self.hour)])
        roster.replaceStream(with: MapRowPeoplePage(people: [
            Self.person("new2", followed: 2 * Self.hour),
            Self.person("new1", followed: 1 * Self.hour),
            Self.person("old", friend: true, active: 1 * Self.hour),
            Self.person("quiet", friend: true),
            Self.person("busy", friend: true, active: 2 * Self.hour),
            Self.person("fan", active: 3 * Self.hour),
            Self.person("idle")
        ], next: nil))
        #expect(ids(roster.content(now: Self.now)) == [
            "new1", "new2", "old", "fav", "paris", "busy", "quiet", "fan", "idle"
        ])
    }

    /// A follow older than 24 h drops to its group: the same roster an hour
    /// past the window.
    @Test func aFollowOlderThan24HoursDropsToItsGroup() {
        var roster = MapRowRoster()
        roster.replaceStream(with: MapRowPeoplePage(people: [
            Self.person("new", followed: 23 * Self.hour),
            Self.person("pal", friend: true, active: 1 * Self.hour),
            Self.person("fan", active: 9 * Self.hour)
        ], next: nil))
        #expect(ids(roster.content(now: Self.now)) == ["new", "pal", "fan"])
        let later = Self.now.addingTimeInterval(2 * Self.hour)
        #expect(ids(roster.content(now: later)) == ["pal", "fan", "new"], "25 h: a plain follow, never active")
        #expect(MapRowOrder.isRecent(Self.now.addingTimeInterval(-MapRowOrder.recentWindow + 1), now: Self.now))
        #expect(!MapRowOrder.isRecent(Self.now.addingTimeInterval(-MapRowOrder.recentWindow), now: Self.now))
    }

    /// A recent follow who is also a favourite leads: the 24 h win, and the
    /// favourites do not show them twice.
    @Test func aRecentFollowLeadsEvenAsAFavourite() {
        var roster = MapRowRoster()
        roster.favorites = [.person(ProfileID("new"))]
        roster.replaceStream(with: MapRowPeoplePage(people: [Self.person("new", followed: Self.hour)], next: nil))
        let content = roster.content(now: Self.now)
        #expect(ids(content) == ["new"])
        #expect(content.person(ProfileID("new"))?.isFavorite == true)
    }

    // MARK: - Paging

    /// A later page is added after the people on show — the row's prefix
    /// never moves, so its offset cannot jump — and nobody comes twice.
    @Test func aPageAddsAfterTheRowWithNoDuplicates() {
        var roster = MapRowRoster()
        roster.replaceStream(with: MapRowPeoplePage(people: [
            Self.person("a", friend: true, active: 1 * Self.hour),
            Self.person("b", friend: true, active: 2 * Self.hour)
        ], next: "c1"))
        let before = ids(roster.content(now: Self.now))
        let taken = roster.append(MapRowPeoplePage(people: [
            Self.person("b", friend: true, active: 2 * Self.hour),
            Self.person("c", active: 1 * Self.hour)
        ], next: nil), after: "c1")
        #expect(taken)
        let after = ids(roster.content(now: Self.now))
        #expect(after == ["a", "b", "c"])
        #expect(Array(after.prefix(before.count)) == before, "the people on show kept their seats")
        #expect(!roster.hasMore)
    }

    /// A page asked before a reload is dropped: its cursor is no longer the
    /// next.
    @Test func aStalePageIsDropped() {
        var roster = MapRowRoster()
        roster.replaceStream(with: MapRowPeoplePage(people: [Self.person("a")], next: "g1:1"))
        roster.replaceStream(with: MapRowPeoplePage(people: [Self.person("a")], next: "g2:1"))
        let taken = roster.append(MapRowPeoplePage(people: [Self.person("z")], next: nil), after: "g1:1")
        #expect(!taken)
        #expect(ids(roster.content(now: Self.now)) == ["a"])
    }

    /// NO JUMP FROM THE FAVOURITES: while every person streamed so far is a
    /// recent follow, a next page could bring more of them; the favourites
    /// wait behind, seated once the stream has passed the recent follows.
    @Test func theFavouritesWaitForTheRecentFollowsToEnd() {
        var roster = MapRowRoster()
        roster.favorites = [.place(Self.paris)]
        roster.replaceStream(with: MapRowPeoplePage(people: [Self.person("new1", followed: Self.hour)], next: "c1"))
        #expect(ids(roster.content(now: Self.now)) == ["new1"])
        roster.append(MapRowPeoplePage(people: [
            Self.person("new2", followed: 2 * Self.hour), Self.person("pal", friend: true)
        ], next: "c2"), after: "c1")
        #expect(ids(roster.content(now: Self.now)) == ["new1", "new2", "paris", "pal"])
    }

    // MARK: - In step

    /// A follow heard elsewhere leads at once; an unfollow takes the person
    /// out, unless they are a favourite — then they keep a favourite's seat,
    /// no longer a friend.
    @Test func followsHeardAreFoldedIn() {
        var roster = MapRowRoster()
        roster.favorites = [.person(ProfileID("pal"))]
        roster.replaceStream(with: MapRowPeoplePage(people: [
            Self.person("pal", friend: true, active: Self.hour),
            Self.person("fan", active: Self.hour),
            Self.person("idle")
        ], next: nil))
        roster.learn([Self.person("zoe", following: false)])
        roster.heard(FollowChange(profileID: ProfileID("zoe"), isFollowing: true), at: Self.now)
        #expect(ids(roster.content(now: Self.now)) == ["zoe", "pal", "fan", "idle"], "the new follow first")

        roster.heard(FollowChange(profileID: ProfileID("fan"), isFollowing: false), at: Self.now)
        roster.heard(FollowChange(profileID: ProfileID("pal"), isFollowing: false), at: Self.now)
        let content = roster.content(now: Self.now)
        #expect(ids(content) == ["zoe", "pal", "idle"], "an unfollow leaves, a favourite stays")
        #expect(content.person(ProfileID("pal"))?.isFriend == false)

        // A page read before the unfollow cannot bring them back.
        roster.replaceStream(with: MapRowPeoplePage(people: [Self.person("fan", active: Self.hour)], next: nil))
        #expect(!ids(roster.content(now: Self.now)).contains("fan"))
    }

    /// A favourite added moves the item to the favourites; removed, it goes
    /// back to its group — or out, when the viewer does not follow them.
    @Test func aFavouriteChangeMovesTheItem() {
        var roster = MapRowRoster()
        roster.replaceStream(with: MapRowPeoplePage(people: [
            Self.person("pal", friend: true, active: Self.hour),
            Self.person("fan", active: 2 * Self.hour)
        ], next: nil))
        roster.learn([Self.person("star", following: false)])
        roster.favorites = [.person(ProfileID("fan")), .person(ProfileID("star"))]
        #expect(ids(roster.content(now: Self.now)) == ["fan", "star", "pal"])
        roster.favorites = []
        #expect(ids(roster.content(now: Self.now)) == ["pal", "fan"], "back to the follows; star leaves")
        #expect(roster.unknownFavorites.isEmpty)
        roster.favorites = [.person(ProfileID("ghost"))]
        #expect(roster.unknownFavorites == [ProfileID("ghost")], "a face to read")
    }
}
