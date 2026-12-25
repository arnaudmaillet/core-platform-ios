import AVFoundation

/// Pauses and plays one player with its sound taken out first and brought back
/// after (#3173): what a song and the sound sheet's track do when a voice takes
/// the floor. A clip does the same through its pool (`hold(_:)`, `resume(_:)`),
/// whose players change hands.
@MainActor
public final class FadingPause {
    /// 1, but while the sound goes out before a pause and comes back in after.
    private let fade = SoundFade(level: 1)
    private weak var player: AVPlayer?
    /// On its way to a pause: paused, to whoever asks.
    public private(set) var isGoingOut = false
    /// The level the owner wants, 0…1; the fade rides under it.
    public var level: Float = 1 {
        didSet { apply() }
    }

    public init() {}

    /// Plays `player`, from silence when `fading` and it stood paused.
    public func play(_ player: AVPlayer?, fading: Bool) {
        settle()
        self.player = player
        let comesIn = fading && player?.rate == 0
        if comesIn { fade.fade(to: 0, over: 0) { [weak self] _ in self?.apply() } }
        apply()
        player?.play()
        guard comesIn else { return }
        fade.fade(to: 1, over: VideoPlaybackController.soundIn) { [weak self] _ in self?.apply() }
    }

    /// Pauses `player`, its sound out first when `fading` and it plays.
    public func pause(_ player: AVPlayer?, fading: Bool) {
        if isGoingOut, fading { return }
        settle()
        guard fading, let player, player.rate > 0 else { return player?.pause() ?? () }
        self.player = player
        isGoingOut = true
        fade.fade(to: 0, over: VideoPlaybackController.soundOut, apply: { [weak self] _ in self?.apply() }) { [weak self] in
            guard let self else { return }
            isGoingOut = false
            self.player?.pause()
            fade.fade(to: 1, over: 0) { [weak self] _ in self?.apply() }
        }
    }

    /// Lands a pause under way now: whatever comes next starts from it.
    public func settle() {
        fade.finish()
        if fade.level != 1 { fade.fade(to: 1, over: 0) { _ in } }
    }

    private func apply() { player?.volume = level * fade.level }
}
