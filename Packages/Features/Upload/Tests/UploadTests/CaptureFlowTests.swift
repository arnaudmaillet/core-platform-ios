import CoreModels
import DesignSystem
import FeedInterface
import Foundation
import MediaPlayback
import Testing
import UIKit
@testable import Upload

/// The camera screen driven through its own code paths on the SIMULATED
/// source — photograph, hold, lock, undo, Next — up to the editor it hands
/// over to, and, through the builder, to a published post.
///
/// ⚠️ **SERIALIZED, AND NOT TIME-LIMITED** — `CaptureSourceTests` says why for
/// both: every test runs a live camera, a Metal renderer and a window on the
/// main actor.
@MainActor
@Suite(.serialized)
struct CaptureFlowTests {
    /// The simulated camera, with the calls the screen makes written down.
    @MainActor
    final class SpySource: CaptureSource {
        let inner = SimulatedCaptureSource(frameSize: CGSize(width: 180, height: 320))
        var answer: CaptureAuthorization = .authorized(microphone: false)
        private(set) var limits: [TimeInterval] = []
        private(set) var torches: [Bool] = []
        private(set) var photoFlashes: [CaptureFlashMode] = []
        private(set) var deliversFrames: [Bool] = []
        private(set) var starts = 0

        func authorize() async -> CaptureAuthorization { answer }
        func start() {
            starts += 1
            inner.start()
        }
        func stop() { inner.stop() }
        var feed: CaptureFrameFeed { inner.feed }
        /// A stand-in for the real camera's preview layer, when a test asks.
        var plain: UIView?
        var plainPreview: UIView? { plain }
        var onStateChange: (() -> Void)?
        var position: CapturePosition { inner.position }
        func flip() async {
            await inner.flip()
            onStateChange?()
        }
        var lenses: [CaptureLens] { inner.lenses }
        var zoomRange: ClosedRange<CGFloat> { inner.zoomRange }
        var zoom: CGFloat { inner.zoom }
        func setZoom(_ factor: CGFloat, smoothly: Bool) { inner.setZoom(factor, smoothly: smoothly) }
        func focus(at point: CGPoint) {}
        var hasFlash: Bool { inner.hasFlash }
        func capturePhoto(flash: CaptureFlashMode, into folder: CaptureFolder) async throws -> CapturedPhoto {
            photoFlashes.append(flash)
            return try await inner.capturePhoto(flash: flash, into: folder)
        }
        /// Recordings that FAIL when stopped, having recorded `failingRecorded`
        /// seconds — a movie output stopped before its first sample.
        var failsRecordings = false
        var failingRecorded: TimeInterval = 0
        private var failing: CaptureClipPromise?
        func startRecording(to url: URL, torch: Bool, limit: TimeInterval) -> CaptureClipPromise {
            limits.append(limit)
            torches.append(torch)
            if failsRecordings {
                let promise = CaptureClipPromise()
                failing = promise
                return promise
            }
            return inner.startRecording(to: url, torch: torch, limit: limit)
        }
        func stopRecording() {
            if let failing {
                self.failing = nil
                failing.fulfil(.failure(CaptureSourceError.recordingFailed))
                return
            }
            inner.stopRecording()
        }
        var recordedDuration: TimeInterval { failsRecordings ? failingRecorded : inner.recordedDuration }
        func setDeliversFrames(_ on: Bool) { deliversFrames.append(on) }
    }

    /// The shortcut's face, counting how often it is asked for.
    @MainActor
    final class Face {
        var picture: UIImage?
        private(set) var asked = 0
        func provide() async -> UIImage? {
            asked += 1
            return picture
        }

        static var green: UIImage {
            UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { context in
                UIColor.green.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
            }
        }
    }

    @MainActor
    final class Handed {
        /// The screen the last capture was handed to, kept alive as a
        /// publishing finalisation screen keeps itself.
        var holder: UIViewController?
        var items: [MediaLibraryItem] = []
        var edits: [String: MediaEdits] = [:]
        var editors = 0
        var pickers = 0
    }

    struct Screen {
        let camera: CaptureViewController
        let navigation: UINavigationController
        let window: UIWindow
        let source: SpySource
        let handed: Handed
        let folder: CaptureFolder
    }

    /// The screens earlier tests opened, closed before the next one opens.
    ///
    /// ⚠️ **A SHOWN WINDOW OUTLIVES ITS TEST.** Nothing hid them, so every
    /// test's camera went on drawing thirty frames a second into its renderer
    /// for the rest of the run — fifty cameras at once by the end of the
    /// suite, on one simulator. The suite is serialized, so when a test opens
    /// its screen the one before it is finished: its camera is stopped and its
    /// window hidden here.
    private static var opened: [Screen] = []

    private static func closeOpened() {
        for screen in opened {
            screen.source.stop()
            screen.window.isHidden = true
        }
        opened = []
    }

    private func open(
        answer: CaptureAuthorization = .authorized(microphone: false),
        face: Face? = nil,
        takeLimit: TimeInterval = CaptureTake.maximum,
        plainPreview: UIView? = nil,
        motion: Bool = false,
        countdown: LoadingClock = .system,
        size: CGSize = CGSize(width: 402, height: 874)
    ) async throws -> Screen {
        Self.closeOpened()
        let source = SpySource()
        source.answer = answer
        source.plain = plainPreview
        let handed = Handed()
        let folder = CaptureFolder()
        let captures = CapturedMediaLibrary()
        var libraryFace: (@MainActor () async -> UIImage?)?
        if let face {
            libraryFace = { await face.provide() }
        }
        let camera = CaptureViewController(
            source: source, folder: folder, captures: captures,
            libraryFace: libraryFace,
            takeLimit: takeLimit, reducesMotion: { !motion },
            makeLibraryPicker: {
                handed.pickers += 1
                return UIViewController()
            }
        ) { items, edits in
            handed.items = items
            handed.edits = edits
            handed.editors += 1
            // What the builder does: the screen a capture goes to holds its file.
            let screen = UIViewController()
            captures.hold(items, by: screen)
            handed.holder = screen
            return screen
        }
        camera.countdown.clock = countdown
        let navigation = UploadNavigationController(rootViewController: camera)
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = navigation
        window.isHidden = false
        window.layoutIfNeeded()
        try await settle { camera.authorization != nil }
        try #require(camera.authorization != nil, "the screen never asked for the camera")
        if case .authorized = answer {
            try await settle { source.feed.latestFrame != nil }
        }
        let screen = Screen(camera: camera, navigation: navigation, window: window, source: source, handed: handed, folder: folder)
        Self.opened.append(screen)
        return screen
    }

    /// For frames the GPU has to finish. A hosted runner draws in software with
    /// the whole suite beside it: one frame of three came in 5 s (#3172). The
    /// wait ends with the last frame, so a quick machine never pays for it.
    private static let framesPatience: Double = 60

