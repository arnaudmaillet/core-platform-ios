import CoreModels
import PostSurfaces

/// ONE PAGE PER POST (#3025).
///
/// The snap feed's pager is a diffable data source keyed by `PostID`, and
/// `render` maps its items by id: a post listed twice traps in both. A list
/// can still bring one twice — a window filled from a source that walks
/// another order than the window's (`FixedPostsFeedProvider.served`), a page
/// that repeats a post — so the feed keeps each post ONCE, at its FIRST
/// place: the opened post, at the head of its window, keeps the page it
/// opened on, and the later copy is the one that goes.
enum UniquePostOrder {
    /// `items` with each post once, at its first place, in order.
    static func firstOccurrences(_ items: [FeedItemDisplayModel]) -> [FeedItemDisplayModel] {
        var seen = Set<PostID>()
        return items.filter { seen.insert($0.id).inserted }
    }

    /// What `render` lays out: `items` once each. The view model hands over
    /// a list without repeats already, so a repeat here is a merge that
    /// missed one — said out loud in DEBUG, never a trap.
    static func rendered(_ items: [FeedItemDisplayModel]) -> [FeedItemDisplayModel] {
        let unique = firstOccurrences(items)
        #if DEBUG
        if unique.count != items.count {
            var counts: [PostID: Int] = [:]
            for item in items { counts[item.id, default: 0] += 1 }
            let repeated = counts.filter { $0.value > 1 }.keys.map(\.rawValue).sorted()
            print("[feed] render: \(repeated) listed more than once; the first place kept (#3025)")
        }
        #endif
        return unique
    }
}
