import CoreModels
import CoreStorage
import Foundation

/// Which map posts the viewer has seen, and when they last watched one in a
/// reader (#2926, `-map-mvp`), on the device, one list per profile
/// (`StorageScope`, `MapSeenPeopleStore`'s rule).
///
/// - **Seen**: heard on the map (the heard face, #2769) or shown in a reader.
///   What "unseen first" and "two seen in a row: the next ring" read, and
///   the pill's "New" (#2925).
/// - **Watched**: shown in a reader opened from the map. A post watched in
///   the last day never comes back in a reader (#2926).
///
/// ⚠️ A LOCAL STAND-IN. Nothing records whether a viewer FINISHED a post
/// (no completion event anywhere, `BACKEND_GAPS` §19); "watched" is "was in
/// front in the reader". The server-side seen state is backend#1000's need.
final class MapSeenPosts: @unchecked Sendable {
    static let baseKey = "maps.seenPosts"
    /// The most posts kept: the oldest go first.
    static let capacity = 600
    /// How long a watched post stays out of the reader's sets.
    static let watchedWindow: TimeInterval = 24 * 3600

    private let defaults: UserDefaults
    private let scope: StorageScope
    private let lock = NSLock()
    private var key: String { scope.profileKey(Self.baseKey, adoptingLegacyIn: defaults) }

    init(defaults: UserDefaults = .standard, scope: StorageScope) {
        self.defaults = defaults
        self.scope = scope
    }

    /// Whether `post` was ever seen.
    func isSeen(_ post: PostID) -> Bool {
        lock.withLock { read()[post.rawValue] != nil }
    }

    /// Whether `post` was watched in a reader within the window before `now`.
    func wasWatched(_ post: PostID, within window: TimeInterval = watchedWindow, now: Date = Date()) -> Bool {
        lock.withLock {
            guard let entry = read()[post.rawValue], entry.count > 1, entry[1] > 0 else { return false }
            let watched = entry[1]
            return now.timeIntervalSince1970 - watched < window
        }
    }

    /// `post` was heard on the map at `date`.
    func markSeen(_ post: PostID, at date: Date = Date()) {
        write(post) { entry in entry[0] = date.timeIntervalSince1970 }
    }

    /// `post` was in front in a reader at `date`: seen and watched.
    func markWatched(_ post: PostID, at date: Date = Date()) {
        write(post) { entry in
            entry[0] = date.timeIntervalSince1970
            entry[1] = date.timeIntervalSince1970
        }
    }

    /// Each post: [seen at, watched at (0: never)], in seconds.
    private func read() -> [String: [TimeInterval]] {
        defaults.dictionary(forKey: key) as? [String: [TimeInterval]] ?? [:]
    }

    private func write(_ post: PostID, _ change: (inout [TimeInterval]) -> Void) {
        lock.withLock {
            var all = read()
            var entry = all[post.rawValue] ?? [0, 0]
            change(&entry)
            all[post.rawValue] = entry
            if all.count > Self.capacity {
                for (id, _) in all.sorted(by: { ($0.value.first ?? 0) < ($1.value.first ?? 0) })
                    .prefix(all.count - Self.capacity) {
                    all[id] = nil
                }
            }
            defaults.set(all, forKey: key)
        }
    }
}
