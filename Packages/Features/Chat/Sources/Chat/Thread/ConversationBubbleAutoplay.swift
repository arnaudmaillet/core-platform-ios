import CoreModels
import CoreNavigation
import LaunchArguments
import MediaPlayback
import PostGrid
import QuartzCore
import ThreadKit
import UIKit

/// A shared video's bubble playing muted, on a loop, while it is the one
/// nearest the middle of the conversation (#2742, the owner: "un peu comme
/// Instagram").
///
/// Nothing of its own about HOW a bubble plays: admission (half of the media
/// inside the visible area), the distance from the middle, the fling gate are
/// the shared ranking's (`GridAutoplayRanking`, #861), and the player is
/// `GridVideoPlaybackCoordinator`'s, on the app's one pool, under the post's
/// own scope: one decoder per clip, and the zoom to the full-screen post
/// (#2721) carries that very player, as a grid tile's does. What the
/// conversation adds:
/// - **one at a time** (`concurrentPlayers`), and a bubble that played and
///   leaves the middle is PAUSED where it stands, its last frame kept, until
///   it leaves the screen or its player is wanted (the owner 2026-12-05: a
///   bubble put back to its poster cut the picture on the way back);
/// - **when the screen is the viewer's**: the viewport rule (`viewportShare`,
///   `dev/VIEWPORT_PLAYBACK.md`), and nothing in the background;
/// - **the countdown**: while a bubble plays, its ▶ goes and its length
///   counts down (`ThreadSharedPostView.showRemaining`).
///
/// Never sound: the pool's tiles are muted and ambient, so the viewer's music
/// keeps playing. The sound comes on in the full-screen post.
///
/// **A shared gallery takes part** (#2820, the owner 2026-12-10): its video
/// tiles play baked preview sheets, never a player, but it competes for the
/// one live place by the same rule — admitted with half its grid on screen,
/// ranked by its distance from the middle. Live, its sheets play and every
/// video bubble pauses; another bubble live, its sheets hold their frames;
/// off the screen, they go (`ThreadSharedPostView.unloadGallerySheets`).
@MainActor
final class ConversationBubbleAutoplay: NSObject {
    /// One bubble plays at a time.
    static let concurrentPlayers = 1
    /// Bubbles that played and are still on screen keep their player, paused:
    /// at most this many besides the playing one, the farthest let go first.
    static let pausedKept = 2
    /// How often the playing bubble's countdown reads the playhead.
    static let countdownInterval: TimeInterval = 0.25

    /// A shared video's bubble on screen, its post held: what may play.
    struct Bubble {
        let postID: PostID
        /// The post's stream, the very one the full-screen post opens.
        let url: URL
        let view: ThreadSharedPostView
        /// The bubble's media in the list's coordinate space.
        let mediaFrame: CGRect
    }

    /// A shared gallery's bubble on screen with video tiles to animate.
    struct GalleryBubble {
        let postID: PostID
        let view: ThreadSharedPostView
        /// The grid in the list's coordinate space.
        let mediaFrame: CGRect
    }

    /// The gallery whose sheets play, while it is the live media.
    private weak var liveGallery: ThreadSharedPostView?
    let playback: GridVideoPlaybackCoordinator
    private let pool: VideoPlaybackController
    /// The viewer's Autoplay, the network, Low Power Mode (`SharedPostReader.autoplays`).
    let allowsAutoplay: @MainActor () -> Bool
    /// The conversation's share of the display (#1914): it plays at half and
    /// above, and not under a cover (a sheet at its large detent, #1970).
    let viewportShare: ViewportShare
    /// The screen is the viewer's: on screen, not covered, not left for a
    /// post opened from a bubble.
    private(set) var isActive = false
    /// The app went to the background: nothing plays until it is back.
    private var isInBackground = false
    /// The last offset sampled during a scroll, for the fling gate.
    private var lastSample: (offset: CGFloat, time: CFTimeInterval)?
    private var countdown: Task<Void, Never>?
    /// The bubble whose countdown runs.
    private weak var countingView: ThreadSharedPostView?
    /// Told when the bubbles should be measured again: the screen became the
    /// viewer's, the app came back.
    var onNeedsReconcile: (() -> Void)?
    #if DEBUG
    /// The candidates of the last reconcile, nearest first (tests, the trace).
    private(set) var debugCandidates: [PostID] = []
    #endif

