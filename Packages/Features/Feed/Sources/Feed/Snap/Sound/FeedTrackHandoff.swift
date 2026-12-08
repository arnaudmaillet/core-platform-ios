import Foundation

/// A post's track handed between the map's heard face and the post's page
/// (#2793, the owner 2026-12-08): one playback, never started again.
///
/// A photo post's track played on the map by its own player
/// (`HeardTrackPlayback`) was stopped at the tap and started from 0 by the
/// page's (`SnapSoundPlayback`); back on the map, the same from 0 again.
/// Now the side letting go PARKS its player — still playing, where it is —
/// and the side taking over adopts it if it plays the same track
/// (`FeedSongPlayer.adopt`): at the tap the map parks and the page adopts; at
/// the dismiss the page parks and the map's heard face adopts.
///
/// A parked track nobody takes within `window` (the flight, with room) is
/// stopped: nothing plays on under a screen that did not ask for it.
@MainActor
enum FeedTrackHandoff {
    /// How long a parked track waits to be taken.
    static let window: TimeInterval = 2

    private static var parked: (url: URL, song: FeedSongPlayer, generation: Int)?
    private static var generation = 0

    /// Parks `song`, still playing, for the side taking over. A track parked
    /// before it, not taken, stops.
    static func park(_ song: FeedSongPlayer) {
        guard let url = song.playingURL else { return song.stop() }
        parked?.song.stop()
        generation += 1
        let mine = generation
        parked = (url, song, mine)
        DispatchQueue.main.asyncAfter(deadline: .now() + window) {
            guard let held = parked, held.generation == mine else { return }
            held.song.stop()
            parked = nil
        }
    }

    /// The parked track if it is `url`'s, taken: nobody else gets it.
    static func take(url: URL) -> FeedSongPlayer? {
        guard let held = parked, held.url == url else { return nil }
        parked = nil
        return held.song
    }

    /// Whether a track is parked for `url`. Tests.
    static func isParked(_ url: URL) -> Bool { parked?.url == url }

    /// Stops and forgets whatever is parked. Tests.
    static func reset() {
        parked?.song.stop()
        parked = nil
    }
}
