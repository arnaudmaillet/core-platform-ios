#if DEBUG || LOAD_SUITE
import Foundation

extension VideoPlaybackController {
    /// What the pool holds alive (#3128, the load suite): its players by
    /// what keeps them, the frame loops that copy their pictures, the
    /// observers, and the notes kept by surface or by post. Back where it
    /// started, a session counts what it counted before.
    public var heldCounts: [String: Int] {
        let kept = returnPlaybacks.count + lookaheadPlaybacks.count + heroLeaseCount + (parked == nil ? 0 : 1)
        let bySurface = generation.count + playingScope.count + playingURL.count + pausedSurfaces.count
            + stilledSurfaces.count + stilledPlayers.count
        let byPlayer = pausedAnchors.count + soundBindings.count + audiblePlayers.count + looping.count
            + chased.count + seeking.count + settleWaiters.count + frameGenerators.count + loadingBoards.count
        return [
            "pool.active": activePlayers.count, "pool.idle": idlePlayers.count, "pool.kept": kept,
            "pool.surfaces": surfaces.count, "pool.bound": boundSurfaces.allObjects.count,
            "pool.renderers": renderers.count,
            "pool.loops": seamlessLoops.count + loopObservers.count + stallObservers.count,
            "pool.bySurface": bySurface, "pool.byPlayer": byPlayer, "pool.stills": returnStills.count,
            "pool.byPost": resumeTimes.count,
            "pool.tokens": returnStillTokens.count + returnParkTokens.count + lookaheadTokens.count,
        ]
    }
}
#endif
