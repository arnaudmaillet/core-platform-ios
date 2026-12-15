import Foundation
import MediaPlayback

/// The map's heard clip handed back by its page (#2798, the owner
/// 2026-12-08: the sound stopped for ~600 ms each time a video post opened
/// from the map closed back onto it).
///
/// The open is continuous since #2793: the page joins the map's player. The
/// way back was three gaps: the page paused its clip as it left (one clock:
/// every surface on the player stopped), the map's face started again only
/// once the map had appeared, and then from silence, once its first frame was
/// decoded. Now the page leaving for good with the clip the map opened HANDS
/// it back: an offscreen carrier joins the player, plays it on and is heard
/// (`VideoPlaybackController.handAudible`); the map's heard face for that clip
/// takes the carrier over, heard where the clip is, at full level.
///
/// A carrier nobody takes within `window` (the map picks another post, or
/// none) is paused and silenced — what the page's leaving did before.
@MainActor
enum FeedClipHandoff {
    /// How long a handed-back clip waits for the map's face: the map appears
    /// in the same turn as the page leaves (~60 ms on the simulator).
    static let window: TimeInterval = 0.5

    /// The clip the map's heard face last opened into its page.
    private static var opened: URL?
    private static var parked: (url: URL, carrier: VideoRenderView, pool: VideoPlaybackController, generation: Int)?
    private static var generation = 0

    /// The map's heard clip `url` opened into its page: that page may hand it
    /// back when it closes.
    static func didOpen(_ url: URL) {
        opened = url
    }

    /// Whether the map's heard clip `url` is the one just opened: its page
    /// flies in live already (#2769), and no other arrival is added (#2926).
    static func isOpened(_ url: URL) -> Bool { opened == url }

    /// The page leaving for good with `view` heard: when `view` plays the
    /// clip the map opened, it is handed to a carrier, still playing and
    /// heard, for the map's face to take. False otherwise: the page silences
    /// it as usual.
    static func handBack(from view: VideoRenderView, pool: VideoPlaybackController) -> Bool {
        guard let url = opened, pool.isBound(url, in: view) else { return false }
        opened = nil
        drop()
        let carrier = VideoRenderView()
        #if DEBUG
        carrier.debugLabel = "clip-handback"
        #endif
        guard pool.handAudible(from: view, to: carrier) else { return false }
        generation += 1
        let mine = generation
        parked = (url, carrier, pool, mine)
        DispatchQueue.main.asyncAfter(deadline: .now() + window) {
            guard parked?.generation == mine else { return }
            drop()
        }
        return true
    }

    /// The carrier of `url`'s clip, taken: the taker is heard through it until
    /// its own surface joins the player, then detaches it. Nil when another
    /// clip, or none, is handed back.
    static func take(url: URL) -> VideoRenderView? {
        guard let held = parked, held.url == url else { return nil }
        parked = nil
        return held.carrier
    }

    /// The map's face plays something else: the open is forgotten and a
    /// handed-back clip stops now.
    static func forget() {
        opened = nil
        drop()
    }

    /// The carrier nobody took: silenced and paused, as the page's leaving
    /// left it before.
    private static func drop() {
        guard let held = parked else { return }
        parked = nil
        if held.pool.currentAudibleSurface === held.carrier { held.pool.setAudibleSurface(nil) }
        held.pool.setPaused(true, in: held.carrier)
        held.pool.detachSurface(held.carrier, reason: "clip handback dropped")
    }

    #if DEBUG
    /// Whether a clip waits to be taken. Tests.
    static var isParked: Bool { parked != nil }

    /// Forgets everything, a parked clip dropped. Tests.
    static func reset() {
        opened = nil
        drop()
    }
    #endif
}
