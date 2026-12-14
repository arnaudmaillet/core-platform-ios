import Foundation
import LaunchArguments
import MediaCore
import MediaPlayback
import QuartzCore
import UIKit

/// A hero flight's live arrival, the feed's side (#2926): the player the end
/// a flight lands on will show, joined to a surface the card carries
/// (`ZoomArrivalLiveMediaProviding`), held for the flight, and the two ends'
/// sounds crossed on the picture's curve. ONE object for both legs:
///
/// * a close from the map's reader lands on the face it was opened from,
///   whose player was kept aside while the viewer read on (`HeardClipReturn`);
/// * an open from any other map face lands on the post's page, whose player
///   the touch-down started (#646) — or this starts it at the tap.
///
/// ## The leases
///
/// The arrival's player is leased (`VideoPlaybackController.leaseHeroPlayer`)
/// so nothing reclaims it mid-flight, and so is the sound of the screen being
/// left (`leaseDepartingSound`): the pool hears ONE surface at a time, and a
/// cross-fade needs two players heard at once, each at the flight's level.
/// No slot for the arrival: no live arrival, the still stays. Both leases end
/// with the flight (`end`), and each player goes back to its owner.
///
/// ## Never a black frame
///
/// The surface fades in on its FIRST frame (`fadeInOnFirstFrame`), so until
/// the player has one the card's still is what shows.
@MainActor
final class HeroLiveArrival {
    /// The surface the card carries.
    let view = VideoRenderView()
    private let pool: VideoPlaybackController
    private let isHeard: @MainActor (VideoRenderView) -> Bool
    /// Whether the end being left is to be heard (the map's mute, #2929).
    private let departureIsHeard: @MainActor () -> Bool
    private var arrivalLease: HeroPlayerLease?
    private var departureLease: HeroPlayerLease?
    /// A surface this started the player on, when nobody had one: stopped at
    /// the end — the player then lives on with whoever joined it.
    private var starter: VideoRenderView?
    private var hasEnded = false
    #if DEBUG
    private var loggedFirstFrame = false
    #endif

    /// How long the first frame takes to come up over the still.
    static let fadeIn: TimeInterval = 0.2

    /// The arrival for the clip `url` of the post `scope`, drawn from
    /// `owner`'s player — or the pool's for that clip — or started now when
    /// there is none (on `owner`, which then keeps it, or on a surface of its
    /// own). Nil when no lease is free: the flight keeps its still.
    /// `departureIsHeard`: whether the end being left is heard at all — the
    /// map's heard post under the viewer's mute is not (#2929); a page is.
    /// `isHeard`: whether the arrival end is to be heard at all, asked of
    /// the surface every frame.
    static func make(
        pool: VideoPlaybackController, url: URL, scope: String, owner: VideoRenderView?,
        isHeard: @escaping @MainActor (VideoRenderView) -> Bool,
        departureIsHeard: @escaping @MainActor () -> Bool = { true }
    ) -> HeroLiveArrival? {
        let arrival = HeroLiveArrival(pool: pool, isHeard: isHeard, departureIsHeard: departureIsHeard)
        let joined = owner.map { pool.hasPlayer(in: $0) && pool.attachSurface(arrival.view, alongsideSurface: $0) }
            ?? pool.attachSurface(arrival.view, to: url, scope: scope)
        if joined {
            guard arrival.takeLeases() else {
                pool.detachSurface(arrival.view, reason: "hero arrival refused")
                return nil
            }
            return arrival
        }
        guard pool.heroLeaseCount < VideoPlaybackController.heroLeaseLimit else { return nil }
        arrival.start(url: url, scope: scope, on: owner)
        return arrival
    }

    private init(
        pool: VideoPlaybackController, isHeard: @escaping @MainActor (VideoRenderView) -> Bool,
        departureIsHeard: @escaping @MainActor () -> Bool
    ) {
        self.pool = pool
        self.isHeard = isHeard
        self.departureIsHeard = departureIsHeard
        #if DEBUG
        view.debugLabel = "hero-arrival"
        #endif
        view.videoGravity = .resizeAspectFill
        view.isUserInteractionEnabled = false
        view.clipsToBounds = true
        // Transparent until its first frame: the still under it shows.
        view.alpha = 0
    }

