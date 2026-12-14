import CoreModels
import Foundation

/// Everything the map's row knows about its people, and the row it makes of
/// them (#2712). A value, so the order, the paging and the follows heard
/// in between are pinned without a screen (`MapRowRosterTests`).
///
/// **Three sources, one row:**
/// - the **stream**: the source's pages (`MapRowPeopleSource`), concatenated
///   in the order they came, nobody twice — groups 1, 3 and 4 of the row's
///   order (`MapRowOrder`);
/// - the **favourites**: the device's list (`MapFavoritesStore`), people and
///   places, which the client seats as group 2;
/// - the **follows heard** since the row was made (`FollowGraphEvents`): a
///   follow made anywhere in the app leads the row at once, an unfollow takes
///   the person out unless they are a favourite — no reload (the owner
///   2026-12-04: "lorsque je suis une nouvelle personne, elle n'apparait pas
///   dans la liste des avatar").
///
/// ⚠️ NO JUMP UNDER THE FINGER. A later page only ever adds people after the
/// ones on show: the source sends group 1 first, so the favourites wait
/// until the stream has passed it (`hasPassedRecentFollows`) — seated
/// earlier, a second page of new follows would land in front of them.
struct MapRowRoster: Equatable {
    /// The source's pages, in order, unique.
    private(set) var stream: [MapRowPerson] = []
    /// Each streamed person's seat in `stream`.
    private var streamIndex: [ProfileID: Int] = [:]
    /// The next page's cursor; nil once the stream ended (or before it began).
    private(set) var next: String?
    /// Whether a first page arrived.
    private(set) var hasFirstPage = false
    /// The first page could not be read: the favourites are seated anyway.
    var firstPageFailed = false
    /// The device's favourites, in the viewer's order.
    var favorites: [MapFavoriteItem] = []
    /// People known outside the stream: favourites' faces, people just
    /// followed — by id.
    private(set) var known: [ProfileID: MapRowPerson] = [:]
    /// Follows heard this session, and when.
    private(set) var heardFollows: [ProfileID: Date] = [:]
    /// Unfollows heard this session.
    private(set) var heardUnfollows: Set<ProfileID> = []

    /// Whether more pages remain.
    var hasMore: Bool { !hasFirstPage || next != nil }

    // MARK: - Pages

    /// The first page: the stream starts again from it. The follows heard
    /// stay — the session's facts, which a page read before them may not
    /// carry yet.
    mutating func replaceStream(with page: MapRowPeoplePage) {
        stream = []
        streamIndex = [:]
        hasFirstPage = true
        firstPageFailed = false
        next = page.next
        appendUnique(page.people)
    }

    /// A later page, asked with `cursor`: added after the people on show,
    /// nobody twice. A page whose cursor is no longer the next (a reload
    /// came in between) is dropped. Returns whether it was taken.
    @discardableResult
    mutating func append(_ page: MapRowPeoplePage, after cursor: String) -> Bool {
        guard hasFirstPage, next == cursor else { return false }
        next = page.next
        appendUnique(page.people)
        return true
    }

    private mutating func appendUnique(_ people: [MapRowPerson]) {
        for person in people where streamIndex[person.id] == nil {
            streamIndex[person.id] = stream.count
            stream.append(person)
        }
    }

    // MARK: - People outside the stream

    /// Faces the row may need: favourites, people just followed.
    mutating func learn(_ people: [MapRowPerson]) {
        for person in people { known[person.id] = person }
    }

    /// The favourite people whose face the row does not have yet.
    var unknownFavorites: [ProfileID] {
        favorites.compactMap(\.profileID).filter { base($0) == nil }
    }

    /// Whether the row can draw `id`.
    func knows(_ id: ProfileID) -> Bool { base(id) != nil }

    // MARK: - Follows heard

    /// A follow or an unfollow the graph accepted, heard at `date`.
    mutating func heard(_ change: FollowChange, at date: Date) {
        if change.isFollowing {
            heardFollows[change.profileID] = date
            heardUnfollows.remove(change.profileID)
        } else {
            heardUnfollows.insert(change.profileID)
            heardFollows[change.profileID] = nil
        }
    }

