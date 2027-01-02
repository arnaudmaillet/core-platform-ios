import CoreModels
import Foundation
import ThreadKit

/// The Popular tab's stream (#2007): a post's comments in the server's
/// popularity order (`ListTopLevel` POPULARITY, #977) — most liked first,
/// ties to the newest — beside Recent's, which `PostDetailViewModel` keeps.
///
/// - **Loaded when the panel mounts,** right after Recent's first page, so
///   its first page is there before the viewer can reach the tab. A text
///   page's screenful warmed ahead (#2855, `cachedOpening`) is shown at once
///   instead, with nothing asked.
/// - **Paged downward;** the ranking is read again per page, so a comment
///   whose likes moved between two pages can come back: it is dropped.
/// - **The viewer's own comments,** sent while the panel is open, lead it
///   as theirs (`addOwn`), the way Instagram shows yours first, without the
///   tab changing.
@MainActor
final class RankedCommentsStream {
    /// The ranked pages, as the server gave them.
    private var ranked: [CommentEntry] = []
    /// The viewer's top-level comments sent here, newest first.
    private var own: [CommentEntry] = []
    /// The ids of the viewer's replies sent here (#2572): Popular's cut is
    /// decided without them, so a reply never changes which threads it shows.
    private var sentReplyIDs: Set<String> = []
    private var nextToken: String?
    private var load: Task<Void, Never>?
    private var generation = 0
    /// Whether the first page has answered.
    private(set) var hasAnswered = false
    /// Whether the first page failed with nothing to show.
    private(set) var hasFailed = false
    /// Called when what the stream shows changed.
    var onChange: (() -> Void)?
    /// The first page's size, asked as it leaves: a text page's screenful
    /// (#2844, `TextPageOpening`); nil, the source's page size. Later pages
    /// are the source's own.
    var firstPageLimit: (@MainActor () -> Int?)?

    /// What the tab shows: the viewer's own first, then the ranking.
    var shown: [CommentEntry] {
        let ownIDs = Set(own.map(\.id))
        return own.flatMap { parent in [parent] + ranked.filter { $0.parentID == parent.id } }
            + ranked.filter { !ownIDs.contains($0.id) && !ownIDs.contains($0.parentID ?? "") }
    }

    /// The replies the viewer sent here, `pending` ones still on their way
    /// included: the rows Popular's cut leaves out (#2572).
    func sentReplies(plus pending: [PostDetailViewModel.PendingVoiceComment]) -> Set<String> {
        sentReplyIDs.union(pending.lazy.filter { $0.parentID != nil }.map(\.commentID))
    }

    /// Whether another page is there to ask for.
    var hasMore: Bool { nextToken != nil }

    /// Forgets everything: its first page failed, and is asked again.
    func reset() {
        generation += 1
        load?.cancel()
        load = nil
        ranked = []
        own = []
        sentReplyIDs = []
        nextToken = nil
        hasAnswered = false
        hasFailed = false
    }

    /// The first ranked page, once: the opening held for this size when
    /// there is one, otherwise asked.
    func loadFirst(postID: PostID, from provider: any CommentsProviding) {
        guard load == nil, !hasAnswered else { return }
        let asked = generation
        hasFailed = false
        let limit = firstPageLimit?()
        // ⚠️ IN THIS TURN, with nothing awaited (#2855): the panel mounts
        // inside a layout pass, and a page it has to await is a skeleton on
        // screen. Only a sized opening is read here — the shared first page
        // is Recent's, never Popular's.
        // ⚠️ AND NOT REFRESHED BEHIND IT, unlike Recent and unlike design doc
        // #2855's first wording (the owner, 2026-12-11, on #2855): a ranking
        // that moves under the locked page (#2844) is a jump. An opening
        // older than `CommentOpeningCache.freshFor` (300 s) is no hit, and
        // the opening asks as before.
        if let limit, let held = provider.cachedOpening(for: postID, order: .popular, limit: limit) {
            Self.trace(postID, limit: limit)
            show(held)
            return
        }
        load = Task { [weak self] in
            let page = try? await provider.loadCommentsPage(for: postID, after: nil, order: .popular, limit: limit)
            guard let self, self.generation == asked else { return }
            self.load = nil
            guard let page else {
                self.hasFailed = true
                self.onChange?()
                return
            }
            self.show(page)
        }
    }

    /// The first page, answered.
    private func show(_ page: CommentPage) {
        hasAnswered = true
        nextToken = page.nextPageToken
        ranked = Self.appending(page.entries, to: [])
        onChange?()
    }

    /// `-comments-log`: an opening shown from what the warm held.
    private static func trace(_ postID: PostID, limit: Int) {
        #if DEBUG
        if CommentsRepository.logsRequests { print("[comments] opening held \(postID.rawValue) limit=\(limit)") }
        #endif
    }

    /// The next ranked page, when there is one and none is on its way.
    func loadMore(postID: PostID, from provider: any CommentsProviding) {
        guard load == nil, hasAnswered, let token = nextToken else { return }
        let asked = generation
        load = Task { [weak self] in
            let page = try? await provider.loadCommentsPage(for: postID, after: token, order: .popular, limit: nil)
            guard let self, self.generation == asked else { return }
            self.load = nil
            guard let page else { return }
            self.nextToken = page.nextPageToken
            let before = self.ranked.count
            self.ranked = Self.appending(page.entries, to: self.ranked)
            if self.ranked.count != before { self.onChange?() }
        }
    }

    /// The viewer's comment: a top-level one leads the tab; a reply goes
    /// under its parent, wherever that is, and is kept out of the cut.
    /// `notify` false for a caller that emits next anyway.
    func addOwn(_ entry: CommentEntry, notify: Bool = true) {
        guard !own.contains(where: { $0.id == entry.id }), !ranked.contains(where: { $0.id == entry.id }) else { return }
        if entry.parentID == nil {
            own.insert(entry, at: 0)
        } else if ranked.contains(where: { $0.id == entry.parentID }) || own.contains(where: { $0.id == entry.parentID }) {
            ranked = PostDetailViewModel.inserting(entry, into: ranked)
            sentReplyIDs.insert(entry.id)
        }
        if notify { onChange?() }
    }

    /// A thread's newly loaded replies, under its parent wherever it stands:
    /// the viewer's own threads keep their replies in the ranking, which
    /// `shown` reads them from. Returns whether anything changed; nothing is
    /// announced — the caller emits.
    @discardableResult
    func insertReplies(_ fresh: [CommentEntry], under parentID: String, exhausted: Bool) -> Bool {
        let before = shown
        if let ownIndex = own.firstIndex(where: { $0.id == parentID }) {
            ranked = Self.appending(fresh, to: ranked)
            if exhausted {
                own[ownIndex].replyCount = ranked.filter { $0.parentID == parentID }.count
            }
        } else {
            ranked = PostDetailViewModel.insertingReplies(fresh, under: parentID, exhausted: exhausted, into: ranked)
        }
        return shown != before
    }

    /// One change to every comment held — a review, a delete — in both the
    /// ranking and the viewer's own.
    func update(_ transform: ([CommentEntry]) -> [CommentEntry]) {
        let before = shown
        ranked = transform(ranked)
        own = transform(own)
        if shown != before { onChange?() }
    }

    /// `page` after `list`, without the ids already there: the ranking is
    /// read again per page (comment.v1).
    static func appending(_ page: [CommentEntry], to list: [CommentEntry]) -> [CommentEntry] {
        var known = Set(list.map(\.id))
        return list + page.filter { known.insert($0.id).inserted }
    }
}
