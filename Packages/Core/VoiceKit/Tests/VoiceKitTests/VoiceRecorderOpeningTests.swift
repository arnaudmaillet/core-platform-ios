import AVFoundation
import CoreModels
import Foundation
import Testing
@testable import VoiceKit

/// The microphone opens off the main thread (#3173): what happens to a take
/// between the finger's touch and its first sound.
@MainActor
struct VoiceRecorderOpeningTests {
    /// A microphone that opens when the test says so.
    @MainActor private final class SlowDevice: VoiceRecordingDevice {
        var currentTime: TimeInterval = 3
        private(set) var url: URL?
        private(set) var stops = 0
        private var opening: CheckedContinuation<Void, Never>?
        var isOpening: Bool { opening != nil }

        func prepare(writingTo url: URL) throws {}
        func record() -> Bool { true }

        func open(writingTo url: URL) async throws {
            self.url = url
            FileManager.default.createFile(atPath: url.path, contents: Data([0]))
            await withCheckedContinuation { opening = $0 }
        }

        func opens() {
            opening?.resume()
            opening = nil
        }

        func pause() {}
        func stop() { stops += 1 }
        func meter() -> (average: Float, peak: Float) { (-20, -10) }
    }

    /// Hands out one device a take, in order.
    @MainActor private final class Devices {
        let all = [SlowDevice(), SlowDevice()]
        private var given = 0
        func next() -> SlowDevice {
            given += 1
            return all[given - 1]
        }
    }

    private let session = FakeSession()
    private let ticker = ManualTicker()
    private let center = NotificationCenter()
    private let focus = AudioFocus.forTests()
    private let devices = Devices()

    private func recorder(session other: (any VoiceAudioSessionControlling)? = nil) -> VoiceRecorder {
        let devices = devices
        return VoiceRecorder(
            session: other ?? session, permission: FakePermission(.granted), makeDevice: { devices.next() },
            ticker: ticker, notifications: center, focus: focus,
            directory: FileManager.default.temporaryDirectory.appending(path: "voice-tests-\(UUID().uuidString)"),
            keepAwake: { _ in }
        )
    }

    /// Looks until `condition` holds. ⚠️ A budget of looks, never a clock: on a
    /// starved runner three looks took 25 s (#2392).
    private func settle(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<3_000 {
            await Task.yield()
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    @Test func aTakeRecordsOnlyOnceItsMicrophoneIsOpen() async {
        let recorder = recorder(), device = devices.all[0]
        let start = Task { await recorder.start() }
        #expect(await settle { device.isOpening })
        #expect(recorder.isOpening && recorder.state == .idle && !ticker.isRunning)
        #expect(await recorder.start() == .failed, "a second take over one that opens")
        device.opens()
        #expect(await start.value == .started)
        #expect(!recorder.isOpening && recorder.state == .recording && ticker.isRunning)
    }

    /// The finger lifted, or slid away: nothing is kept, the microphone closes
    /// and the media go on.
    @Test(arguments: [true, false])
    func aTakeGivenUpWhileItOpensLeavesNothing(cancelled: Bool) async throws {
        let recorder = recorder(), device = devices.all[0], media = CueLog(focus)
        let start = Task { await recorder.start() }
        #expect(await settle { device.isOpening })
        if cancelled { recorder.cancel() } else { #expect(recorder.finish() == .tooShort) }
        #expect(recorder.state == .cancelled && !recorder.isOpening)
        device.opens()
        #expect(await start.value == .cancelled)
        #expect(device.stops == 1, "the microphone is left open")
        let url = try #require(device.url)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(session.activations.map(\.0) == [true, false], "the session is not given back")
        #expect(media.cues == [.yield(atOnce: true), .resume] && !focus.isRecording)
        #expect(!ticker.isRunning && recorder.state == .cancelled)
    }

    /// Given up before the session was taken: the microphone never opens.
    @Test func aTakeGivenUpBeforeItsSessionNeverOpensTheMicrophone() async {
        let slow = DeferredSession(), recorder = recorder(session: slow)
        let start = Task { await recorder.start() }
        #expect(await settle { !slow.pending.isEmpty })
        recorder.cancel()
        slow.answer()
        #expect(await start.value == .cancelled)
        #expect(devices.all[0].url == nil, "the microphone opened for nobody")
    }

    /// Another hold while the first still opens: the first closes and takes
    /// neither the session nor the silence from the second.
    @Test func aSecondTakeKeepsWhatTheFirstGaveUp() async {
        let recorder = recorder(), media = CueLog(focus)
        let first = Task { await recorder.start() }
        #expect(await settle { devices.all[0].isOpening })
        recorder.cancel()
        recorder.reset()
        let second = Task { await recorder.start() }
        #expect(await settle { devices.all[1].isOpening })
        devices.all[0].opens()
        #expect(await first.value == .cancelled)
        devices.all[1].opens()
        #expect(await second.value == .started)
        #expect(devices.all[0].stops == 1 && devices.all[1].stops == 0)
        #expect(recorder.state == .recording && focus.isRecording)
        #expect(media.cues == [.yield(atOnce: true)], "the media came back under the second take")
        #expect(session.activations.map(\.0) == [true, true], "the first took the session away")
    }

    /// A call while it opens: nothing was recorded, and nothing resumes by
    /// itself.
    @Test func anInterruptionWhileItOpensEndsTheTake() async {
        let recorder = recorder(), device = devices.all[0], media = CueLog(focus)
        var ends: [VoiceRecorder.FinishOutcome] = []
        recorder.onAutoFinish = { ends.append($0) }
        let start = Task { await recorder.start() }
        #expect(await settle { device.isOpening })
        center.post(name: AVAudioSession.interruptionNotification, object: nil, userInfo: [
            AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue,
        ])
        #expect(ends == [.tooShort])
        device.opens()
        #expect(await start.value == .cancelled)
        #expect(media.cues == [.yield(atOnce: true), .stay])
    }

    /// The clip's pause lands before the session changes under it.
    @Test func theSessionWaitsForTheMediaToGoQuiet() async {
        let recorder = recorder(), device = devices.all[0], follower = NSObject()
        focus.follow(follower) { [focus] cue in
            if case .yield = cue { focus.goesQuiet(in: 0.15) }
        }
        let clock = ContinuousClock(), before = clock.now
        let start = Task { await recorder.start() }
        #expect(await settle { device.isOpening })
        #expect(clock.now - before >= .milliseconds(150), "the session changed under a clip still heard")
        device.opens()
        #expect(await start.value == .started)
    }

    @Test func aSessionRefusedFailsAndLetsTheMediaGoOn() async {
        let slow = DeferredSession(), recorder = recorder(session: slow), media = CueLog(focus)
        let start = Task { await recorder.start() }
        #expect(await settle { !slow.pending.isEmpty })
        slow.answer(CocoaError(.featureUnsupported))
        #expect(await start.value == .failed)
        #expect(!recorder.isOpening && recorder.state == .idle && media.cues.last == .resume)
    }
}