    init(pool: VideoPlaybackController, host: UIView, allowsAutoplay: @escaping @MainActor () -> Bool) {
        self.pool = pool
        self.allowsAutoplay = allowsAutoplay
        playback = GridVideoPlaybackCoordinator(pool: pool, maxConcurrent: Self.concurrentPlayers + Self.pausedKept)
        viewportShare = ViewportShare(host: host)
        super.init()
        // At a glance (the app only inactive) the pool holds the clip where it is
        // (`VideoPlaybackController+Away`); the background takes the players back.
        pool.activity.follow(self) { [weak self] from, state in
            if state == .background {
                self?.didEnterBackground()
            } else if from == .background {
                self?.willEnterForeground()
            }
        }
    }

    // MARK: - When it plays

    /// The screen is (or is no longer) the viewer's. Inactive, the bubble
    /// gives its player back now; the post a bubble is opening keeps its own.
    func setActive(_ active: Bool) {
        isActive = active
        applyVisibility()
    }

    private func applyVisibility() {
        let visible = isActive && !isInBackground
        if !visible {
            liveGallery?.setGallerySheetsLive(false)
            liveGallery = nil
        }
        // A post opening from a bubble: its scope owns the surface's
        // visibility until the way back (`screenDidAppear`).
        guard !playback.isHandingOff else { return }
        playback.setSurfaceVisible(visible, keeping: playback.focusedID)
        if !visible { stopCountdown() }
    }

    private func didEnterBackground() {
        isInBackground = true
        applyVisibility()
    }

    private func willEnterForeground() {
        isInBackground = false
        applyVisibility()
        onNeedsReconcile?()
    }

    // MARK: - Which bubble plays

    /// The coordinator's candidates, nearest the middle first, one per post
    /// (a post shared twice plays in the nearer bubble). Pure.
    /// - The bubble nearest the middle with half its media on screen (the
    ///   grids' rule, `GridAutoplayRanking`) plays.
    /// - Every other bubble on screen that holds a player already
    ///   (`isLoaned`) keeps it, PAUSED, its last frame up: coming back to it
    ///   costs nothing and cuts nothing. One never played is not started
    ///   paused. Off the screen, a bubble is no candidate: its player goes.
    static func candidates(
        from bubbles: [Bubble], in viewport: CGRect, isLoaned: (Bubble) -> Bool = { _ in false }
    ) -> [GridVideoPlaybackCoordinator.Candidate] {
        let tiles = bubbles.map {
            GridAutoplayRanking.Tile(
                id: $0.postID, url: $0.url, cell: $0.view, mediaFrame: $0.mediaFrame, isPaused: false
            )
        }
        let playing = GridAutoplayRanking.candidates(from: tiles, in: viewport, reference: .verticalCentre)
            .min { $0.distanceFromCentre < $1.distanceFromCentre }
        var seen = Set<PostID>()
        if let playing { seen.insert(playing.id) }
        let paused = bubbles
            .filter { $0.mediaFrame.intersects(viewport) && isLoaned($0) }
            .sorted { abs($0.mediaFrame.midY - viewport.midY) < abs($1.mediaFrame.midY - viewport.midY) }
            .filter { seen.insert($0.postID).inserted }
            .map {
                GridVideoPlaybackCoordinator.Candidate(
                    id: $0.postID, url: $0.url, cell: $0.view,
                    // Always behind the playing one in the ranking.
                    distanceFromCentre: max(abs($0.mediaFrame.midY - viewport.midY),
                                            (playing?.distanceFromCentre ?? 0) + 1),
                    isPaused: true
                )
            }
        return (playing.map { [$0] } ?? []) + paused
    }

