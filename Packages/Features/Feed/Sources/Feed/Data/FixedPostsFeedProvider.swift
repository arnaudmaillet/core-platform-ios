import CoreModels
import FeedInterface
import Foundation
import PostGrid
import PostSurfaces

/// A `FeedProviding` whose "first page" is a fixed, ordered set of post ids —
/// the backing store for a snap feed opened from a Maps pin or cluster, rather
/// than the following timeline.
///
/// It reuses the real repository's single-post hydration (`loadPost`, which pulls
/// the post + author + like count off post.v1/profile.v1/counter.v1), so the map
/// feed shows genuine image/video media — not the Radar thumbnail — and inherits
/// every feed behaviour unchanged. With no continuation the set is exactly the
/// tapped posts; with one, the feed pages on into the source's next posts as
/// the viewer nears its end (#638).
/// A fixed provider that can be re-aimed at a different window of posts.
///
/// The point is upstream of the data: a screen whose corpus can be replaced
/// does not have to be REBUILT to show a different set, and rebuilding the
/// snap feed is what makes a hero push expensive — a fresh controller means
/// fresh bar chrome, and iOS 26 materialises that chrome's glass inside the
/// push (see `ZoomFlightProfiler`).
protocol RepointableFeedProviding: FeedProviding {
    func repoint(to ids: [PostID]) async
    /// `continuation`: what follows the new window, nil for nothing (#1343).
    func repoint(to ids: [PostID], continuation: SnapFeedContinuation?) async
}

extension RepointableFeedProviding {
    /// A provider that cannot carry a continuation takes the window alone.
    func repoint(to ids: [PostID], continuation: SnapFeedContinuation?) async {
        await repoint(to: ids)
    }
}

/// The one kind of post a vertical feed pages through (#1421, the owner
/// 2026-10-19): opened on a media post (photo, video, carousel), media posts
/// only; opened on a text post, text posts only. Read off the OPENING post —
/// the screens a feed is opened from keep their mixed lists.
enum SnapFeedKindScope: Equatable, Sendable {
    case media, text

    /// A post with no attachment is a text post — `GalleryFilter.Format
    /// .short`'s rule; a carousel is media.
    init(_ entry: FeedEntry) {
        self = entry.post.attachments.isEmpty ? .text : .media
    }

    func admits(_ entry: FeedEntry) -> Bool { Self(entry) == self }
}

