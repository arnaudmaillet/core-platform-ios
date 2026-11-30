import CoreModels
import FeedInterface
import MediaPlayback
import UIKit

/// What a featured clip plays in: its preview's picture (#2610).
@MainActor
protocol MapFeaturedVideoHost: AnyObject {
    /// The surface the clip draws on.
    var videoRenderView: VideoRenderView { get }
    /// Shows the live surface over the picture once its layer has drawn —
    /// whenever that is, before, during or after the marker's grow — or takes
    /// it away, the picture under it showing again.
    func showLiveVideo(_ shown: Bool)
}

extension PinCardView: MapFeaturedVideoHost {
    /// ⚠️ NO POSTER: the card's own picture is right under the surface (which
    /// paints no ground), at the crop the surface will show. A poster laid
    /// out at the grown size would show another crop through the grow.
    func showLiveVideo(_ shown: Bool) {
        videoRenderView.setPoster(nil)
        if shown {
            videoRenderView.fadeInOnFirstFrame(over: 0.15)
        } else {
            videoRenderView.hideCrossFading()
        }
    }
}

/// The featured video's clip, live in its preview (#2610, the owner,
/// 2026-11-29): the ONLY player on the map.
///
/// - **The page's own player.** The clip is the post page's player, started
///   by the feed (`FeedFeatureBuilding.prerollPlayback`, played on at once):
///   the feed's pool, the page's clip and scope. So the preview obeys the
///   viewer's preloading and autoplay preferences, Low Power and the
///   device's heat, as the map's preroll did (#654) — and a tap on the
///   preview hands the running player to the post (`handOff`): the hero
///   flies it live and the page joins it.
/// - **Muted and looping**, as every pooled clip plays.
/// - **Nothing plays while the map moves fast** (#2599; slow, it plays on,
///   #2621): `pause()` holds the frame it shows — no jump when it plays on.
/// - **One at a time:** another post's `play` stops the one before it.
/// - **Independent of the marker's motion:** the pick and the map's moves
///   drive it; the grow, the shrink and their settles never start, pause or
///   reveal it (`MapFeaturedHalo+Live` keeps its surface rendering through
///   them).
///
/// ⚠️ EVERY CALL ON THE PLAYER GOES THROUGH THE WARM. The clip lives in the
/// FEED's pool, not the map's (`mapsVideoPlayback` is another instance): a
/// pause or a detach asked of the map's pool would move the player and
/// leave the feed's pool's books describing another state.
@MainActor
final class MapFeaturedPlayback {
    /// The post page's player for a post, started; nil when there is none
    /// to play or the device should not spend one.
    typealias Start = @MainActor (PostID) -> (any FeedPlaybackWarm)?

    private let start: Start
    /// How many times, and how often, the preview asks to join the player
    /// while the feed resolves it: about five seconds.
    static let attachLooks = 100
    static let attachInterval: Duration = .milliseconds(50)

    /// The post whose clip plays, or was handed to its page and still shows.
    private(set) var postID: PostID?
    private var warm: (any FeedPlaybackWarm)?
    /// The warm handed to an open, held only to take the preview off it.
    private var handed: (any FeedPlaybackWarm)?
    private weak var host: (any MapFeaturedVideoHost)?
    private var attach: Task<Void, Never>?
    /// Whether the preview draws the player yet.
    private(set) var isAttached = false
    /// Held by a moving map.
    private(set) var isPaused = false

    /// Asked to try again when the feed had no player to give yet — the
    /// post not hydrated, the map's sweep warming it on the same settle
    /// (#654 measured the first ask beating it). The host re-checks that the
    /// map still rests before it plays.
    var onRetry: (@MainActor () -> Void)?
    static let startRetries = 3
    static let startRetryDelay: Duration = .milliseconds(1500)
    private var retry: Task<Void, Never>?
    private var retries: (id: PostID, count: Int)?
    /// Told once the clip's own size is known, after it joins: the grown
    /// marker takes the clip's shape when the post did not say it.
    var onVideoSize: (@MainActor () -> Void)?
    private var sizeWatch: Task<Void, Never>?

