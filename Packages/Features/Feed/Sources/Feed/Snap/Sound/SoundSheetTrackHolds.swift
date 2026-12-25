import AVFoundation
import CoreModels
import MediaPlayback

/// Why the sound sheet's own track holds while it would play (#3173): a voice
/// speaks, or a take records. A set of reasons, as a clip's
/// (`SnapCellPlayback.Hold`): the track goes on when none is left, and only if
/// it played.
@MainActor
final class SoundSheetTrackHolds {
    enum Hold: Hashable {
        /// A voice speaks, or a take records.
        case voice
    }

    private var holds: Set<Hold> = []
    private var owesPlay = false
    private let focus: AudioFocus
    /// The track's fades, out before a hold and back in after it.
    let fader = FadingPause()
    private let isPlaying: @MainActor () -> Bool
    private let pause: @MainActor (_ fading: Bool) -> Void
    private let play: @MainActor () -> Void

    init(
        focus: AudioFocus, isPlaying: @escaping @MainActor () -> Bool,
        pause: @escaping @MainActor (_ fading: Bool) -> Void, play: @escaping @MainActor () -> Void
    ) {
        self.focus = focus
        self.isPlaying = isPlaying
        self.pause = pause
        self.play = play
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
    }

    /// The viewer plays the track: the voice gives way, a take does not.
    func mayStart() -> Bool {
        guard focus.takeForMedia() else { return false }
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
    func forget() { owesPlay = false }
}
