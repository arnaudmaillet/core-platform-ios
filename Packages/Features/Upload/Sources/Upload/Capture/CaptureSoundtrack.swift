import AVFoundation
import DesignSystem
import MediaPlayback
import UIKit

/// What filming to a sound asks of the camera (#3113).
@MainActor
protocol CaptureSoundtrackHost: UIViewController {
    var take: CaptureTake { get }
    var isRecording: Bool { get }
    /// Says something over the camera, for a few seconds.
    func say(_ text: String, failure: Bool)
}

extension CaptureViewController: CaptureSoundtrackHost {}

/// "Use this sound" in the camera (#3113): the sound plays while a clip records,
/// stops between two, and goes on from where the film stops.
///
/// - **The start is the author's.** The pill at the top opens the sound's
///   waveform (`CaptureSoundStartViewController`). Once a clip is filmed the start
///   is settled: moving it would put every clip out of step.
/// - **The microphone never records the sound.** With earphones it cannot hear it;
///   on the speaker, iOS takes it out of the microphone on the phones that can.
///   On the others the clip is filmed without the voice, and the author is told
///   how to have it. A voice under the sound it was spoken over, twice, cannot be
///   mended afterwards.
/// - **What is heard is not what is posted.** The clips hold the voice alone; the
///   sound is laid under the film in the editor, once, from the same start.
@MainActor
final class CaptureSoundtrack {
    /// The sound as the editor will lay it, its start included.
    private(set) var song: VideoSoundtrack
    /// The author chose another start: the draft keeps it (#3106).
    var onStartChange: ((Double) -> Void)?
    private let player: any CaptureSoundPlaying
    private let session: any CaptureSoundSession
    private weak var host: (any CaptureSoundtrackHost)?
    private var isOpen = false
    /// From the shutter to its release, not to the file's end: a clip can open
    /// after it was stopped.
    private var isFilming = false
    private var saidVoiceIsLeftOut = false

    static let voiceLeftOut = "Use headphones to record your voice with a sound"
    static let startIsSettled = "Undo your clips to change where the sound starts"

    init(
        song: VideoSoundtrack, player: (any CaptureSoundPlaying)? = nil, session: (any CaptureSoundSession)? = nil
    ) {
        self.song = song
        self.player = player ?? CaptureSoundPlayer(file: song.fileURL)
        self.session = session ?? SystemCaptureSoundSession()
    }

    /// The pill at the top of the camera: the sound's name; a tap chooses where
    /// it starts.
    func makePill(on host: any CaptureSoundtrackHost) -> UIView {
        self.host = host
        let pill = SoundPillView(title: song.title)
        // It stands bare over the camera's picture: white, whatever the app wears.
        pill.overrideUserInterfaceStyle = .dark
        pill.accessibilityLabel = "Sound: \(song.title)"
        pill.accessibilityHint = "Chooses where it starts"
        pill.onTap = { [weak self] in self?.chooseStart() }
        return pill
    }

    // MARK: - With the camera

    /// The camera is about to run. Answers once the audio session is ours, which
    /// must come first: the capture session then records through it as it is.
    /// False when the camera was left meanwhile, and must not start.
    func open(_ source: any CaptureSource) async -> Bool {
        isOpen = true
        source.filmsToSound = true
        source.onRecordingOpened = { [weak self] host in self?.clipOpened(atHost: host.seconds) }
        await session.take()
        guard isOpen else { return false }
        player.prepare(at: song.startSeconds + filmed)
        return true
    }

    /// The camera is left: for the editor, the library, or for good.
    func close() {
        guard isOpen else { return }
        isOpen = false
        player.stop()
        session.release()
    }

    /// A clip is about to record: whether the voice goes with it, read now, since
    /// earphones come and go.
    func willRecord(with source: any CaptureSource) {
        isFilming = true
        let leavesVoiceOut = session.recordsTheSoundToo
        source.recordsVoice = !leavesVoiceOut
        guard leavesVoiceOut, !saidVoiceIsLeftOut else { return }
        saidVoiceIsLeftOut = true
        host?.say(Self.voiceLeftOut, failure: false)
    }

    /// The clip's first picture was taken at `opened`. Late when the clip was
    /// already stopped: a slip has no sound.
    func clipOpened(atHost opened: Double, now: Double = CMClockGetTime(CMClockGetHostTimeClock()).seconds) {
        guard isOpen, isFilming else { return }
        let clock = FilmedSoundClock(start: song.startSeconds, filmed: filmed, openedAt: opened)
        let cue = clock.cue(at: now)
        player.play(from: cue.position, atHost: cue.host)
    }

    /// The finger lifted: the sound stops with the film, not once its file is
    /// written.
    func clipStopping() {
        isFilming = false
        player.stop()
    }

    /// The clip is in the take, or thrown away: ready where the film now stops.
    func clipLanded() {
        isFilming = false
        guard isOpen else { return player.stop() }
        player.prepare(at: song.startSeconds + filmed)
    }

    private var filmed: Double { host?.take.total ?? 0 }

    // MARK: - Where it starts

    private func chooseStart() {
        guard let host, !host.isRecording else { return }
        guard host.take.isEmpty else { return host.say(Self.startIsSettled, failure: false) }
        let picker = CaptureSoundStartViewController(song: song) { [weak self] seconds in
            self?.player.stop()
            self?.hear(from: seconds)
        } onDone: { [weak self] seconds in
            guard let self else { return }
            song.startSeconds = seconds
            player.prepare(at: seconds)
            onStartChange?(seconds)
        }
        host.present(picker.wrappedInSheet(), animated: true)
    }

    /// Plays from `seconds` at once, for the author choosing a start.
    private func hear(from seconds: Double) {
        guard isOpen else { return }
        player.play(from: seconds, atHost: CMClockGetTime(CMClockGetHostTimeClock()).seconds + FilmedSoundClock.lead)
    }

    #if DEBUG
    /// A tap on the pill. Tests.
    func debugTapPill() { chooseStart() }
    #endif
}