    private func settle(for seconds: Double = 5, until condition: () -> Bool) async throws {
        let rounds = Int(seconds * 100)
        for _ in 0..<rounds {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    /// Holds the shutter for `seconds` and waits for the clip to land.
    /// Returns how long the finger was ACTUALLY down, and what the source had
    /// recorded when it lifted — see
    /// `CaptureSourceTests.aClipLastsAsLongAsTheRecordingAndStopsAtItsLimit`.
    @discardableResult
    private func record(_ screen: Screen, seconds: Double) async throws -> (held: TimeInterval, atRelease: TimeInterval) {
        let before = screen.camera.take.clips.count
        let startedAt = CACurrentMediaTime()
        screen.camera.debugBeginHold()
        try await Task.sleep(for: .seconds(seconds))
        let atRelease = screen.source.recordedDuration
        screen.camera.debugEndHold()
        let held = CACurrentMediaTime() - startedAt
        try await settle { screen.camera.take.clips.count == before + 1 && !screen.camera.isRecording }
        try #require(screen.camera.take.clips.count == before + 1, "the clip never landed")
        return (held, atRelease)
    }

    // MARK: - Photograph

    /// A tap on an empty take photographs, and the editor opens on that
    /// photograph — a real file the capture library serves, upright.
    @Test func aTapPhotographsAndOpensTheEditorOnThePhoto() async throws {
        let screen = try await open()
        screen.camera.debugTapShutter()
        try await settle { screen.handed.editors == 1 }

        try #require(screen.handed.editors == 1, "no editor was opened")
        let item = try #require(screen.handed.items.first)
        #expect(screen.handed.items.count == 1)
        #expect(item.kind == .photo)
        #expect(item.id.hasPrefix("capture-"))
        let url = try #require(screen.camera.captures.url(for: item.id))
        #expect(FileManager.default.fileExists(atPath: url.path))
        #expect(url.path.hasPrefix(screen.folder.url.path), "the file lives in the draft's folder")
        let thumbnail = await screen.camera.captures.thumbnail(for: item.id, size: CGSize(width: 90, height: 160))
        let picture = try #require(thumbnail)
        #expect(abs(picture.size.width / picture.size.height - 9.0 / 16.0) < 0.02, "the photograph's own shape")
        #expect(screen.handed.edits.isEmpty, "9:16 and no look: nothing to hand over")
    }

    /// The look and the ratio chosen while shooting arrive as the editor's
    /// edits — the filter as its filter, the ratio as a centred crop — and the
    /// file itself is untouched.
    @Test func theLookAndTheRatioArriveAsTheEditorsOwnEdits() async throws {
        let screen = try await open()
        screen.camera.debugSelector.debugTap(CaptureOption.ratio.rawValue)
        screen.camera.debugRatioRow.debugPick(.square)
        screen.camera.debugSelector.debugTap(CaptureOption.filters.rawValue)
        screen.camera.debugFilterRow.debugTap(.noir)
        screen.camera.debugTapShutter()
        try await settle { screen.handed.editors == 1 }

        let item = try #require(screen.handed.items.first)
        let edits = try #require(screen.handed.edits[item.id])
        #expect(edits.filter == .noir)
        #expect(abs(edits.crop.rect.height - 0.5625) < 1e-6, "a square of 1080×1920: \(edits.crop.rect)")
        #expect(abs(edits.crop.rect.width - 1) < 1e-6)
        #expect(abs(edits.crop.rect.midY - 0.5) < 1e-6)
        #expect(edits.fit == .fit, "the square arrives shown whole, not cut again by the canvas")
        let url = try #require(screen.camera.captures.url(for: item.id))
        #expect(CapturedMediaLibrary.uprightImageSize(at: url) == SimulatedCaptureEngine.photoSize, "the file keeps the whole frame")
    }

    /// The flash chosen is the flash fired.
    @Test func theFlashChosenIsTheFlashFired() async throws {
        let screen = try await open()
        screen.camera.debugPickFlash(.on)
        screen.camera.debugTapShutter()
        try await settle { screen.handed.editors == 1 }
        #expect(screen.source.photoFlashes == [.on])
    }

    // MARK: - Recording

    /// Hold, release: one clip on the take, a segment on the ring, undo and
    /// Next offered — and a tap now records instead of photographing.
    @Test func aHoldRecordsAClipAndOffersUndoAndNext() async throws {
        let screen = try await open()
        let (held, atRelease) = try await record(screen, seconds: 0.8)

        let clip = try #require(screen.camera.take.clips.first)
        #expect(abs(clip.duration - atRelease) < 0.25, "\(atRelease)s recorded at the release, the clip says \(clip.duration)s")
        #expect(clip.duration <= held + 0.1, "never longer than the hold: \(held)s")
        #expect(FileManager.default.fileExists(atPath: clip.url.path))
        #expect(screen.camera.shutter.debugSegmentCount == 1)
        #expect(screen.camera.debugUndoIsShowing)
        #expect(screen.camera.debugNextIsShowing)
        #expect(screen.source.limits == [CaptureTake.maximum], "the whole budget for the first clip")

        screen.camera.debugTapShutter()
        #expect(screen.camera.isRecording, "with clips in the take, a tap records")
        #expect(screen.camera.shutterLogic.phase == .locked)
        #expect(screen.handed.editors == 0, "and never photographs")
        try await Task.sleep(for: .milliseconds(600))
        screen.camera.debugTapShutter()
        try await settle { screen.camera.take.clips.count == 2 }
        #expect(screen.camera.take.clips.count == 2)
    }

    /// A hold let go at once, whose output then reports a failure because it
    /// never wrote a sample, is a slip: nothing is said.
    @Test func aFailedClipStoppedAtOnceIsASlipNotAnError() async throws {
        let screen = try await open()
        screen.source.failsRecordings = true
        screen.source.failingRecorded = 0
        screen.camera.debugBeginHold()
        screen.camera.debugEndHold()
        try await settle { !screen.camera.isRecording }
        try #require(!screen.camera.isRecording)
        #expect(screen.camera.debugLastToast == nil, "said: \(screen.camera.debugLastToast ?? "")")
        #expect(screen.camera.take.isEmpty)
    }

    /// The same failure after a real recording is an error, and says so.
    @Test func aFailedClipThatHadRecordedSaysSo() async throws {
        let screen = try await open()
        screen.source.failsRecordings = true
        screen.source.failingRecorded = 2
        screen.camera.debugBeginHold()
        screen.camera.debugEndHold()
        try await settle { !screen.camera.isRecording }
        try #require(!screen.camera.isRecording)
        #expect(screen.camera.debugLastToast == "The clip could not be recorded")
        // A failure (#955), with the error haptic.
        #expect(screen.camera.debugLastToastView?.style == .failure)
    }

    /// Each clip is handed exactly what the take has left — the source's hard
    /// stop is the three-minute budget, not a clock the screen watches.
    @Test func eachClipIsGivenWhatTheTakeHasLeft() async throws {
        let screen = try await open()
        try await record(screen, seconds: 0.6)
        try await record(screen, seconds: 0.6)
        let first = try #require(screen.camera.take.clips.first)
        #expect(screen.source.limits.count == 2)
        #expect(abs(screen.source.limits[1] - (CaptureTake.maximum - first.duration)) < 1e-9)
    }

    /// A take that runs out of budget stops by itself — the source's own hard
    /// stop, not a finger — says so, and refuses another clip.
    @Test func theBudgetStopsTheRecordingByItselfAndSaysSo() async throws {
        let screen = try await open(takeLimit: 1.2)
        screen.camera.debugBeginHold()
        try await settle { !screen.camera.isRecording }
        #expect(!screen.camera.isRecording, "stopped with the finger still down")
        let clip = try #require(screen.camera.take.clips.first)
        #expect(abs(clip.duration - 1.2) < 0.01, "a clip stopped by its limit is the limit long: \(clip.duration)")
        #expect(screen.camera.take.isFull)
        #expect(screen.camera.debugLastToast == "1-second limit reached")
        screen.camera.debugEndHold()

        screen.camera.debugBeginHold()
        #expect(!screen.camera.isRecording, "a full take records nothing more")
        screen.camera.debugEndHold()
        screen.camera.debugTapShutter()
        #expect(!screen.camera.isRecording)
        #expect(screen.camera.take.clips.count == 1)
    }

    /// The three minutes are spelled on the clock.
    @Test func theClockSpellsTheTakeAgainstItsBudget() {
        #expect(CaptureViewController.clock(65.9, of: CaptureTake.maximum) == "1:05 / 3:00")
        #expect(CaptureTake().limitReachedMessage == "3-minute limit reached")
    }

    /// ⚠️ The toolbar's close button ends the camera — at once on an empty
    /// take; with clips it asks first, and the sheet does not swipe away
    /// meanwhile. Tapped through the bar itself.
    @Test func theCloseButtonEndsTheCameraAndAsksWhenThereAreClips() async throws {
        let empty = try await open()
        empty.camera.debugTapClose()
        #expect(empty.camera.isClosing, "an empty camera closes at once")
        #expect(empty.camera.presentedViewController == nil, "without asking")

        let screen = try await open()
        try await record(screen, seconds: 0.6)
        #expect(screen.navigation.isModalInPresentation, "a take does not swipe away")
        screen.camera.debugTapClose()
        let alert = try #require(screen.camera.presentedViewController as? UIAlertController)
        #expect(alert.actions.contains { $0.style == .destructive && $0.title == "Discard" })
        #expect(!screen.camera.isClosing, "nothing is thrown away before the answer")
        #expect(screen.camera.take.clips.count == 1)
        alert.dismiss(animated: false)
    }

    /// Sliding onto the padlock locks: the lifted finger no longer stops the
    /// clip, and a tap does.
    @Test func slidingOntoTheLockKeepsRecordingAfterTheFingerLifts() async throws {
        let screen = try await open()
        screen.camera.debugBeginHold()
        #expect(screen.camera.isRecording)
        #expect(screen.camera.debugLockIsShowing)
        screen.camera.debugMoveHold(CGPoint(x: -CaptureShutterLogic.lockDistance - 4, y: 0))
        #expect(screen.camera.shutterLogic.phase == .locked)
        screen.camera.debugEndHold()
        try await Task.sleep(for: .milliseconds(500))
        #expect(screen.camera.isRecording, "still recording, hands-free")
        #expect(screen.camera.take.isEmpty)
        screen.camera.debugTapShutter()
        try await settle { screen.camera.take.clips.count == 1 }
        #expect(screen.camera.take.clips.count == 1)
        #expect(!screen.camera.isRecording)
    }

    /// The first tap on undo only points at the last clip; the second deletes
    /// it — file and all.
    @Test func undoArmsThenDeletesTheLastClipAndItsFile() async throws {
        let screen = try await open()
        try await record(screen, seconds: 0.6)
        try await record(screen, seconds: 0.6)
        let last = try #require(screen.camera.take.clips.last)

        screen.camera.debugTapUndo()
        #expect(screen.camera.take.clips.count == 2)
        #expect(screen.camera.shutter.debugArmedLast, "the segment it would take is highlighted")
        screen.camera.debugTapUndo()
        #expect(screen.camera.take.clips.count == 1)
        #expect(!FileManager.default.fileExists(atPath: last.url.path), "an undone clip's file goes at once")
        #expect(screen.camera.shutter.debugSegmentCount == 1)
        #expect(!screen.camera.shutter.debugArmedLast)
    }

    /// Next joins the clips into ONE video and the editor opens on it.
    @Test func nextStitchesTheTakeIntoOneVideoForTheEditor() async throws {
        let screen = try await open()
        try await record(screen, seconds: 0.6)
        try await record(screen, seconds: 0.7)
        let total = screen.camera.take.total

        screen.camera.debugTapNext()
        try await settle(for: 10) { screen.handed.editors == 1 }
        try #require(screen.handed.editors == 1, "no editor was opened")
        #expect(screen.handed.items.count == 1, "one video, not one page per clip")
        let item = try #require(screen.handed.items.first)
        guard case .video(let duration) = item.kind else {
            Issue.record("the take arrived as \(item.kind)")
            return
        }
        #expect(abs(duration - total) < 0.15, "\(duration) vs \(total)")
        let file = await screen.camera.captures.videoFile(for: item.id)
        let url = try #require(file)
        #expect(!screen.camera.take.clips.map(\.url).contains(url), "a new file, not one of the clips")
        #expect(url.path.hasPrefix(screen.folder.url.path))
    }

    // MARK: - The selector

    /// An icon opens its controls in the band; a second tap on it puts them
    /// away; another icon swaps them.
    @Test func anIconOpensItsBandAndASecondTapClosesIt() async throws {
        let screen = try await open()
        let selector = screen.camera.debugSelector
        selector.debugTap(CaptureOption.ratio.rawValue)
        #expect(screen.camera.openOption == .ratio)
        #expect(screen.camera.debugBand.content === screen.camera.debugRatioRow)

        selector.debugTap(CaptureOption.timer.rawValue)
        #expect(screen.camera.openOption == .timer)
        #expect(screen.camera.debugBand.content === screen.camera.debugTimerRow)

        selector.debugTap(CaptureOption.timer.rawValue)
        #expect(screen.camera.openOption == nil)
        #expect(screen.camera.debugBand.content == nil)
        #expect(selector.selection == nil, "the selector rests on nothing again")
    }

    /// The grid is a toggle: it opens no band.
    @Test func theGridTogglesAndOpensNothing() async throws {
        let screen = try await open()
        screen.camera.debugSelector.debugTap(CaptureOption.grid.rawValue)
        #expect(screen.camera.settings.showsGrid)
        #expect(screen.camera.debugGridIsShowing)
        #expect(screen.camera.debugBand.content == nil)
        #expect(screen.camera.debugSelector.selection == nil)
        screen.camera.debugSelector.debugTap(CaptureOption.grid.rawValue)
        #expect(!screen.camera.settings.showsGrid)
    }

    /// The ratio's window is the shape chosen.
    @Test func theRatioReshapesThePreviewsWindow() async throws {
        let screen = try await open()
        screen.camera.debugSelector.debugTap(CaptureOption.ratio.rawValue)
        screen.camera.debugRatioRow.debugPick(.classic)
        screen.window.layoutIfNeeded()
        let window = screen.camera.debugWindow
        #expect(abs(window.width / window.height - 0.75) < 0.01, "\(window)")
        #expect(window.width == screen.camera.debugPreviewBounds.width)
    }

    /// A look is drawn live: the filter reaches the preview's renderer.
    @Test func aLookIsDrawnLive() async throws {
        let screen = try await open()
        screen.camera.debugSelector.debugTap(CaptureOption.filters.rawValue)
        screen.camera.debugFilterRow.debugTap(.mono)
        #expect(screen.camera.settings.filter == .mono)
        #expect(screen.camera.debugLiveView.debugLook == FrameLook(preset: .mono), "the renderer draws Mono")
        #expect(!screen.camera.debugLiveView.isHidden)
        try await settle(for: Self.framesPatience) { screen.camera.debugLiveView.debugFrameStats.drawn > 3 }
        #expect(screen.camera.debugLiveView.debugFrameStats.drawn > 3, "frames are being drawn")
    }

    /// ⚠️ With a plain preview to show (the real camera's preview layer), the
    /// drawn path costs nothing until it is needed: no look, no frames. A look
    /// turns it on; so does the filter row, whose cards are the live frame.
    @Test func theDrawnPreviewRunsOnlyWhenALookOrTheFilterRowNeedsIt() async throws {
        let screen = try await open(plainPreview: UIView())
        #expect(screen.camera.debugLiveView.isHidden, "the plain preview shows an unfiltered camera")
        #expect(screen.source.deliversFrames.last == false, "and no frame is produced for nobody")

        screen.camera.debugSelector.debugTap(CaptureOption.filters.rawValue)
        #expect(screen.source.deliversFrames.last == true, "the cards need the live frame")
        #expect(screen.camera.debugLiveView.isHidden, "but the picture itself is still plain")
        let drawnWhileHidden = screen.camera.debugLiveView.debugFrameStats.drawn
        screen.source.feed.forgetLatest()
        try await settle { screen.source.feed.latestFrame != nil }
        try await Task.sleep(for: .milliseconds(300))
        #expect(screen.source.feed.latestFrame != nil, "the cards still get their frame")
        #expect(screen.camera.debugLiveView.debugFrameStats.drawn == drawnWhileHidden, "and the hidden view draws none of it")

        screen.camera.debugFilterRow.debugTap(.fade)
        #expect(!screen.camera.debugLiveView.isHidden, "a look is drawn")
        let before = screen.camera.debugLiveView.debugFrameStats.drawn
        try await settle(for: Self.framesPatience) { screen.camera.debugLiveView.debugFrameStats.drawn > before + 2 }
        #expect(screen.camera.debugLiveView.debugFrameStats.drawn > before + 2, "and drawn it is")

        screen.camera.debugFilterRow.debugTap(.original)
        screen.camera.debugSelector.debugTap(CaptureOption.filters.rawValue)
        #expect(screen.camera.debugLiveView.isHidden)
        #expect(screen.source.deliversFrames.last == false, "back to the free path")
    }

    /// The filter row's cards are drawn from the live frame.
    @Test func theFilterCardsShowTheLiveFrame() async throws {
        let screen = try await open()
        screen.camera.debugSelector.debugTap(CaptureOption.filters.rawValue)
        try await settle { screen.camera.debugFilterRow.debugAllChipsHaveAPicture }
        #expect(screen.camera.debugFilterRow.debugAllChipsHaveAPicture)
    }

    /// A timer counts down before the shutter acts, and a tap calls it off.
    ///
    /// ⚠️ **THE SECONDS ARE STEPPED, NEVER SLEPT** (#2606), here and in every
    /// countdown test: each test hands the camera a `ManualLoadingClock` of
    /// its own. `isBusy` is set in the same call that starts a photograph,
    /// so "nothing yet" is read at once, never after a wait.
    @Test func theTimerCountsDownFirstAndATapCallsItOff() async throws {
        let time = ManualLoadingClock()
        let screen = try await open(countdown: time.clock)
        screen.camera.debugSelector.debugTap(CaptureOption.timer.rawValue)
        screen.camera.debugTimerRow.debugPick(.three)
        screen.camera.debugTapShutter()
        time.advance(1)
        time.advance(1)
        #expect(!screen.camera.isBusy && screen.source.photoFlashes.isEmpty, "nothing is taken during the countdown")
        #expect(time.pendingCount == 1, "the last second is still to run")
        screen.camera.debugTapShutter()
        #expect(time.pendingCount == 0, "a tap calls the countdown off")
        time.advance(10)
        #expect(!screen.camera.isBusy && screen.source.photoFlashes.isEmpty, "a cancelled countdown takes nothing")
    }

    /// One `tick` a second, warmed when the countdown starts (#1884): the
    /// first at once, one more for each second stepped, none at the end.
    /// The recorder's pacing reads the same stepped clock.
    @Test func theCountdownTicksOncePerSecond() async throws {
        let time = ManualLoadingClock()
        let screen = try await open(countdown: time.clock)
        screen.camera.debugSelector.debugTap(CaptureOption.timer.rawValue)
        screen.camera.debugTimerRow.debugPick(.three)
        let recorder = HapticRecorder()
        recorder.clock = { time.now }
        var ticks: [Int] = []
        Haptics.$recorder.withValue(recorder) {
            let count = { recorder.played.filter { $0 == .tick }.count }
            screen.camera.debugTapShutter()
            ticks.append(count())
            for _ in 0..<3 {
                time.advance(1)
                ticks.append(count())
            }
        }
        #expect(recorder.prepared.contains(.tick))
        #expect(ticks == [1, 2, 3, 3], "ticks after each second: \(ticks), \(recorder.played)")
        #expect(screen.camera.isBusy, "and the third second ends in the photograph")
        try await settle(for: 10) { screen.handed.editors == 1 }
    }

    /// The countdown ends in the photograph it counted down to, and not a
    /// second before.
    @Test func theTimerTakesThePhotoWhenItsCountdownEnds() async throws {
        let time = ManualLoadingClock()
        let screen = try await open(countdown: time.clock)
        screen.camera.debugSelector.debugTap(CaptureOption.timer.rawValue)
        screen.camera.debugTimerRow.debugPick(.three)
        screen.camera.debugTapShutter()
        time.advance(1)
        time.advance(1)
        #expect(!screen.camera.isBusy && screen.source.photoFlashes.isEmpty, "not before the countdown ends")
        time.advance(1)
        #expect(screen.camera.isBusy, "the third second takes the photograph")
        try await settle(for: 10) { screen.handed.editors == 1 }
        #expect(screen.source.photoFlashes.count == 1)
        #expect(screen.handed.editors == 1)
    }

    /// A hold with a timer set records hands-free once the countdown ends —
    /// the finger that started it has long gone.
    @Test func aHoldWithATimerRecordsHandsFreeAfterTheCountdown() async throws {
        let time = ManualLoadingClock()
        let screen = try await open(countdown: time.clock)
        screen.camera.debugSelector.debugTap(CaptureOption.timer.rawValue)
        screen.camera.debugTimerRow.debugPick(.three)
        screen.camera.debugBeginHold()
        screen.camera.debugEndHold()
        #expect(!screen.camera.isRecording, "counting down, not recording")
        #expect(screen.camera.shutterLogic.phase == .locked, "and the release did not stop it")
        time.advance(1)
        time.advance(1)
        #expect(!screen.camera.isRecording, "still counting down")
        time.advance(1)
        try #require(screen.camera.isRecording, "the third second starts the recording")
        // A clip to stop: the simulated camera records in real time.
        try await Task.sleep(for: .milliseconds(500))
        screen.camera.debugTapShutter()
        try await settle { screen.camera.take.clips.count == 1 }
        #expect(screen.camera.take.clips.count == 1)
    }

    // MARK: - Zoom, flip, library

    /// A lens chip zooms to its stop, and the chip wears the zoom.
    @Test func aLensChipZoomsToItsStop() async throws {
        let screen = try await open()
        try await settle { screen.camera.debugLensChips.debugTitles.count == 4 }
        #expect(screen.camera.debugLensChips.debugTitles == ["0.5", "1×", "2", "3"])
        screen.camera.debugLensChips.debugTap(2)
        #expect(screen.source.zoom == 2)
        #expect(screen.camera.debugLensChips.debugTitles == ["0.5", "1", "2×", "3"])
    }

    /// The flip's arrows turn when its own button is tapped (#3179), not on a
    /// double tap on the picture; the item is kept.
    @Test func theFlipPlaysItsAnimationOnItsOwnTap() async throws {
        let screen = try await open()
        let flip = try #require(screen.camera.debugFlipItem)
        screen.camera.debugFlip()
        #expect(flip.animatedIcon?.isMoving == false, "a double tap moved the button")
        try await settle { screen.source.position == .front }
        flip.primaryAction?.performWithSender(flip, target: nil)
        #expect(flip.animatedIcon?.isMoving == true)
        try await settle { screen.source.position == .back }
        #expect(screen.source.position == .back && screen.camera.debugFlipItem === flip)
    }

    /// Flip turns to the other camera — and not while a clip records.
    @Test func flipTurnsToTheOtherCameraButNeverMidClip() async throws {
        let screen = try await open()
        screen.camera.debugFlip()
        try await settle { screen.source.position == .front }
        #expect(screen.source.position == .front)
        screen.camera.debugBeginHold()
        screen.camera.debugFlip()
        try await Task.sleep(for: .milliseconds(200))
        #expect(screen.source.position == .front, "refused while recording")
        screen.camera.debugEndHold()
    }

    /// The shortcut opens the ordinary picker ON the camera's stack, with the
    /// chevron back to the camera instead of a Cancel that would close it.
    @Test func theLibraryShortcutPushesThePickerWithAWayBack() throws {
        let builder = UploadFeatureBuilder(testing: RecordingComposer(), textPostScreens: { NoTextPosts() })
        let navigation = try #require(builder.makeCameraViewController() as? UINavigationController)
        let camera = try #require(navigation.viewControllers.first as? CaptureViewController)
        camera.debugTapLibrary()
        let picker = try #require(navigation.viewControllers.last as? MediaPickerViewController)
        #expect(navigation.viewControllers.count == 2)
        #expect(picker.navigationItem.leftBarButtonItems?.isEmpty ?? true, "no Cancel over the back chevron")
    }

    /// "Use this sound": the camera names the sound it was opened with, and
    /// shows nothing when it was opened plainly.
    @Test func theCameraNamesTheSoundItWasOpenedWith() throws {
        let builder = UploadFeatureBuilder(testing: RecordingComposer(), textPostScreens: { NoTextPosts() })
        let song = VideoSoundtrack(fileURL: URL(fileURLWithPath: "/tmp/song.m4a"), title: "Veridis Quo")
        let navigation = try #require(builder.makeCameraViewController(soundtrack: song) as? UINavigationController)
        let camera = try #require(navigation.viewControllers.first as? CaptureViewController)
        #expect(camera.soundtrack?.song == song)
        #expect((camera.navigationItem.titleView as? SoundPillView)?.debugTitle == "Veridis Quo")

        let plain = try #require(builder.makeCameraViewController() as? UINavigationController)
        let plainCamera = try #require(plain.viewControllers.first as? CaptureViewController)
        #expect(plainCamera.navigationItem.titleView == nil)
    }

    /// ⚠️ **TWO TAKES, ONE SOUND (#3113).** Each clip starts the sound where the
    /// film stands, counted from its first picture and by the length the clips are
    /// joined by; the sound stops with each, and is ready for the next.
    @Test func eachClipIsFilmedToTheSoundFromWhereTheFilmStands() async throws {
        let screen = try await open()
        let player = SoundFakes.Player()
        let session = SoundFakes.Session()
        let song = VideoSoundtrack(fileURL: URL(fileURLWithPath: "/tmp/song.m4a"), title: "Song", startSeconds: 12)
        let soundtrack = CaptureSoundtrack(song: song, player: player, session: session)
        screen.camera.soundtrack = soundtrack
        #expect(await soundtrack.open(screen.source.inner))
        #expect(session.takes == 1)
        #expect(player.prepared == [12])

        try await record(screen, seconds: 0.6)
        try await record(screen, seconds: 0.6)

        let film = screen.camera.take.clips.map(\.duration)
        #expect(player.cues.count == 2, "\(player.cues)")
        for (index, cue) in player.cues.enumerated() {
            // From the clip's first picture: what the cue adds is the time since.
            let base = 12 + film[..<index].reduce(0, +)
            #expect(cue.position >= base, "clip \(index)")
            #expect(cue.position < base + 0.6, "clip \(index) joined late: \(cue.position) from \(base)")
        }
        #expect(player.stops >= 2, "the sound stops with each clip")
        #expect(player.prepared.last == 12 + film.reduce(0, +), "ready where the film stands")
        for clip in screen.camera.take.clips {
            #expect(await CaptureStitcher.filmSeconds(of: clip.url) == clip.duration, "as joined, to the frame")
        }
    }

    /// ⚠️ The shortcut is always offered — with the newest picture as its face
    /// where there is one, a neutral glyph otherwise — and its face is asked
    /// for once, as one picture.
    @Test func theLibraryShortcutIsAlwaysOfferedWithOnePictureAsItsFace() async throws {
        let face = Face()
        face.picture = Face.green
        let shown = try await open(face: face)
        try await settle { shown.camera.hasLibraryThumbnail }
        #expect(shown.camera.debugLibraryIsShowing)
        #expect(shown.camera.hasLibraryThumbnail, "the newest picture")
        #expect(face.asked == 1, "asked for once")
        shown.camera.debugTapLibrary()
        #expect(shown.handed.pickers == 1)

        let faceless = Face()
        let neutral = try await open(face: faceless)
        try await Task.sleep(for: .milliseconds(300))
        #expect(neutral.camera.debugLibraryIsShowing, "offered all the same")
        #expect(!neutral.camera.hasLibraryThumbnail, "with its neutral face")
        neutral.camera.debugTapLibrary()
        #expect(neutral.handed.pickers == 1, "the picker it opens asks for access")
    }

    /// ⚠️ The face is ONE asset, the newest photo or video — never a walk of
    /// the whole library.
    @Test func theShortcutsFaceIsOneAssetNewestFirst() throws {
        let options = CaptureLibraryFace.newestFetchOptions
        #expect(options.fetchLimit == 1)
        let order = try #require(options.sortDescriptors?.first)
        #expect(order.key == "creationDate")
        #expect(!order.ascending, "newest first")
        #expect(options.predicate != nil, "photos and videos only")
    }

    /// A refused camera says so, with the way to Settings, and shoots nothing.
    /// ⚠️ With the camera refused there is nothing to choose, turn or light:
    /// the toolbar is empty and the header holds the close button alone —
    /// the one way out.
    @Test func aRefusedCameraKeepsTheCloseButtonAlone() async throws {
        let screen = try await open(answer: .denied)
        try await settle {
            screen.camera.debugNoticeIsShowing && (screen.camera.toolbarItems?.isEmpty ?? true)
                && screen.camera.navigationItem.rightBarButtonItems?.count == 1
        }
        #expect(screen.camera.toolbarItems?.isEmpty ?? true, "no options")
        let close = try #require(screen.camera.navigationItem.rightBarButtonItems?.first)
        #expect(close === screen.camera.debugCloseItem)
        #expect(close.identifier == CaptureViewController.closeItemID)
        #expect(screen.camera.navigationItem.leftBarButtonItems?.isEmpty ?? true, "no flip, no flash")
        screen.camera.debugTapClose()
        #expect(screen.camera.isClosing)
    }

    @Test func aRefusedCameraShowsTheNoticeAndShootsNothing() async throws {
        let screen = try await open(answer: .denied)
        #expect(screen.camera.debugNoticeIsShowing)
        #expect(screen.camera.debugNotice?.debugOffersSettings == true, "the way to Settings")
        #expect(screen.source.starts == 0, "the session is never started")
        screen.camera.debugTapShutter()
        screen.camera.debugBeginHold()
        #expect(!screen.camera.isRecording)
        #expect(screen.source.photoFlashes.isEmpty, "no photograph was asked for")
        #expect(screen.source.limits.isEmpty, "no recording was asked for")
    }

    /// No camera at all is not a refusal: the notice says so, offers no
    /// Settings, and the session is never started.
    @Test func aDeviceWithNoCameraSaysSoAndOffersNoSettings() async throws {
        let screen = try await open(answer: .unavailable)
        let notice = try #require(screen.camera.debugNotice)
        #expect(notice.kind == .unavailable)
        #expect(notice.debugTitle == "No camera available")
        #expect(!notice.debugOffersSettings)
        #expect(screen.source.starts == 0)
        screen.camera.debugTapShutter()
        #expect(screen.source.photoFlashes.isEmpty)
    }

    /// ⚠️ While Next joins the take, undo is dead: a double tap there deleted
    /// a clip the stitcher was reading.
    @Test func undoDoesNothingWhileNextIsJoiningTheTake() async throws {
        let screen = try await open()
        try await record(screen, seconds: 0.6)
        try await record(screen, seconds: 0.6)
        let clips = screen.camera.take.clips
        screen.camera.debugTapNext()
        #expect(!screen.camera.debugUndoIsEnabled, "disabled for as long as the take is being joined")
        screen.camera.debugTapUndo()
        screen.camera.debugTapUndo()
        #expect(screen.camera.take.clips == clips, "nothing was armed or deleted")
        #expect(clips.allSatisfy { FileManager.default.fileExists(atPath: $0.url.path) })
        try await settle(for: 10) { screen.handed.editors == 1 }
        #expect(screen.handed.editors == 1)
    }

    /// ⚠️ A tap or a hold while the last clip is still being finished is
    /// refused, the shutter looking busy — never a photograph in the middle of
    /// a video, never a padlock for a recording that does not start.
    @Test func theShutterRefusesWhileAClipIsBeingFinished() async throws {
        let screen = try await open()
        screen.camera.debugBeginHold()
        try await Task.sleep(for: .milliseconds(500))
        screen.camera.debugEndHold()
        #expect(screen.camera.isRecording, "the clip is still being finished")
        #expect(screen.camera.shutter.look == .busy)
        screen.camera.debugTapShutter()
        screen.camera.debugBeginHold()
        screen.camera.debugEndHold()
        try await settle { !screen.camera.isRecording }
        #expect(screen.source.photoFlashes.isEmpty, "no photograph was taken mid-take")
        #expect(screen.source.limits.count == 1, "and no second recording started")
        #expect(screen.camera.take.clips.count == 1)
        #expect(screen.camera.shutter.look == .idle)
    }

    /// Back from the editor, after another clip, Next joins the take again —
    /// and the file of the join it replaced is gone.
    @Test func aReplacedJoinLeavesNoFileBehind() async throws {
        let screen = try await open()
        try await record(screen, seconds: 0.6)
        try await record(screen, seconds: 0.6)
        screen.camera.debugTapNext()
        try await settle(for: 10) { screen.handed.editors == 1 }
        let firstItem = try #require(screen.handed.items.first)
        let firstFile = await screen.camera.captures.videoFile(for: firstItem.id)
        let first = try #require(firstFile)
        try await comeBack(to: screen)

        try await record(screen, seconds: 0.6)
        #expect(!FileManager.default.fileExists(atPath: first.path), "the old join went when the take changed")
        screen.camera.debugTapNext()
        try await settle(for: 10) { screen.handed.editors == 2 }
        let secondFile = await screen.camera.captures.videoFile(for: try #require(screen.handed.items.first).id)
        let second = try #require(secondFile)
        #expect(FileManager.default.fileExists(atPath: second.path))
        #expect(screen.camera.take.clips.allSatisfy { FileManager.default.fileExists(atPath: $0.url.path) })
    }

    /// A one-clip take is handed over as the clip itself — and that clip is
    /// kept when the take grows.
    @Test func aOneClipTakeKeepsItsClipWhenTheTakeGrows() async throws {
        let screen = try await open()
        try await record(screen, seconds: 0.6)
        let clip = try #require(screen.camera.take.clips.first)
        screen.camera.debugTapNext()
        try await settle(for: 10) { screen.handed.editors == 1 }
        let handed = await screen.camera.captures.videoFile(for: try #require(screen.handed.items.first).id)
        #expect(handed == clip.url)
        try await comeBack(to: screen)
        try await record(screen, seconds: 0.6)
        #expect(FileManager.default.fileExists(atPath: clip.url.path))
    }

    /// Pops back to the camera once the push has landed, and waits for frames.
    /// The screen the capture went to is let go — as a popped editor is —
    /// unless the test keeps it, as a publishing finalisation screen keeps
    /// itself.
    private func comeBack(to screen: Screen, keepingTheScreen: Bool = false) async throws {
        try await settle { screen.navigation.viewControllers.count == 2 && screen.navigation.transitionCoordinator == nil }
        screen.navigation.popViewController(animated: false)
        if !keepingTheScreen {
            weak var gone = screen.handed.holder
            screen.handed.holder = nil
            try await settle { gone == nil }
        }
        try #require(screen.navigation.topViewController === screen.camera)
        screen.source.feed.forgetLatest()
        try await settle { screen.source.feed.latestFrame != nil }
    }

    /// ⚠️ Once the take has a clip the shape is locked — dimmed, and a tap
    /// says how to free it — because every clip becomes one video in one
    /// shape. Undoing back to an empty take frees it.
    @Test func theShapeIsLockedOnceTheTakeHasAClip() async throws {
        let screen = try await open()
        #expect(!screen.camera.debugShapeIsDimmed)
        try await record(screen, seconds: 0.6)
        #expect(screen.camera.debugShapeIsDimmed)
        screen.camera.debugSelector.debugTap(CaptureOption.ratio.rawValue)
        #expect(screen.camera.openOption == nil, "its row does not open")
        #expect(screen.camera.debugLastToast == "Undo your clips to change the shape")
        #expect(screen.camera.debugSelector.selection == nil)

        screen.camera.debugTapUndo()
        screen.camera.debugTapUndo()
        #expect(screen.camera.take.isEmpty)
        #expect(!screen.camera.debugShapeIsDimmed)
        screen.camera.debugSelector.debugTap(CaptureOption.ratio.rawValue)
        #expect(screen.camera.openOption == .ratio)
    }

    /// The look stays free mid-take, and says once that it is the whole
    /// video's.
    @Test func aLookChangedMidTakeSaysOnceThatItIsTheWholeVideos() async throws {
        let screen = try await open()
        screen.camera.debugSelector.debugTap(CaptureOption.filters.rawValue)
        screen.camera.debugFilterRow.debugTap(.chrome)
        #expect(!screen.camera.debugToasts.contains("The look applies to the whole video"), "nothing to say on an empty take")
        screen.camera.debugSelector.debugTap(CaptureOption.filters.rawValue)
        try await record(screen, seconds: 0.6)
        screen.camera.debugSelector.debugTap(CaptureOption.filters.rawValue)
        screen.camera.debugFilterRow.debugTap(.noir)
        screen.camera.debugFilterRow.debugTap(.mono)
        #expect(screen.camera.settings.filter == .mono)
        #expect(screen.camera.debugToasts.filter { $0 == "The look applies to the whole video" }.count == 1)
    }

    // MARK: - With motion

    /// ⚠️ With motion ON — every other flow test reduces it, which skips the
    /// band's animations — an option closed and opened again within its row's
    /// departure keeps its row in the band, whole.
    @Test func withMotionAnOptionReopenedMidDepartureKeepsItsRow() async throws {
        let screen = try await open(motion: true)
        let selector = screen.camera.debugSelector
        let row = screen.camera.debugTimerRow
        selector.debugTap(CaptureOption.timer.rawValue)
        try await Task.sleep(for: .milliseconds(50))
        selector.debugTap(CaptureOption.timer.rawValue)
        #expect(screen.camera.openOption == nil)
        selector.debugTap(CaptureOption.timer.rawValue)
        try await Task.sleep(for: .seconds(BandPop.departure + BandPop.settled(after: 3) + 0.2))
        #expect(screen.camera.openOption == .timer)
        #expect(screen.camera.debugBand.content === row)
        #expect(row.superview === screen.camera.debugBand, "the row is still in the band")
        #expect(row.alpha == 1)
    }

    /// With motion on, timer → ratio → timer in quick succession ends on the
    /// timer row, in the band.
    @Test func withMotionQuickSwitchesEndOnTheLastRow() async throws {
        let screen = try await open(motion: true)
        let selector = screen.camera.debugSelector
        selector.debugTap(CaptureOption.timer.rawValue)
        selector.debugTap(CaptureOption.ratio.rawValue)
        selector.debugTap(CaptureOption.timer.rawValue)
        try await Task.sleep(for: .seconds(BandPop.departure + BandPop.settled(after: 3) + 0.2))
        #expect(screen.camera.debugBand.content === screen.camera.debugTimerRow)
        #expect(screen.camera.debugTimerRow.superview === screen.camera.debugBand)
        #expect(screen.camera.debugRatioRow.superview == nil, "the shape's row has left")
    }

    /// With motion on, a row's pills arrive one after another and all land
    /// whole; undo and Next arrive once a clip lands.
    @Test func withMotionRowsAndTakeControlsArriveWhole() async throws {
        let screen = try await open(motion: true)
        screen.camera.debugSelector.debugTap(CaptureOption.timer.rawValue)
        #expect(screen.camera.debugPopIns == 1)
        try await Task.sleep(for: .seconds(BandPop.settled(after: 3) + 0.2))
        for pill in screen.camera.debugTimerRow.poppableElements {
            #expect(pill.alpha == 1)
            #expect(pill.transform == .identity)
        }
        screen.camera.debugSelector.debugTap(CaptureOption.timer.rawValue)
        try await record(screen, seconds: 0.6)
        try await Task.sleep(for: .seconds(BandPop.duration + BandPop.staggerStep + 0.2))
        #expect(screen.camera.debugUndoIsShowing)
        #expect(screen.camera.debugNextIsShowing)
    }

    /// ⚠️ The library shortcut is not offered, and refuses, while a
    /// photograph is being written.
    @Test func theLibraryShortcutWaitsForAPhotographInFlight() async throws {
        let face = Face()
        face.picture = Face.green
        let screen = try await open(face: face)
        try await settle { screen.camera.debugLibraryIsShowing }
        screen.camera.debugTapShutter()
        #expect(!screen.camera.debugLibraryIsShowing, "put away while the photograph is written")
        screen.camera.debugTapLibrary()
        #expect(screen.handed.pickers == 0)
        try await settle(for: 10) { screen.handed.editors == 1 }
        #expect(screen.handed.editors == 1)
    }

    /// A photograph that lands after the author went elsewhere is not pushed
    /// over where they went — it is dropped, file and all.
    @Test func aPhotographLandingOffScreenIsDropped() async throws {
        let screen = try await open()
        screen.camera.debugTapShutter()
        screen.navigation.pushViewController(UIViewController(), animated: false)
        try await settle(for: 10) { !screen.camera.isBusy }
        try #require(!screen.camera.isBusy)
        #expect(screen.handed.editors == 0)
        #expect(!screen.folder.files.contains { $0.pathExtension == "jpg" }, "its file went too")
    }

    /// ⚠️ Under Reduce Motion the focus ring fades without scaling; with
    /// motion it springs from a scale. The toast is the app's own (#955):
    /// under the top bar (#2143), never moved by a transform — its Reduce Motion handling is
    /// the component's (`ToastBehaviourTests.reduceMotionRemovesTheSlide`).
    @Test func reduceMotionFadesTheFocusRingWithoutScalingAndTheToastIsTheAppsOwn() async throws {
        let still = try await open()
        still.camera.debugTapPreview(at: CGPoint(x: 100, y: 200))
        #expect(still.camera.debugFocusRingStart == .identity)
        try await record(still, seconds: 0.6)
        still.camera.debugSelector.debugTap(CaptureOption.ratio.rawValue)
        let toast = try #require(still.camera.debugLastToastView)
        #expect(toast.superview != nil)
        #expect(toast.transform == .identity)

        let moving = try await open(motion: true)
        moving.camera.debugTapPreview(at: CGPoint(x: 100, y: 200))
        #expect(moving.camera.debugFocusRingStart != .identity)
    }

    // MARK: - Accessibility

    /// ⚠️ The shutter says what a tap does NOW, and offers a video without a
    /// hold — which Switch Control, Voice Control and many VoiceOver users
    /// cannot make.
    @Test func theShutterSaysWhatATapWillDoAndOffersVideoWithoutAHold() async throws {
        let screen = try await open()
        let shutter = screen.camera.shutter
        #expect(shutter.accessibilityHint == "Takes a photo. Touch and hold to record a video.")
        let record = try #require(shutter.accessibilityCustomActions?.first { $0.name == "Record video" })
        #expect(record.actionHandler?(record) == true)
        #expect(screen.camera.isRecording, "a hands-free recording")
        #expect(screen.camera.shutterLogic.phase == .locked)
        #expect(screen.source.photoFlashes.isEmpty, "not a photograph")
        #expect(shutter.accessibilityHint == nil)
        try await Task.sleep(for: .milliseconds(600))
        let stop = try #require(shutter.accessibilityCustomActions?.first { $0.name == "Stop recording" })
        #expect(stop.actionHandler?(stop) == true)
        try await settle { screen.camera.take.clips.count == 1 && !screen.camera.isRecording }
        #expect(screen.camera.take.clips.count == 1)
        #expect(shutter.accessibilityHint == "Records the next clip hands-free.")
    }

    /// The selector speaks the state its icons draw, and the shape pills are
    /// spoken as shapes rather than as times of day.
    @Test func theOptionsSpeakTheirState() async throws {
        let screen = try await open()
        #expect(screen.camera.debugSelectorLabels == ["Timer, off", "Aspect ratio", "Filters", "Grid, off"])
        screen.camera.debugSelector.debugTap(CaptureOption.grid.rawValue)
        screen.camera.debugSelector.debugTap(CaptureOption.timer.rawValue)
        screen.camera.debugTimerRow.debugPick(.ten)
        #expect(screen.camera.debugSelectorLabels == ["Timer, 10 seconds", "Aspect ratio", "Filters", "Grid, on"])
        #expect(screen.camera.debugRatioRow.debugSpoken == ["Nine by sixteen", "Three by four", "Square"])
        #expect(screen.camera.debugTimerRow.debugSpoken == ["Off", "3 seconds", "10 seconds"])
    }

    /// ⚠️ On a sheet too short for a full-width 9:16 picture (an iPhone SE),
    /// the preview narrows and centres at 9:16 rather than widening past it —
    /// so nothing outside the 9:16 frame is shown unmasked.
    @Test func aShortSheetKeepsThePreviewAtNineBySixteen() async throws {
        let screen = try await open(size: CGSize(width: 375, height: 600))
        screen.window.layoutIfNeeded()
        let preview = screen.camera.debugPreviewFrame
        #expect(abs(preview.width / preview.height - 9.0 / 16.0) < 0.002, "\(preview)")
        #expect(abs(preview.height - 600) < 0.5, "as tall as the sheet allows")
        #expect(abs(preview.midX - 187.5) < 0.5, "centred")
        let window = screen.camera.debugWindow
        #expect(window.width <= preview.width + 0.5, "the 9:16 window is the whole preview: \(window)")
    }

    /// ⚠️ Opening the camera deletes capture folders no presentation owns —
    /// left by a process that died with its sheet up — and spares the ones
    /// that are live.
    @Test func openingTheCameraSweepsFoldersNobodyOwns() async throws {
        let orphan = CaptureFolder.parent.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: orphan, withIntermediateDirectories: true)
        try Data([1]).write(to: orphan.appendingPathComponent("clip.mov"))
        let live = CaptureFolder()
        let kept = live.newFile("clip", pathExtension: "mov")
        try Data([2]).write(to: kept)

        let builder = UploadFeatureBuilder(testing: RecordingComposer(), textPostScreens: { NoTextPosts() })
        _ = builder.makeCameraViewController()
        try await settle(for: 5) { !FileManager.default.fileExists(atPath: orphan.path) }
        #expect(!FileManager.default.fileExists(atPath: orphan.path), "the orphan went")
        #expect(FileManager.default.fileExists(atPath: kept.path), "the live folder stayed")
    }

    /// ⚠️ A file handed to a screen that still reads it — "Post" publishing
    /// after the author stepped back — is not deleted by the camera; it goes
    /// once that screen has gone.
    @Test func aHandedTakeOutlivesTheCameraWhileItsScreenReadsIt() async throws {
        let screen = try await open()
        try await record(screen, seconds: 0.6)
        try await record(screen, seconds: 0.6)
        screen.camera.debugTapNext()
        try await settle(for: 10) { screen.handed.editors == 1 }
        let handedFile = await screen.camera.captures.videoFile(for: try #require(screen.handed.items.first).id)
        let joined = try #require(handedFile)
        try await comeBack(to: screen, keepingTheScreen: true)

        try await record(screen, seconds: 0.6)
        #expect(FileManager.default.fileExists(atPath: joined.path), "still read by the screen it went to")

        weak var gone = screen.handed.holder
        screen.handed.holder = nil
        try await settle { gone == nil }
        try #require(gone == nil)
        try await record(screen, seconds: 0.6)
        #expect(!FileManager.default.fileExists(atPath: joined.path), "and deleted once nobody reads it")
    }

    /// ⚠️ A photograph that lands while the sheet is being closed is not
    /// pushed into the closing sheet — it is dropped with its file.
    @Test func aPhotographLandingDuringCloseIsDropped() async throws {
        let screen = try await open()
        screen.camera.debugTapShutter()
        screen.camera.debugTapClose()
        try await settle(for: 10) { !screen.camera.isBusy }
        try #require(!screen.camera.isBusy)
        #expect(screen.handed.editors == 0)
        #expect(!screen.folder.files.contains { $0.pathExtension == "jpg" }, "its file went too")
    }

    /// ⚠️ Back from another screen with the Filters band still open, the
    /// cards go on following the live frame.
    ///
    /// ⚠️ **THE CAMERA REALLY LEAVES FIRST.** A push and a pop in the same turn
    /// never took the camera off screen: it never disappeared, its timer was
    /// never stopped, and the test passed with the restart deleted.
    @Test func theFilterCardsStayLiveAfterComingBack() async throws {
        let screen = try await open()
        screen.camera.debugSelector.debugTap(CaptureOption.filters.rawValue)
        try await settle { screen.camera.debugCardRefreshes > 0 }
        screen.navigation.pushViewController(UIViewController(), animated: false)
        try await settle { screen.camera.viewIfLoaded?.window == nil }
        try #require(screen.camera.viewIfLoaded?.window == nil, "the camera is off screen")
        let away = screen.camera.debugCardRefreshes
        try await Task.sleep(for: .seconds(1.1))
        #expect(screen.camera.debugCardRefreshes == away, "the cards rest while the camera is away")
        screen.navigation.popViewController(animated: false)
        try await settle { screen.camera.viewIfLoaded?.window != nil }
        try #require(screen.navigation.topViewController === screen.camera)
        #expect(screen.camera.openOption == .filters, "the band is still open")
        let before = screen.camera.debugCardRefreshes
        // ⚠️ SETTLED, NOT SLEPT. The cards refresh on a 0.5s timer and each
        // refresh is an asynchronous snapshot, so "two more within 1.6s" holds
        // only on an idle machine: on the CI runner, with 68 suites sharing the
        // process, the second one landed late and this read 3 against 4 —
        // twice, on develop (2026-09-19) and on an unrelated PR. What the test
        // is about is that the timer RUNS again after the return, and a wait
        // for the count says exactly that without betting on the cadence.
        try await settle { screen.camera.debugCardRefreshes >= before + 2 }
        #expect(screen.camera.debugCardRefreshes >= before + 2, "the cards are redrawn from the live frame")
    }

    /// ⚠️ The header is `(flip)(flash) ---- [Next]`: Cancel is gone, and the
    /// flip and the flash are two items, each in a bubble of its own — never
    /// one shared platter. Both go while a clip records or a countdown runs,
    /// and come back as fresh items under the same identifiers.
    @Test func theHeaderHoldsTheFlipAndTheFlashInTwoBubbles() async throws {
        let screen = try await open()
        let camera = screen.camera
        let leading = try #require(camera.navigationItem.leftBarButtonItems)
        #expect(leading.map(\.identifier) == [CaptureViewController.flipItemID, CaptureViewController.flashItemID],
                "the flip, then the flash: \(leading.map(\.identifier))")
        #expect(leading.allSatisfy { !$0.sharesBackground }, "each in a bubble of its own")
        #expect(leading.allSatisfy { $0.customView == nil && $0.image != nil }, "two plain glass items")
        let everyItem = leading + (camera.navigationItem.rightBarButtonItems ?? []) + (camera.toolbarItems ?? [])
        #expect(!everyItem.contains { $0.title == "Cancel" }, "Cancel is gone")
        #expect(camera.navigationItem.rightBarButtonItems?.map(\.identifier) == [CaptureViewController.closeItemID],
                "only the close button on the right before a clip")

        camera.debugBeginHold()
        try await settle { camera.isRecording }
        #expect(camera.navigationItem.leftBarButtonItems?.isEmpty ?? true, "away while a clip records")
        try await Task.sleep(for: .milliseconds(400))
        camera.debugEndHold()
        try await settle { camera.take.clips.count == 1 && !camera.isRecording }
        let back = try #require(camera.debugFlipItem)
        #expect(back !== leading[0], "a fresh item when it comes back")
        #expect(camera.debugFlashItem != nil)
        #expect(camera.debugNextIsShowing, "and Next on the right")

        camera.debugSelector.debugTap(CaptureOption.timer.rawValue)
        camera.debugTimerRow.debugPick(.three)
        camera.debugTapShutter()
        #expect(camera.navigationItem.leftBarButtonItems?.isEmpty ?? true, "away while a countdown runs")
        camera.debugTapShutter()
        try await settle { camera.debugFlipItem != nil }
        #expect(camera.debugFlipItem != nil && camera.debugFlashItem != nil)
    }

    /// ⚠️ The flash and the flip act from the header: the flash cycles
    /// Auto → On → Off with its icon and its spoken name following, and is
    /// disabled on a camera with no flash; the flip turns the camera.
    @Test func theFlashAndTheFlipActFromTheHeader() async throws {
        let screen = try await open()
        let camera = screen.camera
        func tap(_ item: UIBarButtonItem?) throws {
            let action = try #require(item?.primaryAction, "the item acts")
            action.performWithSender(nil, target: nil)
        }
        for mode in CaptureFlashMode.allCases {
            #expect(UIImage.symbol(named: mode.symbolName) != nil, "\(mode.symbolName) exists at runtime")
        }
        #expect(camera.flashSymbol == "core.bolt.slash.fill")
        #expect(camera.debugFlashItem?.accessibilityLabel == "Flash, off")
        try tap(camera.debugFlashItem)
        #expect(camera.settings.flash == .auto)
        #expect(camera.flashSymbol == "core.bolt.auto.fill")
        #expect(camera.debugFlashItem?.accessibilityLabel == "Flash, auto")
        try tap(camera.debugFlashItem)
        #expect(camera.settings.flash == .on)
        #expect(camera.flashSymbol == "core.bolt.fill")
        try tap(camera.debugFlashItem)
        #expect(camera.settings.flash == .off)

        try tap(camera.debugFlipItem)
        try await settle { screen.source.position == .front }
        #expect(screen.source.position == .front, "the flip turns the camera")
        try await settle { camera.debugFlashItem?.isEnabled == false }
        #expect(camera.debugFlashItem?.isEnabled == false, "no flash on the front camera")
        #expect(camera.debugFlashItem?.accessibilityLabel == "Flash, unavailable")
        try tap(camera.debugFlipItem)
        try await settle { screen.source.position == .back }
        try await settle { camera.debugFlashItem?.isEnabled == true }
        #expect(camera.debugFlashItem?.isEnabled == true)
    }

    /// ⚠️ The toolbar is `---- [selector]` and the close button is the
    /// header's trailing item (26 September 2026: "[rotation][flash] ———
    /// [croix]" on top, the options on the right below). The options sit at
    /// their OWN width at the toolbar's trailing end, the flexible space takes
    /// the slack. Fresh items under stable identifiers at every hand-over;
    /// away (the toolbar staying up) while a clip records.
    @Test func theToolbarIsTheSelectorAndTheCloseButtonIsInTheHeader() async throws {
        let screen = try await open()
        let camera = screen.camera
        try await settle { camera.toolbarItems?.count == 2 }
        #expect(!screen.navigation.isToolbarHidden)
        let items = try #require(camera.toolbarItems)
        #expect(items.count == 2)
        #expect(items[1].customView === camera.debugSelector)
        #expect(items[1].identifier == CaptureViewController.optionsItemID)
        #expect(!items.contains { $0.identifier == CaptureViewController.closeItemID }, "the close button left the toolbar")
        let close = try #require(camera.navigationItem.rightBarButtonItems?.first)
        #expect(close.identifier == CaptureViewController.closeItemID, "the header's trailing edge")
        #expect(close.image == BarItems.glyph(AppSymbol.closeMark.image(role: .overMedia)))
        #expect(close.tintColor == .systemRed, "the one red control on the screen")
        #expect(!close.sharesBackground, "a bubble of its own")
        #expect(camera.debugSelector.hosting == .platter, "the toolbar supplies the glass")

        screen.window.layoutIfNeeded()
        let share = try #require(camera.debugBarShare)
        #expect(abs(share.selector - share.selectorWants) < 0.5, "the options at their own width: \(share)")
        #expect(share.available - share.selector > 1, "slack left to the flexible space: \(share)")
        let selectorFrame = camera.debugSelector.convert(camera.debugSelector.bounds, to: nil)
        #expect(selectorFrame.midX > screen.window.bounds.midX, "the options trail: \(selectorFrame)")
        #expect(selectorFrame.maxX <= screen.window.bounds.maxX)

        camera.debugBeginHold()
        #expect(camera.toolbarItems?.isEmpty == true, "away while recording")
        #expect(camera.navigationItem.rightBarButtonItems?.isEmpty ?? true, "the close button too")
        #expect(!screen.navigation.isToolbarHidden, "the toolbar itself stays, and the shutter with it")
        camera.debugEndHold()
        try await settle { camera.take.clips.count == 1 && !camera.isRecording }
        let back = try #require(camera.toolbarItems)
        #expect(back.count == 2)
        #expect(back[1] !== items[1], "fresh items, never the old ones re-handed")
        #expect(back[1].identifier == items[1].identifier)
        let trailing = camera.navigationItem.rightBarButtonItems ?? []
        // The order beside "Next" is `nextIsInTheHeaderAndUndoIsRightOfTheShutter`'s.
        #expect(trailing.first?.identifier == CaptureViewController.closeItemID,
                "the close button back at the edge: \(trailing.map(\.identifier))")
    }

    /// ⚠️ Where the bar cannot give the options their own width, they take
    /// what the bar leaves — no more, so nothing is swept into a `•••` —
    /// never less than one bubble, and they scroll what they cannot show.
    @Test func aNarrowBarCapsTheOptionsAndTheyScroll() async throws {
        let screen = try await open(size: CGSize(width: 180, height: 667))
        let camera = screen.camera
        try await settle { camera.toolbarItems?.count == 2 }
        screen.window.layoutIfNeeded()
        let share = try #require(camera.debugBarShare)
        #expect(share.selector < share.selectorWants - 1, "capped: \(share)")
        #expect(abs(share.selector - share.available) < 0.5, "at what the bar leaves")
        #expect(share.selector >= share.floor - 0.5, "never less than one bubble")
        #expect(abs(camera.debugSelector.frame.width - camera.debugHeldSelectorWidth) < 0.5, "held to it")
        #expect(camera.debugSelector.window != nil, "on screen")
        func scroller(in view: UIView) -> UIScrollView? {
            (view as? UIScrollView) ?? view.subviews.lazy.compactMap(scroller(in:)).first
        }
        let strip = try #require(scroller(in: camera.debugSelector))
        #expect(strip.contentSize.width > strip.bounds.width + 1, "the rest scrolls: \(strip.contentSize.width) in \(strip.bounds.width)")
    }

    /// A bar that narrows keeps the options at their own width while they
    /// still fit — the close button no longer shares the toolbar with them.
    @Test func aBarThatNarrowsKeepsTheOptionsWhole() async throws {
        let screen = try await open(size: CGSize(width: 312, height: 667))
        let camera = screen.camera
        try await settle { camera.toolbarItems?.count == 2 }
        screen.window.layoutIfNeeded()
        let wide = try #require(camera.debugBarShare)
        #expect(abs(wide.selector - wide.selectorWants) < 0.5, "room to spare: \(wide)")

        screen.window.frame.size.width = 282
        try await settle {
            screen.window.layoutIfNeeded()
            return camera.navigationController?.toolbar.bounds.width == 282
        }
        for _ in 0..<5 {
            screen.window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(50))
        }
        let narrow = try #require(camera.debugBarShare)
        #expect(abs(narrow.selector - narrow.selectorWants) < 0.5, "the options still at their own width: \(narrow)")
        #expect(camera.debugSelector.window != nil, "on screen")
    }

