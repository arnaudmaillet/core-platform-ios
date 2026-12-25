import AVFoundation
import MediaPlayback

/// Plays the sound of a page that is NOT a clip — a photograph, a collection
/// of them, a text post — while that page owns the screen.
///
/// A clip carries its sound in its own player, which the playback controller
/// makes audible (`setAudibleSurface`). A photograph has no player to hear,
/// so the feed keeps this one, looping the sound the page is set to, under
/// the same rules: the page that owns the screen, the session's mute, and
/// nothing while the screen is covered or in the background.
///
/// Under the app's `.ambient` session, like the clips: a feed that starts
/// playing on its own respects the ring switch.
///
/// A song over HTTP(S) reads through the device's byte cache, as the clips
/// do (#895): `items` is the playback pool's `soundItem(for:)` in the app, so
/// a song heard on one page and again on the next is fetched once, and plays
/// with the network gone once it has been heard.
@MainActor
final class FeedSongPlayer {
    private var player: AVQueuePlayer?
    private(set) var playingURL: URL?
    /// The track loops with no hole and no click at its seam (#3009).
    private var loop: SeamlessLoop?
    private let items: @MainActor (URL) -> AVPlayerItem
    /// Its sound goes out before a hold and comes back in after one (#3173).
    private let fader = FadingPause()

    /// - Parameter items: the item for a song's URL. Without a pool, the URL
    ///   opened directly.
    init(items: @escaping @MainActor (URL) -> AVPlayerItem = { AVPlayerItem(url: $0) }) {
        self.items = items
    }

    /// Songs through `playback`'s byte cache (`soundItem(for:)`), or opened
    /// directly without a pool.
    convenience init(playback: VideoPlaybackController?) {
        self.init(items: { url in playback?.soundItem(for: url) ?? AVPlayerItem(url: url) })
    }

    /// Plays `url` from its start, or resumes it where it paused when it is
    /// the one already loaded. Nil pauses — the position is kept, so a sheet
    /// that covered the page gives it back mid-song. `fading`: its sound goes
    /// out before the pause, or comes back in (a voice that takes the floor and
    /// lets it go).
    func play(_ url: URL?, fading: Bool = false) {
        guard let url else { return fader.pause(player, fading: fading) }
        fader.settle()
        if url != playingURL {
            loop?.invalidate()
            let item = items(url)
            let player = self.player ?? AVQueuePlayer()
            player.replaceCurrentItem(with: item)
            loop = SeamlessLoop(player: player, item: item)
            self.player = player
            playingURL = url
        }
        fader.play(player, fading: fading)
    }

    /// Drops the song — the page it belonged to is gone.
    func stop() {
        fader.settle()
        player?.pause()
        loop?.invalidate()
        loop = nil
        player?.removeAllItems()
        playingURL = nil
    }

    var isPlaying: Bool { !fader.isGoingOut && (player?.rate ?? 0) > 0 }

    /// The song's level, 0…1 (#1914): its screen's share of the viewport.
    var volume: Float = 1 {
        didSet { fader.level = volume }
    }

    /// The song's item, for the tests.
    var currentItem: AVPlayerItem? { player?.currentItem }

    /// Takes `other`'s player as it is — its item, its position, playing or
    /// not (#2793): the track carries on, one playback, no new item from 0.
    /// `other` is left empty. At this player's own level.
    func adopt(_ other: FeedSongPlayer) {
        guard other !== self, let taken = other.player else { return }
        stop()
        other.fader.settle()
        player = taken
        playingURL = other.playingURL
        loop = other.loop
        other.player = nil
        other.playingURL = nil
        other.loop = nil
        taken.volume = volume
    }

    /// The player itself, to tell one playback from a new one. Tests.
    var debugPlayer: AVPlayer? { player }
}
