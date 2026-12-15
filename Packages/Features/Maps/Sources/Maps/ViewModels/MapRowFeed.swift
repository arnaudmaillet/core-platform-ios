import CoreModels
import Foundation

/// Keeps the map's row filled and in step (#2712): the first page, the next
/// as the scroll nears the end, the favourites' faces, and every follow,
/// unfollow and favourite change made anywhere in the app — folded into the
/// row on show, never a reload of the screen (the owner 2026-12-04:
/// "lorsque je suis une nouvelle personne, elle n'apparait pas dans la liste
/// des avatar").
///
/// The rules are the roster's (`MapRowRoster`, `MapRowOrder`); this reads,
/// hears and publishes. Out of the map's controller so paging and the follows
/// heard are pinned with a fake source (`MapRowFeedTests`).
@MainActor
final class MapRowFeed {
    /// People per page: about a screen and a half of the row's bubbles
    /// (52 pt apart on a 402 pt screen), so the next page is asked before the
    /// last one is reached.
    static let pageSize = 10
    /// How long the row waits before asking for its first page again after a
    /// failed read, and how many times (#1767).
    static let retryDelay: TimeInterval = 5
    static let retryLimit = 3

    /// The row to show, published on every change that changes it.
    var onChange: ((MapRowContent) -> Void)?

    private(set) var roster = MapRowRoster()
    private(set) var content = MapRowContent.empty

    private let source: any MapRowPeopleSource
    private let favorites: () -> [MapFavoriteItem]
    private let cache: MapPeopleLocalCache?
    private let isMember: @MainActor () -> Bool
    private let now: () -> Date
    private var subscription: FollowGraphSubscription?
    private var firstPage: Task<Void, Never>?
    private var nextPage: Task<Void, Never>?
    private var retries = 0

    init(
        source: any MapRowPeopleSource,
        favorites: @escaping () -> [MapFavoriteItem],
        followEvents: FollowGraphEvents?,
        cache: MapPeopleLocalCache?,
        isMember: @escaping @MainActor () -> Bool,
        now: @escaping () -> Date = Date.init
    ) {
        self.source = source
        self.favorites = favorites
        self.cache = cache
        self.isMember = isMember
        self.now = now
        // Heard on the main actor, in publication order: a follow made on a
        // profile, a feed's author, a list's row (`FollowGraphEvents`).
        subscription = followEvents?.subscribeOnMain { [weak self] change in
            _ = self?.heard(change)
        }
    }

    // MARK: - Reading

    /// The row's last people on the first frame (#1776): no network. The
    /// read that follows (`reload`) revalidates them in place.
    func restore() {
        guard isMember(), let cache else { return }
        let stream = cache.people(.following) ?? []
        let faces = cache.people(.favorites) ?? []
        guard !(stream.isEmpty && faces.isEmpty && favorites().isEmpty) else { return }
        roster.favorites = favorites()
        roster.learn(faces)
        roster.replaceStream(with: MapRowPeoplePage(people: stream, next: nil))
        publish()
    }

    /// Reads the first page and the favourites' faces again. A guest has no
    /// people and no favourites. ⚠️ A FAILURE IS NOT "NO ONE" (#1767): the
    /// row on show stays, and asks again a little later, a few times.
    @discardableResult
    func reload() -> Task<Void, Never>? {
        firstPage?.cancel()
        nextPage?.cancel()
        nextPage = nil
        guard isMember() else {
            roster = MapRowRoster()
            publish()
            return nil
        }
        roster.favorites = favorites()
        let source = source
        let writer = cache?.viewer
        let favoriteIDs = roster.favorites.compactMap(\.profileID)
        let task = Task { [weak self] in
            async let page = source.page(after: nil, limit: Self.pageSize)
            async let faces = source.people(favoriteIDs)
            let (first, favoriteFaces) = await (page, faces)
            guard let self, !Task.isCancelled else { return }
            roster.learn(favoriteFaces)
            guard let first else {
                roster.firstPageFailed = true
                publish()
                retryLater()
                return
            }
            retries = 0
            roster.replaceStream(with: first)
            publish()
            cache?.store(first.people, in: .following, as: writer)
            cache?.store(favoriteFaces, in: .favorites, as: writer)
        }
        firstPage = task
        return task
    }