    /// ⚠️ On an SE's bar the two never overrun it: at every step of a
    /// recorded sequence — open, record, flash, flip, an option — each is the
    /// width it is held to and both are on screen (an item swept into a `•••`
    /// is not). The editor's own assertion.
    @Test func theSEsNarrowBarNeverCollapses() async throws {
        let screen = try await open(size: CGSize(width: 375, height: 667))
        let camera = screen.camera
        func held(_ step: String) {
            screen.window.layoutIfNeeded()
            let held = camera.debugHeldSelectorWidth
            #expect(abs(camera.debugSelector.frame.width - held) < 0.5, "\(step): options \(camera.debugSelector.frame.width) vs \(held)")
            #expect(camera.debugSelector.window != nil, "\(step): on screen")
            // ⚠️ IN A WINDOW IS NOT ON SCREEN: a selector held 200pt too wide
            // kept both views in the window and passed. Where they stand says it.
            let options = camera.debugSelector.convert(camera.debugSelector.bounds, to: nil)
            #expect(options.minX >= 0 && options.maxX <= screen.window.bounds.maxX, "\(step): the options inside the bar: \(options)")
        }
        func tap(_ item: UIBarButtonItem?) {
            item?.primaryAction?.performWithSender(nil, target: nil)
        }
        try await settle { camera.toolbarItems?.count == 2 }
        held("opened")
        try await record(screen, seconds: 0.6)
        try await settle { camera.toolbarItems?.count == 2 }
        held("after a clip")
        tap(camera.debugFlashItem)
        held("flash")
        tap(camera.debugFlipItem)
        try await settle { screen.source.position == .front }
        held("front camera")
        camera.debugSelector.debugTap(CaptureOption.timer.rawValue)
        held("timer open")
        camera.debugSelector.debugTap(CaptureOption.timer.rawValue)
        held("timer closed")
    }

