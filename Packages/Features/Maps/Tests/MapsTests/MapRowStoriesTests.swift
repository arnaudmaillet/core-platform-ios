import CoreModels
import Foundation
import Testing
import UIKit
@testable import Maps

/// The row plays like Stories (#2934): what a tap plays, the
/// queue across the row's people and its "→ Tom" seams, the ring that
/// empties as the viewer watches, the row's order (new first within each
/// group, the groups kept), the names under the faces, and the tap that
/// plays only from a ring — any other tap selects (the owner 2026-12-14).
@MainActor
struct MapRowStoriesTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let hour: TimeInterval = 3_600
    /// "New" starts here: the last visit.
    static let since = now.addingTimeInterval(-10 * hour)

    static func post(_ id: String, hoursAgo: Double, text: Bool = false) -> MapAuthorPost {
        MapAuthorPost(
            latitude: 48.85, longitude: 2.35, publishedAt: now.addingTimeInterval(-hoursAgo * hour),
            postID: PostID(id), isText: text
        )
    }

    private func ids(_ posts: [MapAuthorPost]) -> [String] { posts.compactMap(\.postID?.rawValue) }
    private func ids(_ posts: [PostID]) -> [String] { posts.map(\.rawValue) }

    // MARK: - What a tap plays

    /// New posts not watched yet, newest first; the old and the watched
    /// stay out, and a post with no id cannot play.
    @Test func aTapPlaysTheNewPostsNotWatchedNewestFirst() {
        let posts = [
            Self.post("old", hoursAgo: 20), Self.post("b", hoursAgo: 3), Self.post("a", hoursAgo: 1),
            Self.post("seen", hoursAgo: 2),
            MapAuthorPost(latitude: 0, longitude: 0, publishedAt: Self.now)
        ]
        let played = MapRowStories.playable(posts, since: Self.since) { $0 == PostID("seen") }
        #expect(ids(played) == ["a", "b"])
    }

    /// Nothing new: nothing plays — the tap selects instead (the owner
    /// 2026-12-14, no replay of old posts).
    @Test func withNothingNewNothingPlays() {
        let posts = (1...7).map { Self.post("p\($0)", hoursAgo: 10 + Double($0)) }
        #expect(MapRowStories.playable(posts, since: Self.since) { _ in false }.isEmpty)
    }

    // MARK: - The ring

    /// A closed ring for all new, shortening post by post, gone once all is
    /// watched; nothing new: the row's own rule.
    @Test func theRingShortensPostByPost() {
        let posts = (1...4).map { Self.post("n\($0)", hoursAgo: Double($0)) } + [Self.post("old", hoursAgo: 30)]
        var watched: Set<String> = []
        #expect(MapRowStories.ringLeft(posts, since: Self.since) { watched.contains($0.rawValue) } == 1)
        watched.insert("n1")
        #expect(MapRowStories.ringLeft(posts, since: Self.since) { watched.contains($0.rawValue) } == 0.75)
        watched.formUnion(["n2", "n3", "n4"])
        #expect(MapRowStories.ringLeft(posts, since: Self.since) { watched.contains($0.rawValue) } == 0)
        #expect(MapRowStories.ringLeft([Self.post("old", hoursAgo: 30)], since: Self.since) { _ in false } == nil)
    }

    /// The row's content wears what is left: a share, or no ring at all.
    @Test func theRowWearsWhatIsLeftOfEachRing() {
        let lea = MapRowContent.Person(
            favorite: MapFavorite(profileID: ProfileID("lea"), title: "Léa", handle: "lea"), isFriend: false,
            isFavorite: false, hasUnseen: true
        )
        let tom = MapRowContent.Person(
            favorite: MapFavorite(profileID: ProfileID("tom"), title: "Tom", handle: "tom"), isFriend: false,
            isFavorite: false, hasUnseen: true
        )
        let content = MapRowContent(entries: [.person(lea), .person(tom)])
        let shares: [String: Double] = ["lea": 0.5, "tom": 0]
        let worn = MapRowFeed.withRings(content) { shares[$0.rawValue] }
        #expect(worn.person(ProfileID("lea"))?.ringLeft == 0.5)
        #expect(worn.person(ProfileID("lea"))?.hasUnseen == true)
        #expect(worn.person(ProfileID("tom"))?.hasUnseen == false, "all watched: no ring")
        #expect(MapRowFeed.withRings(content) { _ in nil } == content, "unknown: the closed ring")
    }

    /// The cell draws it: the arc starts where the watched part ends.
    @Test func theCellsRingStartsWhereTheWatchedPartEnds() {
        let cell = MapRowCell(frame: CGRect(x: 0, y: 0, width: MapRowCell.side, height: MapRowCell.side))
        let lea = MapFavorite(profileID: ProfileID("lea"), title: "Léa", handle: "lea")
        cell.configure(.person(lea, isFriend: false), selected: false, unseen: true, ringLeft: 0.25, pipeline: nil)
        #expect(cell.showsUnseenRing)
        #expect(abs(cell.debugRingStart - 0.75) < 0.001)
        cell.configure(.person(lea, isFriend: false), selected: false, unseen: true, pipeline: nil)
        #expect(cell.debugRingStart == 0, "all new: the closed ring")
    }

    // MARK: - The queue across people

    private static let row = ["lea", "max", "tom", "zoe"].map {
        MapRowStoryQueue.Person(id: ProfileID($0), firstName: $0.capitalized)
    }

    /// Léa's posts, then the next person with something new (Max has none,
    /// Zoé only words): Tom, "→ Tom" on his first post; then the end. Nobody
    /// before Léa follows.
    @Test func thePostsGoOnAcrossPeopleWithANameAtEachSeam() {
        let playable: [String: [MapAuthorPost]] = [
            "max": [], "tom": [Self.post("t1", hoursAgo: 1), Self.post("t2", hoursAgo: 2)],
            "zoe": [Self.post("z1", hoursAgo: 1, text: true)]
        ]
        var queue = MapRowStoryQueue(
            tapped: Self.row[0], posts: [Self.post("l1", hoursAgo: 1), Self.post("l2", hoursAgo: 4)], row: Self.row
        )
        #expect(queue != nil)
        #expect(ids(queue?.firstPage ?? []) == ["l1", "l2"])
        let next = queue?.next(count: 3) { playable[$0.rawValue] } ?? []
        #expect(ids(next) == ["t1", "t2"])
        #expect(queue?.seams[PostID("t1")] == "→ Tom")
        #expect(queue?.seams[PostID("t2")] == nil)
        #expect(queue?.item(of: PostID("t2"))?.person == ProfileID("tom"))
        #expect(queue?.next(count: 3) { playable[$0.rawValue] }.isEmpty == true, "nobody left: the end")
    }

    /// A person whose posts are not known yet holds the queue there: the
    /// screen asks, then goes on.
    @Test func anUnknownPersonIsWaitedFor() {
        var queue = MapRowStoryQueue(tapped: Self.row[2], posts: [Self.post("t1", hoursAgo: 1)], row: Self.row)
        #expect(queue?.next(count: 3) { _ in nil }.isEmpty == true)
        #expect(queue?.waitingFor == ProfileID("zoe"))
        let next = queue?.next(count: 3) { _ in [Self.post("z1", hoursAgo: 1)] } ?? []
        #expect(ids(next) == ["z1"])
        #expect(queue?.seams[PostID("z1")] == "→ Zoe")
    }

    /// One kind of page per reader (#1421): the first post's.
    @Test func theReaderKeepsToTheFirstPostsKind() {
        let queue = MapRowStoryQueue(
            tapped: Self.row[0], posts: [Self.post("l1", hoursAgo: 1, text: true), Self.post("l2", hoursAgo: 2)],
            row: Self.row
        )
        #expect(queue?.isText == true)
        #expect(ids(queue?.firstPage ?? []) == ["l1"])
        #expect(MapRowStoryQueue(tapped: Self.row[0], posts: [], row: Self.row) == nil, "nothing to play")
    }

    // MARK: - The row's order

    static func person(_ id: String, friend: Bool = false, active: TimeInterval) -> MapRowPerson {
        MapRowPerson(
            person: MapFavorite(profileID: ProfileID(id), title: id.capitalized, handle: id),
            isFriend: friend, isFollowing: true, followedAt: nil, lastActive: now.addingTimeInterval(-active)
        )
    }

    /// Within each group, the people with something new first, then the
    /// most recently active; the groups as #2712 sets them.
    @Test func newFirstWithinEachGroupTheGroupsKept() {
        let people = [
            Self.person("busy", active: 1 * Self.hour), Self.person("fresh", active: 5 * Self.hour),
            Self.person("pal", friend: true, active: 2 * Self.hour),
            Self.person("newpal", friend: true, active: 9 * Self.hour)
        ]
        let new: Set<String> = ["fresh", "newpal"]
        let sorted = MapRowOrder.sorted(people, now: Self.now) { new.contains($0.id.rawValue) }
        #expect(sorted.map(\.id.rawValue) == ["newpal", "pal", "fresh", "busy"])
        // No `isNew` (no visit known): the groups' own order.
        #expect(MapRowOrder.sorted(people, now: Self.now).map(\.id.rawValue) == ["pal", "newpal", "busy", "fresh"])
    }

    /// The roster orders so only when asked (a visit known, #2922).
    @Test func theRosterPutsNewFirstOnlyWhenAsked() {
        var roster = MapRowRoster()
        roster.replaceStream(with: MapRowPeoplePage(people: [
            Self.person("busy", active: 1 * Self.hour), Self.person("fresh", active: 5 * Self.hour)
        ], next: nil))
        let unseen: (MapRowPerson) -> Bool = { $0.id.rawValue == "fresh" }
        let asked = roster.content(now: Self.now, unseen: unseen, newFirst: true).items
        let off = roster.content(now: Self.now, unseen: unseen).items
        #expect(asked == [.person(ProfileID("fresh")), .person(ProfileID("busy"))])
        #expect(off == [.person(ProfileID("busy")), .person(ProfileID("fresh"))])
    }

    // MARK: - Names under the faces

    /// The row grows by the names alone.
    @Test func theRowGrowsByTheNamesOnly() {
        #expect(MapFilterBarView.barHeight
            == MapRowCell.side + MapRowCell.nameBlock + 2 * MapFilterBarView.verticalPadding)
        #expect(MapRowCell.nameFont.pointSize == 11)
        #expect(MapRowCell.nameBlock < 20)
    }

    /// A named cell shows the first name under the bubble, the bubble at
    /// the top; unnamed, the bubble centred as before.
    @Test func aNamedCellShowsTheFirstNameUnderTheBubble() {
        let size = CGSize(width: MapRowCell.side, height: MapFilterBarView.itemHeight)
        let cell = MapRowCell(frame: CGRect(origin: .zero, size: size))
        let lea = MapFavorite(profileID: ProfileID("lea"), title: "Léa Martin", handle: "lea")
        let name = MapPostAuthor.firstName(name: lea.title, handle: lea.handle)
        cell.configure(.person(lea, isFriend: false), selected: false, name: name, pipeline: nil)
        #expect(cell.debugName == "Léa")
        #expect(MapRowCell.bubbleRect(in: size, named: true).minY == 0)
        let plain = CGSize(width: MapRowCell.side, height: MapRowCell.side)
        #expect(MapRowCell.bubbleRect(in: plain, named: false) == CGRect(origin: .zero, size: plain))
        cell.configure(.person(lea, isFriend: false), selected: false, pipeline: nil)
        #expect(cell.debugName == nil)
    }

    /// The first names read over the bottom blur alone (#2947): no halo of
    /// the ground round the letters, which smeared them on the device.
    @Test func theFirstNameCastsNoHalo() {
        let size = CGSize(width: MapRowCell.side, height: MapFilterBarView.itemHeight)
        let cell = MapRowCell(frame: CGRect(origin: .zero, size: size))
        let lea = MapFavorite(profileID: ProfileID("lea"), title: "Léa Martin", handle: "lea")
        cell.configure(.person(lea, isFriend: false), selected: false, name: "Léa", pipeline: nil)
        #expect(cell.debugName == "Léa")
        #expect(!cell.debugNameCastsShadow)
    }

    // MARK: - The tap

    private static func entry(_ id: String, ring: Bool) -> MapRowContent.Entry {
        .person(MapRowContent.Person(
            favorite: MapFavorite(profileID: ProfileID(id), title: id.capitalized, handle: id),
            isFriend: false, isFavorite: false, hasUnseen: ring
        ))
    }

    private func makeBar() -> MapFilterBarView {
        let bar = MapFilterBarView()
        bar.frame = CGRect(x: 0, y: 0, width: 402, height: MapFilterBarView.barHeight)
        bar.setContent(MapRowContent(entries: [Self.entry("ada", ring: true), Self.entry("bea", ring: false)]
            + (1...8).map { Self.entry("p\($0)", ring: false) }))
        bar.layoutIfNeeded()
        return bar
    }

    /// A face wearing the ring plays and selects nothing; a face without it
    /// selects, as the row always did — the map sorts on that person.
    @Test func onlyAFaceWearingTheRingPlays() {
        let bar = makeBar()
        var played: [ProfileID] = []
        var chosen: [MapRowSelection?] = []
        bar.onPlay = { played.append($0) }
        bar.onSelectionChanged = { chosen.append($0) }
        bar.tap(.person(ProfileID("ada")))
        #expect(played == [ProfileID("ada")])
        #expect(chosen.isEmpty && bar.selection == nil)
        bar.tap(.person(ProfileID("bea")))
        #expect(played == [ProfileID("ada")])
        #expect(chosen == [.person(ProfileID("bea"))])
        #expect(bar.selection == .person(ProfileID("bea")))
    }

    /// The close comes home to a face on show: a face scrolled off the row
    /// is brought on show at once; folded, the row stays as it is.
    @Test func theCloseBringsTheFaceOnShow() {
        let bar = makeBar()
        let last = ProfileID("p8")
        #expect(bar.faceFrame(of: last, in: bar) == nil)
        bar.revealFace(of: last)
        bar.layoutIfNeeded()
        #expect(bar.faceFrame(of: last, in: bar) != nil)
        let offset = bar.debugScrollView.contentOffset
        bar.revealFace(of: last)
        #expect(bar.debugScrollView.contentOffset == offset)
        bar.choose(.person(ProfileID("bea")), ticks: false)
        bar.revealFace(of: ProfileID("p1"))
        #expect(bar.debugScrollView.contentOffset == offset)
    }
}
