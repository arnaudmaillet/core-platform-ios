import CoreModels
import FeedInterface
import Foundation

/// The touch-down warm (#646): a finger landing on a lone pin's marker starts
/// that post's page player (`FeedFeatureBuilding.warmPlayback`), so the page
/// the tap opens joins a player already running rather than starting its own.
///
/// - **One at a time**: a touch on another post's marker ends the warm before
///   it, unopened; a second touch on the same marker keeps the one running.
/// - **A cancelled touch** (the map took it, a pan or a pinch) lets go now.
/// - **A touch that ended** keeps its warm for `openWindow`: the tap is
///   recognised on touch-up, in the same turn or the next, and opens first.
/// - **The open takes it** (`takeForOpen`): the opened post's warm ends as
///   opened — the page joins it — and any other post's ends unopened.
///
/// The marker flies its still: the warm only starts the page's video sooner
/// (#2610; the grown featured preview, whose clip flew live, went with #2688).
@MainActor
final class MapTouchDownWarm {
    /// Runs `work` after `delay`; injected by the tests, which fire it by hand.
    typealias Scheduler = @MainActor (_ delay: TimeInterval, _ work: @escaping @MainActor () -> Void) -> Void

    /// How long a touch that ended without opening keeps its warm player.
    static let openWindow: TimeInterval = 0.6

    private let scheduler: Scheduler
    private var current: (postID: PostID, warm: any FeedPlaybackWarm)?

    init(scheduler: @escaping Scheduler = { delay, work in
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { MainActor.assumeIsolated { work() } }
    }) {
        self.scheduler = scheduler
    }

    /// The post whose warm runs, if any.
    var postID: PostID? { current?.postID }

    /// A finger landed on `postID`'s marker: the warm before it ends, unopened,
    /// and `start` starts this one. False when it is this post's already, or
    /// when `start` had nothing to warm.
    @discardableResult
    func begin(_ postID: PostID, start: () -> (any FeedPlaybackWarm)?) -> Bool {
        guard current?.postID != postID else { return false }
        end(opened: false)
        guard let warm = start() else { return false }
        current = (postID, warm)
        return true
    }

    /// The finger on `postID`'s marker lifted (`cancelled`: the map took it).
    func touchEnded(on postID: PostID, cancelled: Bool) {
        guard let held = current, held.postID == postID else { return }
        guard !cancelled else { return end(opened: false) }
        scheduler(Self.openWindow) { [weak self] in
            guard let self, let now = current, now.warm === held.warm else { return }
            end(opened: false)
        }
    }

    /// The post `postID` opens: its warm, ended as opened so the page joins
    /// it; nil — any other post's warm ended unopened — otherwise.
    func takeForOpen(_ postID: PostID?) -> (any FeedPlaybackWarm)? {
        let warm = current.flatMap { $0.postID == postID ? $0.warm : nil }
        end(opened: warm != nil)
        return warm
    }

    /// Ends the running warm, if any.
    func end(opened: Bool) {
        guard let held = current else { return }
        current = nil
        held.warm.end(opened: opened)
    }
}