    // MARK: - End to end, through the builder

    private actor RecordingComposer: PostComposing {
        private(set) var media: [ComposeMedia] = []

        func publish(media: [ComposeMedia], caption: String, as author: AuthorSummary?) async throws -> FeedEntry {
            self.media = media
            let by = author ?? AuthorSummary(id: ProfileID("me"), handle: "me", displayName: "Me", avatarURL: nil)
            return FeedEntry(
                post: Post(id: PostID("new"), authorID: by.id, caption: caption, attachments: [], publishedAt: Date()),
                author: by
            )
        }
    }

    private final class NoTextPosts: TextPostScreenBuilding {
        func makeTextPostScreen(publisher: any TextPostPublishing) -> UIViewController { UIViewController() }
    }

    /// "+" → Camera: full screen (#1904); a photograph goes to the editor,
    /// Next to the finalisation screen, and Post publishes the picture.
    @Test func theCameraPublishesAPhotographThroughTheEditorAndFinalisation() async throws {
        let composer = RecordingComposer()
        let builder = UploadFeatureBuilder(testing: composer, textPostScreens: { NoTextPosts() })
        let navigation = try #require(builder.makeCameraViewController() as? UINavigationController)
        #expect(navigation.modalPresentationStyle == .fullScreen)
        let camera = try #require(navigation.viewControllers.first as? CaptureViewController)
        #expect(camera.navigationItem.leftBarButtonItems?.map(\.identifier) == [CaptureViewController.flipItemID, CaptureViewController.flashItemID],
                "the flip and the flash, ready before the stack reads the header")

