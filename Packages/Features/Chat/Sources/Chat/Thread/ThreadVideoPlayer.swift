import AVKit
import CoreModels

/// The player of a message's video, full screen (#3173). The person opened it:
/// a voice message speaking pauses and keeps its place, and the video holds
/// while something else a person starts speaks. Never over a take: it opens
/// paused then. It holds while the app is not active too (#3175), unless its
/// floating window is up.
///
/// An `AVPlayer` of its own rather than a subclass of the system's player
/// screen, which does not support one; it lives as long as that screen.
@MainActor
final class ThreadVideoPlayer: AVPlayer {
    /// Why it holds; it goes on when none is left, and only if it played.
    private enum Hold { case voice, away }

    private var focus: AudioFocus = .shared
    private var holds: Set<Hold> = []
    private var owesPlay = false
    private var isFloating = false

    convenience init(url: URL, focus: AudioFocus = .shared, activity: AppActivity = .shared) {
        self.init(playerItem: AVPlayerItem(url: url))
        self.focus = focus
        focus.follow(self) { [weak self] cue in
            guard let self else { return }
            switch cue {
            case .yield: hold(.voice)
            case .resume: release(.voice)
            case .stay:
                owesPlay = false
                release(.voice)
            }
        }
        activity.follow(self) { [weak self] _, state in
            guard let self else { return }
            if state == .active { release(.away) } else if !isFloating { hold(.away) }
        }
    }

    /// Plays from the person's own opening of the video.
    func open() {
        guard focus.takeForMedia() else { return }
        play()
    }

    private func hold(_ reason: Hold) {
        holds.insert(reason)
        guard rate > 0 else { return }
        owesPlay = true
        pause()
    }

    private func release(_ reason: Hold) {
        guard holds.remove(reason) != nil, holds.isEmpty, owesPlay else { return }
        owesPlay = false
        play()
    }
}

extension ThreadVideoPlayer: @preconcurrency AVPlayerViewControllerDelegate {
    func playerViewControllerWillStartPictureInPicture(_ playerViewController: AVPlayerViewController) {
        isFloating = true
    }

    func playerViewControllerDidStopPictureInPicture(_ playerViewController: AVPlayerViewController) {
        isFloating = false
    }
}