    init(start: @escaping Start) {
        self.start = start
    }

    /// Whether `id`'s clip is the map's — playing, or held by a moving map.
    func holds(_ id: PostID) -> Bool { warm != nil && postID == id }

    /// Whether a clip plays now.
    var isPlaying: Bool { warm != nil && !isPaused }

    /// `id`'s clip plays in `host`: on from where a moving map held it, or
    /// started — the clip before it stopped. Nothing to play leaves the
    /// picture as it is.
    func play(_ id: PostID, on host: any MapFeaturedVideoHost) {
        if let warm, postID == id, self.host === host {
            guard isPaused else { return }
            isPaused = false
            warm.resume(at: nil)
            return
        }
        stop()
        guard let warm = start(id) else { return scheduleRetry(for: id) }
        retries = nil
        postID = id
        self.warm = warm
        self.host = host
        // A preroll stops on its first frame unless it is played on first.
        warm.resume(at: nil)
        host.showLiveVideo(true)
        guard !join() else { return }
        attach = Task { [weak self] in
            for _ in 0..<Self.attachLooks {
                try? await Task.sleep(for: Self.attachInterval)
                guard let self, !Task.isCancelled, self.warm != nil else { return }
                if self.join() { return }
            }
        }
    }

    /// Nothing to play yet: asks again a little later, a few times per post.
    private func scheduleRetry(for id: PostID) {
        let count = retries?.id == id ? retries?.count ?? 0 : 0
        guard count < Self.startRetries else { return }
        retries = (id, count + 1)
        retry = Task { [weak self] in
            try? await Task.sleep(for: Self.startRetryDelay)
            guard let self, !Task.isCancelled else { return }
            self.retry = nil
            self.onRetry?()
        }
    }

    /// The preview joins the player, once the feed has one: true once it
    /// draws it. (A map that moves before then lets the clip go: `pause`.)
    private func join() -> Bool {
        guard let warm, let host, warm.mirror(onto: host.videoRenderView) else { return false }
        isAttached = true
        attach = nil
        watchVideoSize(of: host.videoRenderView)
        return true
    }

    /// Looks for the clip's size a few times a second until it is known —
    /// its item resolves after the join — never waiting on it.
    private func watchVideoSize(of surface: VideoRenderView) {
        sizeWatch?.cancel()
        sizeWatch = Task { [weak self, weak surface] in
            for _ in 0..<Self.attachLooks {
                guard let surface, !Task.isCancelled else { return }
                if surface.nativeVideoSize != nil { self?.onVideoSize?(); return }
                try? await Task.sleep(for: Self.attachInterval)
            }
        }
    }

    /// The map moves fast: the clip holds the frame it shows. One not showing
    /// yet is let go — a slow map or the rest starts it again.
    func pause() {
        retry?.cancel()
        retry = nil
        guard warm != nil, !isPaused else { return }
        guard isAttached, let warm else { return stop() }
        isPaused = true
        warm.pause()
    }

    /// The preview folds, another post is picked, or the map goes: the clip
    /// stops and the preview shows its picture again.
    func stop() {
        attach?.cancel()
        attach = nil
        retry?.cancel()
        retry = nil
        sizeWatch?.cancel()
        sizeWatch = nil
        if let host {
            if isAttached { (warm ?? handed)?.unmirror(from: host.videoRenderView) }
            host.showLiveVideo(false)
        }
        warm?.end(opened: false)
        warm = nil
        handed = nil
        host = nil
        postID = nil
        isAttached = false
        isPaused = false
    }

    /// The post opens from its preview: it takes the running player — the
    /// hero flies it and the page joins it. The preview keeps drawing it
    /// under the flight until `stop()`, at the landing. Nil when `id`'s clip
    /// is not the map's.
    func handOff(_ id: PostID) -> (any FeedPlaybackWarm)? {
        guard let warm, postID == id else { return nil }
        if isPaused { warm.resume(at: nil) }
        isPaused = false
        self.warm = nil
        handed = warm
        return warm
    }
}