        Self.closeOpened()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = navigation
        window.isHidden = false
        // Hidden, the camera disappears and stops — see `opened`.
        defer { window.isHidden = true }
        try await settle { camera.authorization != nil }
        try await settle { camera.debugLiveView.debugFrameStats.drawn > 0 }
        camera.debugTapShutter()
        try await settle { navigation.topViewController is MediaEditorViewController }
        let editor = try #require(navigation.topViewController as? MediaEditorViewController)
        // ⚠️ THE EDITOR READS THE CAPTURES. Handed the device library instead it
        // draws nothing — and this test stayed GREEN through that break, because
        // the finalisation screen, which publishes, still read the captures.
        #expect(editor.library === camera.captures, "the editor asks the library that holds the photograph")
        let page = await editor.library.thumbnail(for: try #require(editor.items.first).id, size: CGSize(width: 90, height: 160))
        #expect(page != nil, "and gets it")
        editor.debugTapNext()
        try await settle { navigation.topViewController is NewPostViewController }
        let finalisation = try #require(navigation.topViewController as? NewPostViewController)
        finalisation.debugTapPost()
        var published: [ComposeMedia] = []
        for _ in 0..<1000 where published.isEmpty {
            published = await composer.media
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(published.count == 1)
        if case .image = published.first {} else { Issue.record("published \(published)") }
    }

    /// ⚠️ The builder has both screens a capture goes to — the editor and the
    /// finalisation screen — hold its file.
    @Test func theEditorAndTheFinalisationScreenHoldTheCapturesFile() async throws {
        let builder = UploadFeatureBuilder(testing: RecordingComposer(), textPostScreens: { NoTextPosts() })
        let navigation = try #require(builder.makeCameraViewController() as? UINavigationController)
        let camera = try #require(navigation.viewControllers.first as? CaptureViewController)
        Self.closeOpened()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = navigation
        window.isHidden = false
        // Hidden, the camera disappears and stops — see `opened`.
        defer { window.isHidden = true }
        try await settle { camera.authorization != nil }
        try await settle { camera.debugLiveView.debugFrameStats.drawn > 0 }
        camera.debugTapShutter()
        try await settle { navigation.topViewController is MediaEditorViewController }
        let editor = try #require(navigation.topViewController as? MediaEditorViewController)
        let item = try #require(editor.items.first)
        let url = try #require(camera.captures.url(for: item.id))
        #expect(camera.captures.holderCount(of: url) == 1, "the editor holds it")
        editor.debugTapNext()
        try await settle { navigation.topViewController is NewPostViewController }
        #expect(camera.captures.holderCount(of: url) == 2, "and so does the finalisation screen")
    }

    /// ⚠️ The camera zone's foot is rounded like the top of its container:
    /// the radius UIKit answers for the zone's concentric top corners — in the
    /// app, the sheet's — is the one its foot wears. (A test host cannot
    /// present a sheet, so the container here is given a radius of its own.)
    @Test func theCameraZonesFootIsRoundedLikeItsContainersTop() async throws {
        let screen = try await open()
        screen.navigation.view.cornerConfiguration = .uniformCorners(radius: .fixed(44))
        try await settle {
            screen.window.setNeedsLayout()
            screen.window.layoutIfNeeded()
            screen.camera.view.setNeedsLayout()
            screen.camera.view.layoutIfNeeded()
            return screen.camera.sheetRadius > CaptureViewController.cornerFloor
        }
        let corners = screen.camera.debugPreviewCorners
        #expect(abs(corners.top - 44) < 0.5, "the container's radius, read through the concentric top: \(corners)")
        #expect(abs(corners.bottom - corners.top) < 0.5, "and the foot wears it: \(corners)")
    }

    /// ⚠️ What a flip turns — the picture itself — wears the zone's corners,
    /// all four, and clips to them: turned in 3D away from the sheet's edge,
    /// square corners were what the author saw.
    @Test func whatAFlipTurnsWearsTheZonesCorners() async throws {
        let screen = try await open()
        screen.navigation.view.cornerConfiguration = .uniformCorners(radius: .fixed(44))
        try await settle {
            screen.window.setNeedsLayout()
            screen.window.layoutIfNeeded()
            screen.camera.view.setNeedsLayout()
            screen.camera.view.layoutIfNeeded()
            return screen.camera.sheetRadius > CaptureViewController.cornerFloor
        }
        let picture = try #require(screen.camera.debugFlippingView)
        #expect(picture.clipsToBounds)
        #expect(screen.camera.debugLiveView.isDescendant(of: picture), "the picture is inside what turns")
        for corner: UIRectCorner in [.topLeft, .topRight, .bottomLeft, .bottomRight] {
            #expect(abs(picture.effectiveRadius(corner: corner) - screen.camera.sheetRadius) < 0.5, "corner \(corner.rawValue)")
        }
    }

    /// ⚠️ At every angle of the turn, all four corners of the turning
    /// pictures stay inside the zone — none is cut square by its edge — on
    /// the 18 Pro's zone and the SE's.
    @Test func theTurnNeverOutgrowsTheZone() {
        for size in [CGSize(width: 402, height: 700), CGSize(width: 375, height: 560)] {
            for degrees in stride(from: -90.0, through: 90.0, by: 5.0) {
                let turn = CaptureViewController.turn(degrees * .pi / 180, width: size.width)
                for (x, y) in [(-1.0, -1.0), (1.0, -1.0), (-1.0, 1.0), (1.0, 1.0)] {
                    let px = x * size.width / 2, py = y * size.height / 2
                    // A point through the matrix, row-vector convention, then divided by w.
                    let w = px * turn.m14 + py * turn.m24 + turn.m44
                    let sx = (px * turn.m11 + py * turn.m21 + turn.m41) / w
                    let sy = (px * turn.m12 + py * turn.m22 + turn.m42) / w
                    #expect(abs(sx) <= size.width / 2 + 0.01 && abs(sy) <= size.height / 2 + 0.01,
                            "\(size) at \(degrees)°: corner (\(x), \(y)) lands at (\(sx), \(sy))")
                }
            }
        }
    }

