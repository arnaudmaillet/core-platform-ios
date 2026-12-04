import CoreModels
import Foundation
import TestSupport
import Testing
@testable import Maps

/// The row kept filled and in step (#2712): a first page, the next as the
/// scroll nears the end, and every follow, unfollow and favourite change made
/// elsewhere folded in — no reload of the screen (the owner 2026-12-04:
/// "lorsque je suis une nouvelle personne, elle n'apparait pas dans la liste
/// des avatar").
@MainActor
struct MapRowFeedTests {
    /// A source over a fixed list, cut into pages by offset; it counts what
    /// it is asked.
    final class Source: MapRowPeopleSource, @unchecked Sendable {
        private let lock = NSLock()
        private var everyone: [MapRowPerson]
        private var others: [ProfileID: MapRowPerson]
        private var asked: [String?] = []

        init(_ everyone: [MapRowPerson], others: [MapRowPerson] = []) {
            self.everyone = everyone
            self.others = Dictionary(uniqueKeysWithValues: others.map { ($0.id, $0) })
        }

        var pagesAsked: [String?] { lock.withLock { asked } }

        func page(after cursor: String?, limit: Int) async -> MapRowPeoplePage? {
            lock.withLock {
                asked.append(cursor)
                let start = cursor.flatMap(Int.init) ?? 0
                let end = min(start + limit, everyone.count)
                return MapRowPeoplePage(
                    people: Array(everyone[start..<end]), next: end < everyone.count ? String(end) : nil
                )
            }
        }

        func people(_ ids: [ProfileID]) async -> [MapRowPerson] {
            lock.withLock {
                ids.compactMap { id in others[id] ?? everyone.first { $0.id == id } }
            }
        }
    }

    final class Favorites {
        var items: [MapFavoriteItem] = []
    }

    private static func person(_ id: String, friend: Bool = false, following: Bool = true) -> MapRowPerson {
        MapRowRosterTests.person(id, friend: friend, following: following)
    }

    private static let people = (0..<25).map { person("p\($0)") }

    private func makeFeed(
        _ source: Source, favorites: Favorites = Favorites(), events: FollowGraphEvents? = nil
    ) -> MapRowFeed {
        MapRowFeed(
            source: source, favorites: { favorites.items }, followEvents: events, cache: nil,
            isMember: { true }, now: { MapRowRosterTests.now }
        )
    }

    private func ids(_ feed: MapRowFeed) -> [String] {
        feed.content.items.compactMap {
            if case .person(let id) = $0 { return id.rawValue }
            return nil
        }
    }

    // MARK: - Paging

    /// A first page of `pageSize`, then each next one on asking, until the
    /// end: everyone once, in order, and nothing more asked after the last.
    @Test func pagesComeOneAtATimeWithNoDuplicates() async {
        let source = Source(Self.people)
        let feed = makeFeed(source)
        var published: [[String]] = []
        feed.onChange = { content in
            published.append(content.items.compactMap { if case .person(let id) = $0 { id.rawValue } else { nil } })
        }
        await feed.reload()?.value
        #expect(ids(feed).count == MapRowFeed.pageSize)
        await feed.loadMore()?.value
        await feed.loadMore()?.value
        #expect(ids(feed) == Self.people.map(\.id.rawValue))
        #expect(feed.loadMore() == nil, "the end: nothing more to ask")
        #expect(source.pagesAsked == [nil, "10", "20"])
        // Every publication extends the one before it: no item moved.
        for (earlier, later) in zip(published, published.dropFirst()) {
            #expect(Array(later.prefix(earlier.count)) == earlier)
        }
    }

    /// One page at a time: a second nudge while a page is on its way asks
    /// nothing.
    @Test func oneNextPageAtATime() async {
        let source = Source(Self.people)
        let feed = makeFeed(source)
        await feed.reload()?.value
        let first = feed.loadMore()
        #expect(feed.loadMore() == nil)
        await first?.value
        #expect(source.pagesAsked == [nil, "10"])
    }

    // MARK: - In step

    /// THE OWNER'S BUG: someone followed on another screen shows at once,
    /// first — heard on the app's follow channel, their face read once.
    @Test func aFollowMadeElsewhereLeadsTheRow() async {
        let zoe = Self.person("zoe", following: false)
        let source = Source(Array(Self.people.prefix(3)), others: [zoe])
        let events = FollowGraphEvents()
        let feed = makeFeed(source, events: events)
        await feed.reload()?.value
        events.publish(FollowChange(profileID: zoe.id, isFollowing: true))
        #expect(await settle { self.ids(feed).first == "zoe" })
        #expect(ids(feed) == ["zoe", "p0", "p1", "p2"])
    }

    /// An unfollow takes the person out; a favourite stays.
    @Test func anUnfollowRemovesUnlessFavourite() async {
        let favorites = Favorites()
        favorites.items = [.person(ProfileID("p1"))]
        let feed = makeFeed(Source(Array(Self.people.prefix(3))), favorites: favorites)
        await feed.reload()?.value
        #expect(ids(feed) == ["p1", "p0", "p2"])
        feed.heard(FollowChange(profileID: ProfileID("p0"), isFollowing: false))
        feed.heard(FollowChange(profileID: ProfileID("p1"), isFollowing: false))
        #expect(ids(feed) == ["p1", "p2"])
    }

    /// A favourite added on another screen moves the item, no reload; a
    /// favourite the row has no face for is read.
    @Test func aFavouriteChangeMovesTheItemInPlace() async {
        let star = Self.person("star", following: false)
        let source = Source(Array(Self.people.prefix(3)), others: [star])
        let favorites = Favorites()
        let feed = makeFeed(source, favorites: favorites)
        await feed.reload()?.value
        favorites.items = [.person(ProfileID("p2"))]
        #expect(feed.favoritesChanged() == nil, "a face the row has: nothing to read")
        #expect(ids(feed) == ["p2", "p0", "p1"])
        favorites.items = [.person(ProfileID("p2")), .person(ProfileID("star"))]
        await feed.favoritesChanged()?.value
        #expect(ids(feed) == ["p2", "star", "p0", "p1"])
        #expect(source.pagesAsked == [nil], "no page read again")
    }

    /// A guest has no row.
    @Test func aGuestHasNoRow() async {
        let feed = MapRowFeed(
            source: Source(Self.people), favorites: { [] }, followEvents: nil, cache: nil, isMember: { false }
        )
        #expect(feed.reload() == nil)
        #expect(feed.content == .empty)
    }
}
