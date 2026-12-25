import AVFoundation
import CoreModels

/// What the pool keeps for a clip on its way to a hold (#3173).
@MainActor
final class ClipHolding {
    /// The heard clip's own level under its screen's (`audibleVolume`): 1, but
    /// while it goes out before a hold and comes back in after one.
    let fade = SoundFade(level: 1)
    /// The surface whose clip is fading out, to be paused at the end of it.
    weak var goingOut: VideoRenderView?
}

/// A clip that yields to a voice (#3173): the sound out, then paused on its
/// last frame; and back in where it was. To whoever asks, it is paused from
/// the moment it holds.
extension VideoPlaybackController {
    /// How long a clip's sound takes to go out before it holds — short enough
    /// to be immediate, long enough not to click.
    public static let soundOut: TimeInterval = 0.1
    /// How long it takes to come back in.
    public static let soundIn: TimeInterval = 0.3

    /// The heard clip's level now.
    var heardLevel: Float { audibleVolume * holding.fade.level }

    /// Pauses the clip in `view`, its sound faded out first when it is heard.
    /// Returns whether there was a player.
    @discardableResult
    public func hold(_ view: VideoRenderView) -> Bool {
        guard let player = watchedPlayer(in: view) else { return false }
        guard fades(player), player.rate > 0 else { return setPaused(true, in: view) }
        guard holding.goingOut !== view else { return true }
        holding.goingOut = view
        holding.fade.fade(to: 0, over: Self.soundOut, apply: { [weak self] _ in self?.applyHeardLevel() }) { [weak self] in
            self?.landHold()
        }
        return true
    }

    /// Plays the clip in `view` from where it held, its sound faded in when it
    /// is heard. Returns whether there was a player.
    @discardableResult
    public func resume(_ view: VideoRenderView) -> Bool {
        guard let player = watchedPlayer(in: view), fades(player) else { return setPaused(false, in: view) }
        finishHold(of: view)
        holding.fade.fade(to: 0, over: 0) { [weak self] _ in self?.applyHeardLevel() }
        setPaused(false, in: view)
        holding.fade.fade(to: 1, over: Self.soundIn) { [weak self] _ in self?.applyHeardLevel() }
        return true
    }

    /// Whether `player`'s sound is this pool's to fade: heard, and not at a hero
    /// flight's level (#2926).
    private func fades(_ player: AVPlayer) -> Bool {
        player === surfaceHeardPlayer && !player.isMuted && !heroLeases.governsSound(of: player)
    }

    /// Whether the clip in `view` is on its way to a hold: paused, to its owner.
    func isGoingOut(_ view: VideoRenderView) -> Bool { holding.goingOut === view }

    /// Lands now the hold `view`'s clip is on its way to, if it is: whatever it
    /// is asked next starts from a paused clip.
    func finishHold(of view: VideoRenderView) {
        if isGoingOut(view) { holding.fade.finish() }
    }

    private func landHold() {
        let view = holding.goingOut
        holding.goingOut = nil
        if let view { setPaused(true, in: view) }
        // Silent by its pause: the level is whole again for whoever is heard next.
        holding.fade.fade(to: 1, over: 0) { [weak self] _ in self?.applyHeardLevel() }
    }

    private func applyHeardLevel() {
        guard !heroLeases.governsSound(of: surfaceHeardPlayer) else { return }
        surfaceHeardPlayer?.volume = heardLevel
    }

    /// ⚠️ A VOICE LEAVES ITS SESSION BEHIND (#3173): `.playback`, spoken audio,
    /// which plays through the silent switch. Put back as soon as the floor is
    /// free, while every clip still holds — a category changed under a playing
    /// one cuts its sound (#2185). Told `first`, before any screen resumes; the
    /// editor's own pool, made later, after the app's: it has the last word
    /// while the author listens to their song.
    func followFloor() {
        feedSound.focus.follow(self, first: true) { [weak self] cue in
            switch cue {
            case .yield: break
            case .resume, .stay: self?.settleAudioSession()
            }
        }
    }
}
