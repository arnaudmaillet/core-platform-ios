import CoreGraphics

/// The full-screen feed's hold past its last loaded post (#2855, design doc
/// § 5, the owner 2026-12-11): the ONE place the feed blocks a swipe.
///
/// - **It holds** at the last loaded post while the next page is on its way:
///   the pager settles back there, with the paging loader under it, rather
///   than bouncing into an empty page.
/// - **It moves on by itself only if asked** ("Avance seul si demandé"): a
///   release toward the next post, or a text page's turn, during the hold
///   asks; when the page lands, the feed settles onto the post after it.
///   Unasked, the next post is simply there for the next swipe.
/// - **A failure releases it**: what was asked is forgotten, and the loader
///   turns into an inline retry (never a toast).
/// - **An exhausted source** keeps today's end (#628).
///
/// Pure: decided from the pages, the post settled on and the pagination, so
/// every rule is unit-tested (`SnapPaginationHoldTests`).
struct SnapPaginationHold: Equatable {
    typealias Pagination = FeedViewModel.Pagination

    /// The last loaded post a "next" was asked on, while held.
    private(set) var askedAt: Int?

    /// Whether a "next" waits for the page to land.
    var wantsNext: Bool { askedAt != nil }

    /// Whether the post at `index` is held: the last one loaded, while the
    /// next page is on its way.
    static func holds(index: Int, count: Int, pagination: Pagination) -> Bool {
        count > 0 && index == count - 1 && pagination == .loading
    }

    /// Whether a release asks for the next post: settling on the last loaded
    /// post (`index`) and either flicked toward the next one or pulled past
    /// it by at least a quarter of a page.
    static func releaseAsksNext(
        index: Int, count: Int, offsetY: CGFloat, velocityY: CGFloat, page: CGFloat
    ) -> Bool {
        guard count > 0, index == count - 1, page > 0 else { return false }
        let lastTop = CGFloat(count - 1) * page
        return velocityY > 0 || offsetY > lastTop + page / 4
    }

    /// A "next" during the hold: kept for the page's landing. False — nothing
    /// kept — when the post is not held.
    mutating func ask(index: Int, count: Int, pagination: Pagination) -> Bool {
        guard Self.holds(index: index, count: count, pagination: pagination) else { return false }
        askedAt = index
        return true
    }

    /// The page settled on another post: what was asked is forgotten.
    mutating func settled(on index: Int) {
        if let askedAt, askedAt != index { self.askedAt = nil }
    }

    /// A render went out: the post to settle onto now, when a "next" was
    /// asked on the post still settled and the page brought one after it.
    /// A failure or an exhausted source ends the wait.
    mutating func rendered(count: Int, settledIndex: Int, pagination: Pagination) -> Int? {
        guard let askedAt else { return nil }
        if count > askedAt + 1 {
            self.askedAt = nil
            return settledIndex == askedAt ? askedAt + 1 : nil
        }
        // A page that brought nothing is asked again at once (idle for a
        // turn): the wait holds; only a failure or the end ends it.
        if pagination == .failed || pagination == .exhausted { self.askedAt = nil }
        return nil
    }

    /// What the foot of the screen shows at the end of what is loaded.
    enum Foot: Equatable {
        case nothing
        /// The paging loader: the feed is held.
        case loader
        /// The inline retry: the page failed.
        case retry
    }

    /// The loader while held and pulled past the last post, or asked; the
    /// retry while the reader is on the last post of a failed page.
    static func foot(
        index: Int, count: Int, pagination: Pagination, pulling: Bool, asked: Bool
    ) -> Foot {
        guard count > 0, index == count - 1 else { return .nothing }
        switch pagination {
        case .loading: return pulling || asked ? .loader : .nothing
        case .failed: return .retry
        case .idle, .exhausted: return .nothing
        }
    }
}
