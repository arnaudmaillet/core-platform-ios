import Foundation

/// The heard post's clock (#2935): how long the map showed it. It runs only
/// while the map is seen — a reader, the stories, a sheet or the app
/// inactive over it pause it, and it resumes when the map shows again — so
/// a post held on its frame under a cover (#2839) is not heard meanwhile.
/// Pure: the screen hands it the clock.
struct MapUsageHeardClock<Post: Equatable> {
    /// The post heard now, if any.
    private(set) var post: Post?
    /// Whether the map is covered: the clock is paused.
    private(set) var isCovered = false
    /// Seconds seen before the running stretch.
    private var seen: TimeInterval = 0
    /// When the running stretch began; nil while paused or with no post.
    private var since: TimeInterval?

    /// The heard post changed to `next` at `time`: the one heard before and
    /// the seconds the map showed it, if any.
    mutating func change(to next: Post?, at time: TimeInterval) -> (post: Post, seconds: TimeInterval)? {
        guard next != post else { return nil }
        let ended = post.map { (post: $0, seconds: seconds(at: time)) }
        post = next
        seen = 0
        since = next == nil || isCovered ? nil : time
        return ended
    }

    /// The map is covered (or seen again) from `time`: the clock pauses or
    /// resumes.
    mutating func cover(_ covered: Bool, at time: TimeInterval) {
        guard covered != isCovered else { return }
        isCovered = covered
        if covered {
            seen = seconds(at: time)
            since = nil
        } else if post != nil {
            since = time
        }
    }

    /// The seconds the map has shown the heard post by `time`.
    func seconds(at time: TimeInterval) -> TimeInterval {
        seen + (since.map { max(0, time - $0) } ?? 0)
    }
}
