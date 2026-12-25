import AVFoundation
import CoreModels

/// The player of a message's video, full screen (#3173). The person opened it:
/// a voice message speaking pauses and keeps its place, and the video holds
/// while something else a person starts speaks. Never over a take: it opens
/// paused then.
///
/// An `AVPlayer` of its own rather than a subclass of the system's player
/// screen, which does not support one; it lives as long as that screen.
@MainActor
final class ThreadVideoPlayer: AVPlayer {
    private var focus: AudioFocus = .shared
    private var owesPlay = false

    convenience init(url: URL, focus: AudioFocus = .shared) {
        self.init(playerItem: AVPlayerItem(url: url))
        self.focus = focus
        focus.follow(self) { [weak self] cue in
            guard let self else { return }
            switch cue {
            case .yield: hold()
            case .resume: goOn()
            case .stay: owesPlay = false
            }
        }
    }

    /// Plays from the person's own opening of the video.
    func open() {
        guard focus.takeForMedia() else { return }
        play()
    }

    private func hold() {
        guard rate > 0 else { return }
        owesPlay = true
        pause()
    }

    private func goOn() {
        guard owesPlay else { return }
        owesPlay = false
        play()
    }
}