    // MARK: - Next in the header, undo beside the shutter

    /// ⚠️ Next is the header's trailing item — `[Cancel] ---- [Next]`,
    /// prominent, as the picker's and the editor's — from the first clip on.
    /// Undo sits to the RIGHT of the shutter, and the library shortcut stays
    /// at its LEFT, beside the take: the row reads, and VoiceOver reads it,
    /// library, shutter, undo.
    @Test func nextIsInTheHeaderAndUndoIsRightOfTheShutter() async throws {
        let screen = try await open()
        #expect(screen.camera.navigationItem.leftBarButtonItems?.count == 2, "the flip and the flash on the leading side")
        #expect(!screen.camera.debugNextIsShowing, "no Next before a clip")
        try await record(screen, seconds: 0.6)

        let next = try #require(screen.camera.debugNextItem)
        #expect(screen.camera.navigationItem.rightBarButtonItems?.map(\.identifier)
                    == [CaptureViewController.closeItemID, CaptureViewController.nextItemID],
                "the close button at the trailing edge, Next inboard of it")
        #expect(next.title == "Next")
        #expect(next.style == .done, "prominent")
        #expect(next.isEnabled)
        #expect(screen.camera.debugUndoIsShowing)
        #expect(screen.camera.debugLibraryIsShowing, "the library stays beside a take")

