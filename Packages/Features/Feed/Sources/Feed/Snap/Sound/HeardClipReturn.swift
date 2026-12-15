import CoreModels
import FeedInterface
import Foundation
import LaunchArguments
import MediaPlayback
import QuartzCore
import UIKit

/// The map's heard clip, kept for its face while the post it opened is read
/// (#2926, `-map-mvp`): the close comes home to that face, and fades from the
/// page's moving picture into the face's — on this very player.
///
/// - **Reading on.** The reader leaves the opened post: the player is PARKED
///   — paused on its frame, silent, its loan kept on the warm's surface, so
///   the pool never takes it back. Paging back, the page joins it again.
/// - **Let go meanwhile.** A memory warning, or a park longer than
///   `parkCeiling`, gives the player back to the pool; a close then starts it
///   again from where it was (`beginArrival`'s fallback).
/// - **The close.** `beginArrival` hands the card the face's live picture
///   (`HeroLiveArrival`, the flight's leases), `crossArrival` crosses the two
///   sounds on the picture's curve, and the landing's `land` gives the face
///   the playback — heard, playing, its frames on their way.
///
/// The close from the opened post itself is not this object's: the page's
/// own player carries home (#2805), and `release` lets this one go as an
/// opened warm always did.
@MainActor
final class HeardClipReturn: FeedHeardReturn {
    private let warm: FlightPlaybackWarm
    private let pool: VideoPlaybackController
    private let url: URL
    private let scope: String
    private let rules: HeardSoundRules
    private let fader: HeardSoundFade
    private var arrival: HeroLiveArrival?
    private var isParked = false
    private var isDone = false
    /// The player went back to the pool while parked: a close starts it again.
    private(set) var playerWasReleased = false
    private var parkWatch: Task<Void, Never>?
    private let memoryWarning = NotificationTokens()

    /// The longest a parked player is kept: past it, a close starts it again.
    static let parkCeiling: TimeInterval = 300

    init(
        warm: FlightPlaybackWarm, pool: VideoPlaybackController, url: URL, scope: String,
        rules: HeardSoundRules, fader: HeardSoundFade
    ) {
        self.warm = warm
        self.pool = pool
        self.url = url
        self.scope = scope
        self.rules = rules
        self.fader = fader
        memoryWarning.add(NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.letPlayerGoWhileParked(reason: "memory warning") }
        })
    }

    func readerShowsOpenedPost(_ shows: Bool) {
        guard !isDone, arrival == nil else { return }
        shows ? unpark() : park()
    }

    private func park() {
        guard !isParked else { return }
        isParked = true
        // Silent: the page that left was heard through it.
        if pool.currentAudibleSurface === warm.surface { pool.setAudibleSurface(nil) }
        pool.setPaused(true, in: warm.surface)
        trace("PARKED")
        parkWatch?.cancel()
        parkWatch = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.parkCeiling * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.letPlayerGoWhileParked(reason: "parked too long")
        }
    }

    private func unpark() {
        guard isParked else { return }
        isParked = false
        parkWatch?.cancel()
        trace("REJOINED")
        guard !playerWasReleased else {
            // Its player went back to the pool: the warm's surface joins the
            // one the page plays now.
            playerWasReleased = false
            let pool = pool, url = url, scope = scope, surface = warm.surface
            Task { await pool.play(url, in: surface, peakBitRate: MediaPlaybackPolicy.peakBitRate, scope: scope) }
            return
        }
        // The page joins it and plays it; this surface takes its own pause back.
        pool.setPaused(false, in: warm.surface)
    }

    private func letPlayerGoWhileParked(reason: String) {
        guard !isDone, isParked, arrival == nil, !playerWasReleased else { return }
        playerWasReleased = true
        pool.stop(warm.surface)
        trace("player LET GO (\(reason))")
    }

    func beginArrival() -> UIView? {
        guard !isDone, arrival == nil else { return nil }
        parkWatch?.cancel()
        let wasParked = isParked
        isParked = false
        if wasParked, !playerWasReleased { pool.setPaused(false, in: warm.surface) }
        playerWasReleased = false
        let rules = rules
        guard let arrival = HeroLiveArrival.make(
            pool: pool, url: url, scope: scope, owner: warm.surface, isHeard: { _ in rules.mayTakeSound }
        ) else {
            trace("arrival REFUSED: no lease")
            if wasParked { park() }
            return nil
        }
        self.arrival = arrival
        return arrival.view
    }

    func crossArrival(_ share: CGFloat) {
        arrival?.cross(share)
    }

    func abandonArrival() {
        guard let arrival else { return }
        self.arrival = nil
        arrival.end(landed: false)
        park()
    }

    func land() -> (any FeedHeardPlayback)? {
        guard !isDone, let arrival else { return nil }
        isDone = true
        self.arrival = nil
        parkWatch?.cancel()
        // Heard at full level from here, then the flight's hold ends — the
        // player is the audible surface's by then, so its lease hands it on
        // unmuted (`endHeroLease`).
        let playback = HeardClipPlayback.adopting(warm, pool: pool, url: url, scope: scope, rules: rules, fader: fader)
        arrival.end(landed: true)
        trace("LANDED: the face adopts the player (items created so far: \(pool.itemCreations))")
        return playback
    }

    func release() {
        guard !isDone else { return }
        isDone = true
        parkWatch?.cancel()
        arrival?.end(landed: false)
        arrival = nil
        // As an opened warm always let go: once nobody else is on it.
        guard !playerWasReleased else { return }
        warm.end(opened: true)
    }

    #if DEBUG
    var debugIsParked: Bool { isParked }
    var debugArrival: HeroLiveArrival? { arrival }
    #endif

    private func trace(_ message: @autoclosure () -> String) {
        #if DEBUG
        guard LaunchArgument.zoomLiveLog.isPassed() else { return }
        print(String(format: "[zoom-live] %.3f heard return %@", CACurrentMediaTime(), message()))
        #endif
    }
}
