import CoreModels
import Foundation

/// Which sized first page a post opens on (#2855): the post, the order and
/// the request's own `limit` — a text page's Popular screenful
/// (`TextPageOpening`). Two screens of different heights ask two limits,
/// and each is its own page.
struct CommentOpeningKey: Hashable, Sendable {
    let postID: PostID
    let order: CommentSortOrder
    let limit: Int
}

/// The sized first pages a post OPENS on (#2855), readable without awaiting,
/// as `TopCommentsCache` is: the text page's panel mounts inside a layout
/// pass, and a page in hand renders on its first frame with nothing asked.
///
/// ⚠️ NEVER THE SHARED FIRST PAGE. Recent's page of the source's size is
/// what every other surface reads (`cachedTopComments`: the band, the
/// subtitle zone, the comments sheet). A screenful is shorter and ranked, so
/// it lives here, read only by the opening that asked for that size.
///
/// - **Fresh or nothing:** a page older than `freshFor` is a miss, and the
///   opening asks the network as it did before. A page is never refreshed
///   under the reader: a ranking that moves under a locked page (#2844) is
///   the jump the opening is built to avoid.
/// - **Bounded:** at most `capacity` pages, the least recently used going
///   first, and emptied on a viewer change (the server filters each page for
///   its reader).
final class CommentOpeningCache: @unchecked Sendable {
    /// How long a page stands for the post's opening without being asked again.
    static let freshFor: TimeInterval = 300
    /// The pages held: the feed's data window (−1…+2) and the map's warmed
    /// text markers (at most 16), with room to spare.
    static let capacity = 32

    private struct Held {
        let page: CommentPage
        let storedAt: Date
    }

    private let lock = NSLock()
    private var pages: [CommentOpeningKey: Held] = [:]
    /// Least recently used first.
    private var order: [CommentOpeningKey] = []
    private let capacity: Int
    private let freshFor: TimeInterval
    private let now: @Sendable () -> Date

    init(
        capacity: Int = CommentOpeningCache.capacity,
        freshFor: TimeInterval = CommentOpeningCache.freshFor,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.capacity = max(1, capacity)
        self.freshFor = freshFor
        self.now = now
    }

    /// The page held for `key` while it is fresh; a stale one is let go.
    func value(for key: CommentOpeningKey) -> CommentPage? {
        let date = now()
        return lock.withLock {
            guard let held = pages[key] else { return nil }
            guard date.timeIntervalSince(held.storedAt) < freshFor else {
                pages[key] = nil
                order.removeAll { $0 == key }
                return nil
            }
            touch(key)
            return held.page
        }
    }

    func set(_ page: CommentPage, for key: CommentOpeningKey) {
        let date = now()
        lock.withLock {
            pages[key] = Held(page: page, storedAt: date)
            touch(key)
            while order.count > capacity {
                pages[order.removeFirst()] = nil
            }
        }
    }

    /// Every opening of `postID`: the viewer commented there, and the next
    /// opening must count it.
    func removeAll(for postID: PostID) {
        lock.withLock {
            order.removeAll { $0.postID == postID }
            pages = pages.filter { $0.key.postID != postID }
        }
    }

    func removeAll() {
        lock.withLock {
            pages.removeAll()
            order.removeAll()
        }
    }

    /// Moves `key` to the most recently used end. Called under the lock.
    private func touch(_ key: CommentOpeningKey) {
        order.removeAll { $0 == key }
        order.append(key)
    }

    #if DEBUG
    /// The keys held, least recently used first, for tests.
    var debugKeys: [CommentOpeningKey] { lock.withLock { order } }
    #endif
}