        screen.camera.view.layoutIfNeeded()
        let shutter = screen.camera.shutter.frame
        let undo = screen.camera.debugUndoFrame
        let library = screen.camera.debugLibraryFrame
        #expect(undo.minX > shutter.maxX, "undo right of the shutter: \(undo) vs \(shutter)")
        #expect(library.maxX < shutter.minX, "the library left of it: \(library)")
        #expect(abs(undo.midY - shutter.midY) < 0.5 && abs(library.midY - shutter.midY) < 0.5, "one row")
        #expect(undo.maxX <= screen.camera.view.bounds.maxX, "on screen")

        // The library opens from beside a take, and the take waits under it.
        let clips = screen.camera.take.clips
        screen.camera.debugTapLibrary()
        #expect(screen.handed.pickers == 1)
        #expect(screen.camera.take.clips == clips)
    }

    /// Next leaving keeps the close button's item (#2331): an unchanged ✕
    /// re-minted beside it was blurred out and back by the bar.
    @Test func theCloseButtonStaysAsNextLeaves() async throws {
        let screen = try await open()
        try await record(screen, seconds: 0.6)
        try #require(screen.camera.debugNextIsShowing)
        let close = try #require(
            screen.camera.navigationItem.rightBarButtonItems?.first { $0.identifier == CaptureViewController.closeItemID }
        )
        screen.camera.debugTapUndo()
        screen.camera.debugTapUndo()
        try await settle { screen.camera.take.clips.isEmpty && !screen.camera.debugNextIsShowing }
        let trailing = screen.camera.navigationItem.rightBarButtonItems ?? []
        #expect(trailing.map(\.identifier) == [CaptureViewController.closeItemID])
        #expect(trailing.first === close, "the close button was minted anew as Next left")
    }

    /// ⚠️ Next is disabled while the take is joined, and gone — with undo and
    /// the library — while a clip records or a countdown runs. Each time it
    /// comes back it is a FRESH item under the same identifier; while it
    /// stays it is the same one.
    @Test func nextIsDisabledWhileJoiningAndGoneWhileRecordingOrCounting() async throws {
        let screen = try await open()
        try await record(screen, seconds: 0.6)
        let first = try #require(screen.camera.debugNextItem)

        screen.camera.debugBeginHold()
        try await settle { screen.camera.isRecording }
        #expect(!screen.camera.debugNextIsShowing, "gone while a clip records")
        #expect(!screen.camera.debugUndoIsShowing)
        #expect(!screen.camera.debugLibraryIsShowing)
        try await Task.sleep(for: .milliseconds(500))
        screen.camera.debugEndHold()
        try await settle { screen.camera.take.clips.count == 2 && !screen.camera.isRecording }

        let second = try #require(screen.camera.debugNextItem)
        #expect(second !== first, "a fresh item each time it arrives")
        #expect(second.identifier == CaptureViewController.nextItemID && first.identifier == second.identifier)

        screen.camera.debugSelector.debugTap(CaptureOption.timer.rawValue)
        screen.camera.debugTimerRow.debugPick(.three)
        screen.camera.debugTapShutter()
        #expect(!screen.camera.isRecording, "counting down")
        #expect(!screen.camera.debugNextIsShowing, "gone while a countdown runs")
        screen.camera.debugTapShutter()
        try await settle { screen.camera.debugNextIsShowing }

        let third = try #require(screen.camera.debugNextItem)
        screen.camera.debugTapNext()
        #expect(screen.camera.debugNextItem === third, "the same item while it stays")
        #expect(!third.isEnabled, "disabled while the take is joined")
        try await settle(for: 10) { screen.handed.editors == 1 }
        #expect(screen.handed.editors == 1)
    }
}
