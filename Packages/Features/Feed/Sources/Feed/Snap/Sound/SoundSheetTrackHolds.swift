import AVFoundation
import CoreModels
import MediaPlayback

/// Why the sound sheet's own track holds while it would play: a voice speaks or
/// a take records (#3173), the app is not active (#3175). A set of reasons, as a clip's
/// (`SnapCellPlayback.Hold`): the track goes on when none is left, and only if
/// it played.
@MainActor
final class SoundSheetTrackHolds {
    enum Hold: Hashable {
        /// A voice speaks, or a take records.
        case voice
        /// The app is not active: a glance at the switcher, Control Centre.
        case away
    }

    private var holds: Set<Hold> = []
    private var owesPlay = false
    private let focus: AudioFocus
    /// The track's fades, out before a hold and back in after it.
    let fader = FadingPause()
    private let isPlaying: @MainActor () -> Bool
    private let pause: @MainActor (_ fading: Bool) -> Void
    private let play: @MainActor () -> Void
    /// The track gives the sound back to the post.
    private let letGo: @MainActor () -> Void

    init(
        focus: AudioFocus, activity: AppActivity, isPlaying: @escaping @MainActor () -> Bool,
        pause: @escaping @MainActor (_ fading: Bool) -> Void, play: @escaping @MainActor () -> Void,
        letGo: @escaping @MainActor () -> Void
    ) {
        self.focus = focus
        self.isPlaying = isPlaying
        self.pause = pause
        self.play = play
        self.letGo = letGo
        focus.follow(self) { [weak self] cue in
            guard let self else { return }
            switch cue {
            case .yield(let atOnce):
                hold(.voice, fading: !atOnce)
                if owesPlay { self.focus.goesQuiet(in: VideoPlaybackController.soundOut) }
            case .resume: release(.voice)
            case .stay:
                owesPlay = false
                release(.voice)
            }
        }
        activity.follow(self) { [weak self] from, state in
            guard let self else { return }
            switch state {
            case .inactive: if from == .active { hold(.away) }
            // Stopped where it is, and the post behind has its sound back: it
            // plays on the return, the track on a tap.
            case .background: if owesPlay { self.letGo() }
            case .active: release(.away)
            }
        }
    }

    /// The viewer plays the track: the voice gives way, a take does not. It keeps
    /// the sound from then on, paused too, until the post is played again: two
    /// tracks, never together (the owner, 2026-10-31).
    func mayStart() -> Bool {
        guard focus.takeForMedia(by: self, yield: { [weak self] in self?.letGo() }) else { return false }
        owesPlay = false
        return true
    }

    func hold(_ reason: Hold, fading: Bool = true) {
        holds.insert(reason)
        guard isPlaying() else { return }
        owesPlay = true
        pause(fading)
    }

    func release(_ reason: Hold) {
        guard holds.remove(reason) != nil, holds.isEmpty, owesPlay else { return }
        owesPlay = false
        play()
    }

    /// The track gives the sound back to the post, or goes with its sheet.
    func forget() {
        owesPlay = false
        focus.leavesMedia(self)
    }
}
