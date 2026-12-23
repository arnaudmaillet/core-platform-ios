import CoreMedia
import UIKit
@testable import Upload

/// The camera's sound without an output or an audio session (#3113).
@MainActor
enum SoundFakes {
    final class Player: CaptureSoundPlaying {
        struct Cue: Equatable {
            let position: Double
            let host: Double
        }

        private(set) var prepared: [Double] = []
        private(set) var cues: [Cue] = []
        private(set) var stops = 0

        func prepare(at seconds: Double) { prepared.append(seconds) }
        func play(from seconds: Double, atHost host: Double) { cues.append(Cue(position: seconds, host: host)) }
        func stop() { stops += 1 }
    }

    final class Session: CaptureSoundSession {
        var recordsTheSoundToo = false
        /// Runs while the session is being taken.
        var whileTaking: (() -> Void)?
        private(set) var takes = 0
        private(set) var releases = 0

        func take() async {
            takes += 1
            whileTaking?()
        }
        func release() { releases += 1 }
    }

    /// A camera that films nothing, for what the sound asks of it.
    final class Source: CaptureSource {
        var filmsToSound = false
        var recordsVoice = true
        var onRecordingOpened: (@MainActor (CMTime) -> Void)?
        let feed = CaptureFrameFeed()
        var plainPreview: UIView?
        var onStateChange: (() -> Void)?
        var position: CapturePosition { .back }
        var lenses: [CaptureLens] { [CaptureLens(factor: 1)] }
        var zoomRange: ClosedRange<CGFloat> { 1...1 }
        var zoom: CGFloat { 1 }
        var hasFlash: Bool { false }
        var recordedDuration: TimeInterval { 0 }
        func authorize() async -> CaptureAuthorization { .authorized(microphone: true) }
        func start() {}
        func stop() {}
        func flip() async {}
        func setZoom(_ factor: CGFloat, smoothly: Bool) {}
        func focus(at point: CGPoint) {}
        func capturePhoto(flash: CaptureFlashMode, into folder: CaptureFolder) async throws -> CapturedPhoto {
            throw CaptureSourceError.photoFailed
        }
        func startRecording(to url: URL, torch: Bool, limit: TimeInterval) -> CaptureClipPromise { CaptureClipPromise() }
        func stopRecording() {}
        func setDeliversFrames(_ on: Bool) {}
    }

    final class Host: UIViewController, CaptureSoundtrackHost {
        var take = CaptureTake()
        var isRecording = false
        private(set) var said: [String] = []
        func say(_ text: String, failure: Bool) { said.append(text) }
    }
}