    /// The gallery that is the live media, if one is: the admitted gallery
    /// nearest the middle, when it is nearer than the video that would play
    /// (`playing`'s distance). Pure.
    static func liveGallery(
        _ galleries: [GalleryBubble], in viewport: CGRect, againstVideoAt playing: CGFloat?
    ) -> GalleryBubble? {
        let nearest = galleries
            .filter { GridPlaybackVisibility.autoplays($0.mediaFrame, in: viewport) }
            .map { ($0, GridAutoplayRanking.distance(of: $0.mediaFrame, in: viewport, from: .verticalCentre)) }
            .min { $0.1 < $1.1 }
        guard let nearest else { return nil }
        if let playing, playing <= nearest.1 { return nil }
        return nearest.0
    }

    /// Reconciles the bubble's player against `bubbles`, and the galleries'
    /// sheets against `galleries`, measured in the list, whose visible part
    /// is `viewport`. Cheap and idempotent: called as the conversation
    /// scrolls, as a cover lands, as the screen appears.
    func reconcile(
        _ bubbles: [Bubble], galleries: [GalleryBubble] = [], in viewport: CGRect, allowingStarts: Bool = true
    ) {
        var candidates = allowsAutoplay()
            ? Self.candidates(from: bubbles, in: viewport) { [playback] in playback.loanedCell($0.postID) === $0.view }
            : []
        // The one live place (#2820): a gallery nearer the middle takes it,
        // and the video that would have played holds its frame — or, never
        // played, stays a poster. During a fling a gallery not yet live waits.
        let gallery = allowsAutoplay() && isActive && !isInBackground
            ? Self.liveGallery(galleries, in: viewport, againstVideoAt: candidates.first { !$0.isPaused }?.distanceFromCentre)
            : nil
        let live = allowingStarts || gallery?.view === liveGallery ? gallery : nil
        if live != nil {
            candidates = candidates.compactMap { candidate in
                guard !candidate.isPaused else { return candidate }
                guard playback.loanedCell(candidate.id) === candidate.cell else { return nil }
                return .init(
                    id: candidate.id, url: candidate.url, cell: candidate.cell,
                    distanceFromCentre: candidate.distanceFromCentre, isPaused: true
                )
            }
        }
        if liveGallery !== live?.view { liveGallery?.setGallerySheetsLive(false) }
        liveGallery = live?.view
        live?.view.setGallerySheetsLive(true)
        #if DEBUG
        trace(candidates.map(\.id))
        #endif
        playback.update(candidates: candidates, allowingStarts: allowingStarts)
        let playing = candidates.first { !$0.isPaused && playback.loanedCell($0.id) === $0.cell }?.cell
            as? ThreadSharedPostView
        if countingView !== playing { countingView?.showRemaining(nil) }
        countingView = playing
        if playing == nil { stopCountdown() } else { startCountdown() }
    }

    /// Whether a scroll at `offset` may start a player: not during a fling
    /// (`GridAutoplayRanking.allowsStarts`), sampled from the offsets, as For
    /// You does — the pan reports nothing once the finger lifts.
    func allowsStarts(atOffset offset: CGFloat, scrolling: Bool, now: CFTimeInterval = CACurrentMediaTime()) -> Bool {
        guard scrolling else {
            lastSample = nil
            return true
        }
        defer { lastSample = (offset, now) }
        guard let last = lastSample else { return true }
        let speed = GridAutoplayRanking.sampledSpeed(from: last.offset, to: offset, over: now - last.time)
        return GridAutoplayRanking.allowsStarts(atVelocity: speed)
    }

