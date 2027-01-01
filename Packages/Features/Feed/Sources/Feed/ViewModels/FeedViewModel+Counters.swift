import CoreModels
import CoreNetworking
import EntityStore
import PostSurfaces

/// What a page draws of its post's counters: the store's, shared with every
/// other screen (#896, #3253).
extension FeedViewModel {
    /// The like count `model`'s page draws: the post's live one (#896). What
    /// a cell is configured with, so a page scrolled back to shows a like
    /// placed meanwhile, here or elsewhere.
    func visibleLikeCount(for model: FeedItemDisplayModel) -> Int64? {
        entities.post(model.id)?.likeCount ?? model.likeCount
    }

    /// The post's comment count (#3253): the store's, or `opener`'s, what the
    /// list it came from drew. Nil while neither knows.
    func visibleCommentCount(for id: PostID, opener: Int64?) -> Int64? {
        entities.post(id)?.commentCount ?? opener
    }

    /// The server's share count, nil while it counts none.
    func visibleShareCount(for id: PostID) -> Int64? { entities.post(id)?.shareCount }

    /// The viewer's shares of `id`, or the ones that came back (#3253).
    func countShares(_ count: Int, of id: PostID) { entities.addShares(Int64(count), to: id) }

    /// Reads the counters of the posts no list gave any: a link's, a
    /// notification's, a map's. Each post is asked for once: a server that
    /// counts no share answers none, page after page.
    func readMissingCounters(of ids: [PostID]) {
        guard let postCounters else { return }
        let missing = ids.filter { id in
            let known = entities.post(id)
            return (known?.commentCount == nil || known?.shareCount == nil) && !countersAsked.contains(id)
        }
        guard !missing.isEmpty else { return }
        countersAsked.formUnion(missing)
        Task { [entities, weak self] in
            let read = await postCounters.counters(forPostIDs: missing.map(\.rawValue))
            // An outage answered nothing: the next page asks again.
            self?.countersAsked.subtract(missing.filter { read[$0.rawValue] == nil })
            let counts = read.map { (PostID($0.key), PostCounts($0.value)) }
            entities.mergeCounts(Dictionary(counts) { first, _ in first }, tier: .recent, freshness: .fresh)
        }
    }
}

private extension PostCounts {
    init(_ read: PostCounters) {
        self.init(likes: read.likes, comments: read.comments, shares: read.shares)
    }
}