actor FixedPostsFeedProvider: FeedProviding, RepointableFeedProviding, GonePostsReporting {
    private let base: any FeedProviding
    private var ids: [PostID]
    /// The source's next posts after a given one — see `SnapFeedContinuation`.
    private var continuation: SnapFeedContinuation?
    /// The last post served, where the continuation picks up.
    private var lastServed: PostID?
    /// Every post this window has served, so none is served twice (#3025).
    ///
    /// ⚠️ THE CONTINUATION WALKS THE SOURCE'S ORDER, AND THE WINDOW MAY BE IN
    /// ANOTHER: a discover grid's mosaic places its posts out of the search's
    /// order, the window is its tiles from the tapped one on, and what follows
    /// the window's last tile in the search's order can be a post the window
    /// already holds. Measured on `#travel`, tile 4: the window ended on
    /// post-0119, the search had post-0117 after it, and the first page came
    /// out `[…, post-0117, post-0117]` — a trap in the feed's render.
    private var served: Set<PostID> = []
    /// The token a page hands back while the source may have more. Opaque to
    /// the feed; this provider keeps its own place (`lastServed`).
    static let continuationToken = "continue"
    /// Continuation steps whose posts ALL fail to hydrate, walked through in a
    /// row: such a page brings no row to come on screen and ask again.
    static let maxEmptySteps = 5
    /// Whether `ids` is everything the source has — a map marker's or a
    /// cluster's posts — so the first page is also the last (#628). Only
    /// meaningful without a continuation; with one, the continuation's own
    /// `nil` says when the end is reached.
    private var isCompleteSet: Bool
    /// Whether this is a vertical feed's provider, which keeps to its opening
    /// post's kind (#1421) — not a hydration helper (a place's or a search
    /// surface's posts, Discover's pages), which serves every id it is given.
    private let keepsToOpeningKind: Bool
    /// The kind this window keeps to: read off its first post once hydrated,
    /// and read again on every repoint, so a reused feed never keeps a kind
    /// that was another opening's. Nil: no scope (not kept, or the opening
    /// post did not hydrate — then nothing is filtered rather than everything).
    private(set) var scope: SnapFeedKindScope?
    /// The opening post's kind as the opener knew it (the tile it flew from),
    /// for a window whose opening post did not come back (#2048).
    private var openingKind: SnapFeedKindScope?
    /// Posts the server answered GONE since the feed last asked (#2048).
    private var gone: Set<PostID> = []
    /// A scoped page the source cut short is filled from the continuation up
    /// to this many posts, in at most `maxFillRounds` asks — text posts are
    /// rarer, and a page with one post on it reads as the end.
    static let scopedPageMinimum = 5
    static let maxFillRounds = 8

    init(
        base: any FeedProviding, ids: [PostID], continuation: SnapFeedContinuation? = nil,
        isCompleteSet: Bool = false, keepsToOpeningKind: Bool = false,
        openingKind: SnapFeedKindScope? = nil
    ) {
        self.openingKind = openingKind
        self.base = base
        self.ids = ids
        self.continuation = continuation
        self.isCompleteSet = isCompleteSet
        self.keepsToOpeningKind = keepsToOpeningKind
    }

    /// Aims this provider at a different set. The next `loadFirstPage` serves
    /// it; nothing is cached here, so there is nothing else to invalidate. A
    /// re-aimed window is a whole set unless it brings its own continuation:
    /// whatever followed the old one does not follow this one.
    func repoint(to ids: [PostID], continuation: SnapFeedContinuation?) {
        self.ids = ids
        self.continuation = continuation
        lastServed = nil
        // Read again off the new opening post (`loadFirstPage`).
        scope = nil
        openingKind = nil
        // A re-aimed window is somebody's window, not a whole set.
        isCompleteSet = false
    }

    /// A re-aimed window with nothing after it.
    func repoint(to ids: [PostID]) {
        repoint(to: ids, continuation: nil)
    }

    func cachedFirstPage() async -> [FeedEntry]? { nil }

    /// Forwarded: the pre-push seed peeks THROUGH this provider at the real
    /// repository's warmed cache (the pins prewarmed it).
    nonisolated func peekPost(_ id: PostID) -> FeedEntry? { base.peekPost(id) }

    func loadFirstPage() async throws -> FeedPage {
        lastServed = ids.last
        served = []
        // ⚠️ A WINDOW IT COULD NOT READ IS NOT AN EMPTY ONE (#1435). The
        // feed REPLACES its seeded pages with this answer, so a post dropped
        // for a timeout or an offline blip left the screen under the viewer —
        // all of them, offline. Unread, the load fails instead: the feed keeps
        // what it shows and asks again later.
        let window = await resolve(ids.filter { served.insert($0).inserted })
        if let failure = window.unread { throw failure }
        var entries = window.entries
        var ended = false
        if keepsToOpeningKind {
            // The opening post is the window's first, and always its own kind.
            //
            // ⚠️ AS IT WAS OPENED, EVEN GONE (#2048). The kind used to be read
            // off the window's entry alone, so an opening post the server no
            // longer shows left no scope: text posts entered a media feed,
            // and the text page that took the opening post's place rested in
            // its comments panel over the departed video. The device's copy
            // (the tile's) or the kind the opener passed says it instead.
            let opening = ids.first.flatMap { first in entries.first { $0.post.id == first } ?? base.peekPost(first) }
            scope = opening.map(SnapFeedKindScope.init) ?? openingKind
            entries = kept(entries)
            // A short window is filled from what follows, so the feed does
            // not read "the end" while the source has more of this kind.
            if scope != nil, continuation != nil, entries.count < Self.scopedPageMinimum, let after = lastServed {
                let more = try? await followOn(after: after, wanting: Self.scopedPageMinimum - entries.count)
                entries += more?.entries ?? []
                ended = more?.ended ?? false
            }
        }
        return FeedPage(
            entries: entries,
            nextPageToken: continuation == nil || ended ? nil : Self.continuationToken,
            isCold: false,
            // A window with no continuation is the end only when it is the
            // whole set; otherwise its last post may be the middle of one.
            isEndOfSource: ended || (continuation == nil && isCompleteSet)
        )
    }

    /// `entries` of the window's kind; all of them without a scope.
    private func kept(_ entries: [FeedEntry]) -> [FeedEntry] {
        guard let scope else { return entries }
        return entries.filter(scope.admits)
    }

    /// The source's next posts, hydrated (#638).
    ///
    /// ⚠️ An EMPTY step throws: the source had nothing right now (a failed
    /// page), and a throw is what keeps the feed's token, so its next approach
    /// asks again. Only `nil` — the source has no more — ends the feed.
    func loadPage(afterToken token: String) async throws -> FeedPage {
        guard continuation != nil, let after = lastServed else {
            return FeedPage(entries: [], nextPageToken: nil, isCold: false)
        }
        let page = try await followOn(after: after, wanting: scope == nil ? 1 : Self.scopedPageMinimum)
        guard !page.ended else {
            // The source said so: nothing follows (#628) — after whatever of
            // this kind the last asks still found.
            return FeedPage(entries: page.entries, nextPageToken: nil, isCold: false, isEndOfSource: true)
        }
        // Nothing of this kind yet, the source not over: the feed keeps its
        // token and asks again on its next approach.
        guard !page.entries.isEmpty else { throw FeedContinuationError.nothingYet }
        return FeedPage(entries: page.entries, nextPageToken: Self.continuationToken, isCold: false)
    }

    /// Asks the continuation for what follows `after` until `wanting` posts of
    /// the window's kind have come, the source ends (`ended`), or the asks run
    /// out — `maxEmptySteps` unscoped (any non-empty step is a page), and
    /// `maxFillRounds` scoped.
    ///
    /// ⚠️ An EMPTY step throws when nothing has come yet: the source had
    /// nothing right now (a failed page), and a throw is what keeps the feed's
    /// token, so its next approach asks again. Only `nil` — the source has no
    /// more — ends the feed.
    private func followOn(after start: PostID, wanting: Int) async throws -> (entries: [FeedEntry], ended: Bool) {
        guard let continuation else { return ([], true) }
        var after = start
        var found: [FeedEntry] = []
        for _ in 0..<(scope == nil ? Self.maxEmptySteps : Self.maxFillRounds) {
            guard let next = await continuation(after) else { return (found, true) }
            guard let last = next.last else {
                if found.isEmpty { throw FeedContinuationError.nothingYet }
                return (found, false)
            }
            after = last
            lastServed = last
            // Not on screen yet: a post that could not be read is skipped
            // here, as before; one already served is not asked again.
            found += kept(await resolve(next.filter { served.insert($0).inserted }).entries)
            if found.count >= wanting { break }
        }
        return (found, false)
    }

    /// One post's read: its entry, gone (the server says no one sees it),
    /// or failed for any other reason (offline, a timeout, a server fault).
    enum Hydration: Sendable {
        case loaded(FeedEntry)
        case gone
        case failed(any Error)
    }

    /// The window's posts in the given order (#1435):
    /// - a post the server says is GONE leaves — one missing pin must not
    ///   blank the feed, and its page shows it unavailable (#1403);
    /// - a post that failed for any OTHER reason is the copy the device
    ///   holds, when it holds one;
    /// - otherwise it is `unread`, with the first such failure — the window
    ///   could not be read, which is not the same as having no such post.
    func resolve(_ ids: [PostID]) async -> (entries: [FeedEntry], unread: (any Error)?) {
        var entries: [FeedEntry] = []
        var unread: (any Error)?
        for (id, read) in await hydrate(ids) {
            switch read {
            case .loaded(let entry): entries.append(entry)
            case .gone: gone.insert(id)
            case .failed(let error):
                if let held = base.peekPost(id) {
                    entries.append(held)
                } else if unread == nil {
                    unread = error
                }
            }
        }
        return (entries, unread)
    }

    /// Hydrates concurrently, preserving the given order.
    private func hydrate(_ ids: [PostID]) async -> [(PostID, Hydration)] {
        let base = base
        let hydrated = await withTaskGroup(of: (Int, Hydration).self) { group in
            for (index, id) in ids.enumerated() {
                group.addTask {
                    do {
                        return (index, .loaded(try await base.loadPost(id)))
                    } catch FeedError.notFound {
                        return (index, .gone)
                    } catch {
                        return (index, .failed(error))
                    }
                }
            }
            var collected: [(Int, Hydration)] = []
            for await result in group { collected.append(result) }
            return collected
        }
        return hydrated.sorted { $0.0 < $1.0 }.map { (ids[$0.0], $0.1) }
    }

    func loadPost(_ id: PostID) async throws -> FeedEntry {
        try await base.loadPost(id)
    }

    func takeGoneIDs() async -> Set<PostID> {
        defer { gone.removeAll() }
        return gone
    }

    func revalidatePost(_ id: PostID) async throws -> FeedEntry {
        try await base.revalidatePost(id)
    }

    /// Each post comes from `base.loadPost`, whose cache keeps a count as it
    /// was fetched.
    nonisolated var pagesCarryFreshCounts: Bool { false }

    /// Forwarded, like the peek: the post is held where every read looks.
    func remember(_ entry: FeedEntry) async {
        await base.remember(entry)
    }
}

/// The source had no posts to give right now — a failed page. The feed keeps
/// its place and asks again on its next approach.
enum FeedContinuationError: Error {
    case nothingYet
}