    /// The fallback: no player yet. Started now, and joined once it is up.
    private func start(url: URL, scope: String, on owner: VideoRenderView?) {
        let surface = owner ?? VideoRenderView()
        if owner == nil {
            #if DEBUG
            surface.debugLabel = "hero-arrival-start"
            #endif
            starter = surface
        }
        trace("STARTED (no player to join)")
        let pool = pool
        Task { [weak self] in
            await pool.play(url, in: surface, peakBitRate: MediaPlaybackPolicy.peakBitRate, scope: scope)
            guard let self, !self.hasEnded, pool.attachSurface(self.view, alongsideSurface: surface) else { return }
            if !self.takeLeases() { pool.detachSurface(self.view, reason: "hero arrival refused") }
        }
    }

    /// The arrival's player, then the departing sound. False: no slot.
    private func takeLeases() -> Bool {
        guard let lease = pool.leaseHeroPlayer(drawnBy: view) else { return false }
        arrivalLease = lease
        departureLease = pool.leaseDepartingSound(besides: view)
        view.fadeInOnFirstFrame(over: Self.fadeIn)
        cross(0)
        trace("leased: arrival + \(departureLease == nil ? "no departing sound" : "departing sound")")
        return true
    }

    /// The picture has crossed `share` (0…1) to the arrival: the arrival's
    /// sound comes up on it, the departure's goes down.
    func cross(_ share: CGFloat) {
        guard !hasEnded else { return }
        let level = Float(min(max(share, 0), 1))
        // The map's mute (#2929) holds through the flight on the map's end
        // only: an opened post is heard.
        if let arrivalLease { pool.setHeroLeaseVolume(isHeard(view) ? level : 0, for: arrivalLease) }
        if let departureLease { pool.setHeroLeaseVolume(departureIsHeard() ? 1 - level : 0, for: departureLease) }
        #if DEBUG
        if !loggedFirstFrame, view.isReadyForDisplay {
            loggedFirstFrame = true
            trace(String(format: "FIRST FRAME at share=%.2f", share))
        }
        #endif
    }

    /// The flight is over. Both leases end; a player this started lives on
    /// with whoever joined it. The surface leaves the pool now when the
    /// flight was abandoned, or once the card holding it has gone after a
    /// landing — the landing's card stays over the arrival until it draws.
    func end(landed: Bool) {
        guard !hasEnded else { return }
        hasEnded = true
        if let departureLease { pool.endHeroLease(departureLease) }
        if let arrivalLease { pool.endHeroLease(arrivalLease) }
        departureLease = nil
        arrivalLease = nil
        if let starter { pool.stop(starter) }
        starter = nil
        trace(landed ? "ENDED landed" : "ENDED abandoned")
        guard landed else { return pool.detachSurface(view, reason: "hero arrival abandoned") }
        detachOnceOffScreen()
    }

    /// Lets the surface go once it is out of the window — or never, if the
    /// landing adopted it into a page (it holds a loan then, and
    /// `detachSurface` leaves an owner alone).
    private func detachOnceOffScreen() {
        let view = view, pool = pool
        Task {
            for _ in 0..<Self.offScreenPolls {
                if view.window == nil {
                    pool.detachSurface(view, reason: "hero arrival landed")
                    return
                }
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
        }
    }

    /// 3 s at 50 ms: a landing's card is held a few frames, never seconds.
    private static let offScreenPolls = 60

    #if DEBUG
    var debugHoldsLease: Bool { arrivalLease != nil }
    var debugHoldsDepartingSound: Bool { departureLease != nil }
    #endif

    private func trace(_ message: @autoclosure () -> String) {
        #if DEBUG
        guard LaunchArgument.zoomLiveLog.isPassed() else { return }
        print(String(format: "[zoom-live] %.3f hero arrival %@", CACurrentMediaTime(), message()))
        #endif
    }
}