    private func retryLater() {
        guard retries < Self.retryLimit else { return }
        retries += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.retryDelay) { [weak self] in
            self?.reload()
        }
    }

    /// The next page, when the scroll nears the end. One at a time; a page
    /// that arrives after a reload is dropped (`MapRowRoster.append`).
    @discardableResult
    func loadMore() -> Task<Void, Never>? {
        guard nextPage == nil, let cursor = roster.next else { return nil }
        let source = source
        let task = Task { [weak self] in
            let page = await source.page(after: cursor, limit: Self.pageSize)
            guard let self, !Task.isCancelled else { return }
            nextPage = nil
            // A failed page is asked again at the next nudge of the scroll.
            guard let page, roster.append(page, after: cursor) else { return }
            publish()
        }
        nextPage = task
        return task
    }

    // MARK: - In step

    /// A follow or an unfollow the graph accepted: a new follow leads the row
    /// at once (its face read first when the row has none), an unfollow
    /// takes the person out unless they are a favourite.
    @discardableResult
    func heard(_ change: FollowChange) -> Task<Void, Never>? {
        guard isMember() else { return nil }
        roster.heard(change, at: now())
        guard change.isFollowing, !roster.knows(change.profileID) else {
            publish()
            return nil
        }
        let source = source
        return Task { [weak self] in
            let faces = await source.people([change.profileID])
            guard let self else { return }
            roster.learn(faces)
            publish()
        }
    }

    /// The favourites changed, on any screen (the row's long press, a
    /// profile's menu, a place page): the item moves, a new favourite's face
    /// is read when the row has none.
    @discardableResult
    func favoritesChanged() -> Task<Void, Never>? {
        guard isMember() else { return nil }
        roster.favorites = favorites()
        publish()
        let missing = roster.unknownFavorites
        guard !missing.isEmpty else { return nil }
        let source = source
        return Task { [weak self] in
            let faces = await source.people(missing)
            guard let self else { return }
            roster.learn(faces)
            publish()
        }
    }

    /// The row again at the clock's time: a follow older than 24 h drops to
    /// its group. Called as the map comes back on screen.
    func refreshClock() {
        publish()
    }

    /// Signed in or out, or another profile: the row was someone else's.
    func viewerChanged() {
        roster = MapRowRoster()
        publish()
        reload()
    }

    /// When the viewer last saw each person's map posts (#2813), or nil:
    /// no rings. A person whose latest map post is newer wears the ring
    /// (`MapRowUnseen`).
    var seenAt: ((ProfileID) -> Date?)? {
        didSet { publish() }
    }

    /// When the viewer's last visit to the map started (#2922, the MVP's
    /// `-map-mvp`): a ring then means a post new since, not yet seen
    /// (`MapRowUnseen.hasNew`). Nil: #2813's rule.
    var lastVisit: Date? {
        didSet { publish() }
    }

    /// How much of each person's ring is left (#2934, `-map-mvp`): nil, the
    /// closed ring; 0, none — they have nothing new left to watch.
    var ringLeft: ((ProfileID) -> Double?)? {
        didSet { publish() }
    }

    /// Someone was seen (#2813): their ring goes, in place; or a post of
    /// theirs was watched (#2934): it shortens.
    func seenChanged() {
        publish()
    }

    private func publish() {
        let lastVisit = lastVisit
        let unseen: ((MapRowPerson) -> Bool)? = seenAt.map { seenAt in
            { person in
                guard let lastVisit else {
                    return MapRowUnseen.hasUnseen(lastActive: person.lastActive, seenAt: seenAt(person.id))
                }
                return MapRowUnseen.hasNew(
                    lastActive: person.lastActive, seenAt: seenAt(person.id), lastVisit: lastVisit
                )
            }
        }
        // The MVP (#2934): new first within each group, the rings as much
        // as is left of them.
        var next = roster.content(now: now(), unseen: unseen, newFirst: lastVisit != nil)
        if let ringLeft { next = Self.withRings(next, left: ringLeft) }
        guard next != content else { return }
        content = next
        onChange?(next)
    }

    /// `content` with each ring as much as is left of it: a ring with
    /// nothing left goes.
    static func withRings(_ content: MapRowContent, left: (ProfileID) -> Double?) -> MapRowContent {
        var content = content
        content.entries = content.entries.map { entry in
            guard case .person(var person) = entry, person.hasUnseen, let share = left(person.id) else { return entry }
            person.ringLeft = min(1, max(0, share))
            person.hasUnseen = share > 0
            return .person(person)
        }
        return content
    }
}
