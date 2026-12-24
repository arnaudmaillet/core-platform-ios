import CoreModels
import Foundation

/// The viewer's posts this device published since the app opened (#3108), for
/// the surfaces that read their posts from the server and would only learn of
/// a new one at their next read: the author's gallery and the map.
///
/// ⚠️ EACH SURFACE SHOWS A POST FROM HERE UNTIL ITS OWN ANSWER HAS HELD IT
/// (`answered`), and never again after: from then on the server is right, a
/// post deleted from another phone included. Showing both is what a surface
/// must not do: it matches them by id.
///
/// One for the app, written by the publish (`PostComposer`) before anything is
/// said of the post. `ComposedPostChannel` beside it is the news alone, for a
/// feed on screen: it holds nothing for a surface that is built later.
@MainActor
public final class JustPublishedPosts {
    public enum Surface: Hashable, Sendable, CaseIterable { case gallery, map }

    /// Newest first.
    private var posts: [FeedEntry] = []
    private var answers: [Surface: Set<PostID>] = [:]
    /// Deleted by their author: on no surface, whatever an answer holds.
    private var withheld: Set<PostID> = []
    private let changes = StoreChanges<Void>()
    private var viewerSubscription: ViewerEventSubscription?

    /// `viewerEvents`: they are the viewer's, and go with them.
    public init(viewerEvents: ViewerEvents) {
        viewerSubscription = viewerEvents.onViewerChange { [weak self] in self?.forgetAll() }
    }

    /// Calls back when a post was added or taken away, for as long as what is
    /// returned is kept.
    public func observe(_ onChange: @escaping @MainActor () -> Void) -> StoreObservation {
        changes.observeOnMain { onChange() }
    }

    public func add(_ entry: FeedEntry) {
        posts.removeAll { $0.post.id == entry.post.id }
        posts.insert(entry, at: 0)
        changes.send()
    }

    /// `add`, unless the app has gone to another profile while it was on its
    /// way: these are the viewer's.
    public func add(_ entry: FeedEntry, viewedBy viewer: StorageScope.Owner) {
        guard case .member(_, let profile) = viewer, profile == nil || profile == entry.author.id.rawValue else {
            return
        }
        add(entry)
    }

    /// Its author deletes the post, and may still undo it (`restore`): it goes
    /// from every surface at once, the server's answer or not.
    public func withhold(_ id: PostID) {
        guard isHeld(id), withheld.insert(id).inserted else { return }
        changes.send()
    }

    /// The deletion was undone, or refused: every surface shows it again at
    /// once.
    public func restore(_ id: PostID) {
        guard isHeld(id), withheld.remove(id) != nil else { return }
        for surface in Surface.allCases { answers[surface]?.remove(id) }
        changes.send()
    }

    /// The post was deleted. Withheld from now on: an answer asked for before
    /// may still hold it.
    public func remove(_ id: PostID) {
        guard isHeld(id) else { return }
        posts.removeAll { $0.post.id == id }
        withheld.insert(id)
        changes.send()
    }

    /// Whether this device published `id` since the app opened, and its author
    /// kept it.
    public func contains(_ id: PostID) -> Bool { isHeld(id) && !isWithheld(id) }

    /// `id`'s place among them, the first published 1: the newest is the
    /// highest. Nil for a post that is not one of them, or no longer.
    public func rank(of id: PostID) -> Int? {
        guard !isWithheld(id), let index = posts.firstIndex(where: { $0.post.id == id }) else { return nil }
        return posts.count - index
    }

    /// Whether the author deleted `id` here: no surface shows it.
    public func isWithheld(_ id: PostID) -> Bool { withheld.contains(id) }

    private func isHeld(_ id: PostID) -> Bool { posts.contains { $0.post.id == id } }

    /// The posts `surface` has yet to be told of by the server.
    public func awaited(on surface: Surface) -> [FeedEntry] {
        posts.filter { answers[surface]?.contains($0.post.id) != true && !isWithheld($0.post.id) }
    }

    /// The same, of `author`'s posts alone.
    public func awaited(on surface: Surface, by author: ProfileID) -> [FeedEntry] {
        awaited(on: surface).filter { $0.author.id == author }
    }

    /// The server's answer to `surface` held `ids`.
    public func answered(_ ids: some Sequence<PostID>, on surface: Surface) {
        guard !posts.isEmpty else { return }
        let mine = Set(posts.map(\.post.id))
        answers[surface, default: []].formUnion(mine.intersection(ids))
    }

    private func forgetAll() {
        posts = []
        answers = [:]
        withheld = []
        changes.send()
    }
}
