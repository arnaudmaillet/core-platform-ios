import AVFoundation
import CoreModels
import VoiceKit

/// Plays the sound a clip is filmed to (#3113). A seam: a test host has no output
/// to play on, and what matters there is what was asked for, and when.
@MainActor
protocol CaptureSoundPlaying: AnyObject {
    /// Stops, and gets ready to start at `seconds` without a wait.
    func prepare(at seconds: Double)
    /// Starts so that `seconds` is heard at `host`, on the host clock.
    func play(from seconds: Double, atHost host: Double)
    func stop()
}

/// The real one.
@MainActor
final class CaptureSoundPlayer: CaptureSoundPlaying {
    private let player: AVPlayer
    /// Which `prepare` a landing seek answers for: an older one prerolls nothing.
    private var preparation = 0

    init(file: URL) {
        player = AVPlayer(playerItem: AVPlayerItem(asset: AVURLAsset(url: file)))
        // A start at a host time is refused while the player may decide to wait.
        player.automaticallyWaitsToMinimizeStalling = false
        player.actionAtItemEnd = .pause
    }

    func prepare(at seconds: Double) {
        player.pause()
        player.cancelPendingPrerolls()
        preparation += 1
        let mine = preparation
        player.seek(to: Self.time(seconds), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] landed in
            Task { @MainActor in self?.preroll(for: mine, landed: landed) }
        }
    }

    /// ⚠️ `preroll` RAISES on a player that is not ready, or that plays.
    private func preroll(for asked: Int, landed: Bool) {
        guard landed, asked == preparation, player.status == .readyToPlay, player.rate == 0 else { return }
        player.preroll(atRate: 1)
    }

    func play(from seconds: Double, atHost host: Double) {
        preparation += 1
        player.setRate(1, time: Self.time(seconds), atHostTime: CMTime(seconds: host, preferredTimescale: 1_000_000_000))
    }

    func stop() {
        preparation += 1
        player.pause()
    }

    private static func time(_ seconds: Double) -> CMTime { CMTime(seconds: seconds, preferredTimescale: 48_000) }
}

/// The audio session while the camera films to a sound (#3113). A seam, for the
/// same reason.
@MainActor
protocol CaptureSoundSession: AnyObject {
    /// Takes the session, and answers once it is ours, or refused.
    func take() async
    func release()
    /// Whether the microphone would record the sound along with the voice.
    var recordsTheSoundToo: Bool { get }
}

/// The app's own session, taken through the voice engine's line so neither takes
/// it from the other half way.
@MainActor
final class SystemCaptureSoundSession: CaptureSoundSession {
    private var isTaken = false

    func take() async {
        if !isTaken {
            isTaken = true
            // All that plays goes quiet, and leaves the session alone.
            AudioFocus.shared.take(.recording, by: self) { _ in }
        }
        await withCheckedContinuation { continuation in
            AVAudioSession.sharedInstance().activate(.filming) { _ in continuation.resume() }
        }
    }

    func release() {
        guard isTaken else { return }
        isTaken = false
        AudioFocus.shared.leaves(self)
        AVAudioSession.sharedInstance().deactivate { [self] in
            guard !isTaken else { return }
            AudioFocus.shared.release(by: self)
        }
    }

    /// Out loud, on a phone that does not take its own speaker out of its
    /// microphone.
    var recordsTheSoundToo: Bool {
        let session = AVAudioSession.sharedInstance()
        return Self.isOutLoud(session.currentRoute.outputs.map(\.portType)) && !session.isEchoCancelledInputEnabled
    }

    /// The outputs only the wearer hears.
    private static let worn: Set<AVAudioSession.Port> = [
        .headphones, .bluetoothA2DP, .bluetoothLE, .bluetoothHFP, .usbAudio, .headsetMic
    ]

    static func isOutLoud(_ outputs: [AVAudioSession.Port]) -> Bool {
        outputs.contains { !worn.contains($0) }
    }
}