    /// A bubble left the screen: its player goes back now, whatever the
    /// scroll is doing.
    func stop(_ view: ThreadSharedPostView) {
        playback.stop(cell: view)
        view.unloadGallerySheets()
        if liveGallery === view { liveGallery = nil }
    }

    // MARK: - The tap (#2721)

    /// A post opens from bubble `id`: it is claimed (`focus`) and kept out of
    /// the reconcile while the flight carries its player. No return player
    /// is parked: the post opens alone, so a close always comes home from it.
    func beginOpen(of id: PostID) {
        playback.focus(id)
        playback.beginHandoff(id, parkingReturn: false)
        stopCountdown()
    }

    /// The screen is on display again: it is the viewer's, and the scope of a
    /// post opened from a bubble, if one was, is over.
    ///
    /// ⚠️ ACTIVE FIRST, THEN THE SCOPE (#3205). Under a hero the screen's share
    /// of the display never moves, so nothing had said "active" yet: ended
    /// first, the scope applied the rule of a screen away and STOPPED the
    /// player the landing had handed the bubble 5 ms before. Its clip was
    /// opened again at the next line, and the cover stood in for it, 0.07 to
    /// 0.14 s, under a card whose own picture had gone with the player.
    func screenDidAppear() {
        isActive = true
        if playback.isHandingOff {
            playback.endHandoff()
            playback.focus(nil)
        }
        applyVisibility()
    }

    // MARK: - The countdown

    private func startCountdown() {
        guard countdown == nil else { return tick() }
        // On the main actor, and over once this goes away.
        countdown = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Self.countdownInterval))
                guard let self, !Task.isCancelled else { return }
                tick()
            }
        }
        tick()
    }

    private func stopCountdown() {
        countdown?.cancel()
        countdown = nil
    }

    /// The playing bubble's remaining time, once its clip really plays: the
    /// ▶ and the whole length until then. A loop starts the count again.
    private func tick() {
        guard let view = countingView else { return stopCountdown() }
        guard let surface = view.loadedVideoRenderView, pool.isAdvancing(in: surface),
              let duration = pool.durationSeconds(in: surface), duration > 0,
              let head = pool.playheadSeconds(in: surface)
        else { return view.showRemaining(nil) }
        view.showRemaining(duration - head)
    }

    #if DEBUG
    private func trace(_ ids: [PostID]) {
        guard ids != debugCandidates else { return }
        debugCandidates = ids
        guard LaunchArgument.chatBubbleAutoplayLog.isPassed() else { return }
        print("[chat-bubble-autoplay] active=\(isActive) background=\(isInBackground)"
              + " handoff=\(playback.isHandingOff) candidates=\(ids.map(\.rawValue))")
    }
    #endif
}

/// The live hooks a bubble's flight carries (#2742): the card takes off
/// PLAYING on the bubble's own surface, and the close hands it back, so the
/// playhead continues both ways — the tiles' one contract
/// (`GridVideoPlaybackCoordinator+TileHero`).
@MainActor
struct BubbleLiveMedia {
    let donate: () -> UIView?
    let adoptLanding: (UIView) -> Void
    let landingIsReady: () -> Bool

    init(autoplay: ConversationBubbleAutoplay, id: PostID, url: URL, bubble: @escaping () -> ThreadSharedPostView?) {
        donate = { [weak autoplay] in autoplay?.playback.tileFlightSurface(for: id, url: url, cell: bubble()) }
        adoptLanding = { [weak autoplay] view in
            guard let view = view as? VideoRenderView, let cell = bubble() else { return }
            // In a drawing hierarchy first, or the surface lands invisible.
            cell.setMediaConcealed(false)
            autoplay?.playback.adoptTileLanding(view, for: id, url: url, cell: cell)
        }
        landingIsReady = { [weak autoplay] in
            autoplay?.playback.isTileLandingReady(for: id, expectsVideo: true, cell: bubble(), hasThumbnail: true)
                ?? true
        }
    }
}