    // MARK: - People

    private func base(_ id: ProfileID) -> MapRowPerson? {
        streamIndex[id].map { stream[$0] } ?? known[id]
    }

    /// `id` as the row sees them now: the source's answer, amended by the
    /// follows heard since.
    func person(_ id: ProfileID) -> MapRowPerson? {
        guard var person = base(id) else { return nil }
        if heardUnfollows.contains(id) {
            person.isFollowing = false
            // A friend is a mutual follow: unfollowed, no longer one.
            person.isFriend = false
            person.followedAt = nil
        } else if let date = heardFollows[id] {
            person.isFollowing = true
            person.followedAt = max(person.followedAt ?? date, date)
        }
        return person
    }

    // MARK: - The row

    /// The source has sent everyone of group 1 it will send: a person of
    /// another group arrived, or the stream ended (or could not be read).
    func hasPassedRecentFollows(now: Date) -> Bool {
        guard hasFirstPage else { return firstPageFailed }
        if next == nil { return true }
        return stream.contains { person in
            MapRowOrder.group(of: self.person(person.id) ?? person, isFavorite: false, now: now) != .recent
        }
    }

    /// The row at `now`, in the owner's order (`MapRowOrder`). `unseen`
    /// says who has a map post the viewer hasn't seen (#2813); nil: no one.
    /// `newFirst` (the MVP, #2934): within each group, those first.
    func content(now: Date, unseen: ((MapRowPerson) -> Bool)? = nil, newFirst: Bool = false) -> MapRowContent {
        let isNew = newFirst ? unseen : nil
        let favoriteIDs = MapFavoriteItem.unique(favorites).compactMap(\.profileID)
        let favoriteSet = Set(favoriteIDs)
        // Everyone the row may show, the stream's order first: the order a
        // tie keeps.
        var ids = stream.map(\.id)
        var listed = Set(ids)
        for (id, _) in heardFollows.sorted(by: { $0.value > $1.value }) where listed.insert(id).inserted {
            ids.append(id)
        }
        for id in known.keys.sorted(by: { $0.rawValue < $1.rawValue }) where listed.insert(id).inserted {
            ids.append(id)
        }
        let people = ids.compactMap { person($0) }

        let recent = MapRowOrder.sorted(people.filter {
            MapRowOrder.group(of: $0, isFavorite: favoriteSet.contains($0.id), now: now) == .recent
        }, now: now, isNew: isNew)
        let recentIDs = Set(recent.map(\.id))

        var entries = recent.map {
            MapRowContent.Entry.person(row($0, isFavorite: favoriteSet.contains($0.id), unseen: unseen))
        }
        if hasPassedRecentFollows(now: now) {
            // The favourites: people most recently active first (a tie keeps
            // the viewer's order), then the places, in the viewer's order.
            let favoritePeople = favoriteIDs.filter { !recentIDs.contains($0) }.compactMap { person($0) }
            entries += MapRowOrder.sorted(favoritePeople, favorites: favoriteSet, now: now, isNew: isNew)
                .map { .person(row($0, isFavorite: true, unseen: unseen)) }
            entries += favorites.compactMap(\.place).map { .place($0) }
        }
        let others = people.filter { !recentIDs.contains($0.id) && !favoriteSet.contains($0.id) }
        entries += MapRowOrder.sorted(others, now: now, isNew: isNew).map {
            .person(row($0, isFavorite: false, unseen: unseen))
        }
        return MapRowContent(entries: entries)
    }

    private func row(
        _ person: MapRowPerson, isFavorite: Bool, unseen: ((MapRowPerson) -> Bool)?
    ) -> MapRowContent.Person {
        MapRowContent.Person(
            favorite: person.person, isFriend: person.isFriend, isFavorite: isFavorite,
            hasUnseen: unseen?(person) ?? false
        )
    }
}
