@preconcurrency import AVFoundation
import Synchronization
import UIKit

/// The device's cameras, through AVFoundation.
///
/// ⚠️ **VERIFIABLE ON A PHONE ONLY.** A simulator exposes no capture device at
/// all (see `CaptureSource`), so every line below compiles in CI and runs
/// nowhere but on hardware; `SimulatedCaptureSource` is what the suite and the
/// simulator drive. What is written here follows Apple's documented contracts
/// and says so where it leans on one.
///
/// ⚠️ **THE SESSION IS CONFIGURED AND STARTED OFF THE MAIN THREAD**, on one
/// serial queue: `startRunning()` and `commitConfiguration()` are documented as
/// blocking, and on the main thread they land as a hitch in the sheet's
/// presentation — the note the deleted `CameraViewController` carried.
///
/// ⚠️ **THE PREVIEW HAS TWO PATHS AND ONLY PAYS FOR THE ONE IT SHOWS.** With no
/// look chosen, `AVCaptureVideoPreviewLayer` draws the camera in the render
/// server, at no cost to this process; the video data output's connection is
/// switched OFF (`feed.wantsFrames`). Only a look — or the filter row, whose
/// cards show the live frame — turns it on, and then every frame goes through
/// `CaptureLiveView`'s Core Image → Metal path.
///
/// ⚠️ **THE VIRTUAL MULTI-CAMERA IS PREFERRED**, so zoom crosses from the
/// ultra-wide to the wide to the telephoto as one continuous factor and the
/// device switches lenses itself at `virtualDeviceSwitchOverVideoZoomFactors`
/// — the lens chips are those switch-over points, in display terms.
@MainActor
final class AVCaptureSource: CaptureSource {
    let feed = CaptureFrameFeed()
    private let engine: AVCaptureEngine
    private let previewView = CapturePreviewLayerView()

    /// Whether any camera exists — see `makeCaptureSource()`.
    /// ⚠️ **WHETHER THE ENGINE CAN INSTALL A CAMERA — THE SAME QUESTION ITS
    /// `installable(preferring:)` ANSWERS.** It asked a looser one (any
    /// wide-angle or external camera), so a device whose only camera the
    /// engine could not install got a session with no video input — and a
    /// shutter tap then raised in `capturePhoto`.
    static var hasAnyCamera: Bool { AVCaptureEngine.installable(preferring: .back) != nil }

    init() {
        engine = AVCaptureEngine(feed: feed)
        previewView.previewLayer.session = engine.session
        previewView.previewLayer.videoGravity = .resizeAspectFill
        engine.onOpened = { [weak self] host in
            Task { @MainActor in self?.onRecordingOpened?(host) }
        }
    }

    var filmsToSound = false { didSet { engine.filmsToSound = filmsToSound } }
    var recordsVoice = true { didSet { engine.recordsVoice = recordsVoice } }
    var onRecordingOpened: (@MainActor (CMTime) -> Void)?

    func authorize() async -> CaptureAuthorization {
        // No camera is not a refusal: nothing in Settings would change it.
        guard Self.hasAnyCamera else { return .unavailable }
        var video = AVCaptureDevice.authorizationStatus(for: .video)
        if video == .notDetermined {
            video = await AVCaptureDevice.requestAccess(for: .video) ? .authorized : .denied
        }
        guard video == .authorized else { return .denied }
        var audio = AVCaptureDevice.authorizationStatus(for: .audio)
        if audio == .notDetermined {
            audio = await AVCaptureDevice.requestAccess(for: .audio) ? .authorized : .denied
        }
        // ⚠️ A REFUSED MICROPHONE IS NOT A REFUSED CAMERA. Clips are then
        // silent, which is still a video the author can post.
        engine.includesAudio = audio == .authorized
        return .authorized(microphone: audio == .authorized)
    }

    func start() {
        engine.start { [weak self] snapshot in
            Task { @MainActor in self?.adopt(snapshot) }
        }
    }

    func stop() { engine.stop() }

    var plainPreview: UIView? { previewView }

    private(set) var position: CapturePosition = .back
    private(set) var lenses: [CaptureLens] = [CaptureLens(factor: 1)]
    private(set) var zoomRange: ClosedRange<CGFloat> = 1...1
    private(set) var zoom: CGFloat = 1
    private(set) var hasFlash = false
    /// Device zoom factor for display factor 1 — 2 on a phone with an
    /// ultra-wide, where the virtual device's factor 1 IS the ultra-wide.
    private var displayScale: CGFloat = 1

    var onStateChange: (() -> Void)?

    /// The coordinator the PREVIEW is turned by — built here, on the main
    /// actor, with the preview layer itself.
    ///
    /// ⚠️ **A COORDINATOR WITHOUT A LAYER ANSWERS 0° FOR THE PREVIEW, BY
    /// CONTRACT.** The iOS 27 header on `initWithDevice:previewLayer:`: "If nil,
    /// the coordinator will return 0 degrees of rotation for horizon-level
    /// preview." The first version built only the engine's layer-less one and
    /// applied its preview angle — so on every phone the plain preview was
    /// set to 0°, the sensor's landscape, inside a portrait window: sideways.
    /// The engine keeps its own coordinator for the CAPTURE angle, which needs
    /// no layer.
    ///
    /// ⚠️ **OBSERVED, NOT READ ONCE.** The angle changes with the interface
    /// (this target allows landscape) and is 0 while the layer is outside a
    /// view hierarchy; the header says it is key-value observable "and
    /// delivers updates on the main queue". A flip replaces the coordinator,
    /// because it is keyed on the device.
    private var previewRotation: AVCaptureDevice.RotationCoordinator?
    private var previewRotationObservation: NSKeyValueObservation?

    private func adopt(_ snapshot: AVCaptureEngine.Snapshot) {
        defer { onStateChange?() }
        hasReported = true
        position = snapshot.position
        displayScale = snapshot.displayScale
        lenses = snapshot.lensFactors.map(CaptureLens.init(factor:))
        zoomRange = snapshot.zoomRange
        zoom = snapshot.zoom
        hasFlash = snapshot.hasFlash
        followPreviewRotation(of: snapshot.deviceID)
    }

    private func followPreviewRotation(of deviceID: String?) {
        guard let deviceID, previewRotation?.device?.uniqueID != deviceID,
              let device = AVCaptureDevice(uniqueID: deviceID) else { return }
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewView.previewLayer)
        previewRotation = coordinator
        previewRotationObservation = Self.observePreviewAngle(of: coordinator) { [weak self] angle in
            self?.applyPreviewAngle(angle)
        }
    }

    /// ⚠️ **THE KVO HANDLER IS FORMED HERE, IN A NONISOLATED FUNCTION, AND HOPS
    /// TO THE MAIN ACTOR ITSELF.** Updates are documented to arrive on the main
    /// queue, but a closure formed inside this `@MainActor` type would carry a
    /// runtime isolation check, and the day one arrived elsewhere it would trap
    /// (`dispatch_assert_queue_fail`, the PhotoKit incident twice over).
    private nonisolated static func observePreviewAngle(
        of coordinator: AVCaptureDevice.RotationCoordinator,
        apply: @escaping @MainActor @Sendable (CGFloat) -> Void
    ) -> NSKeyValueObservation {
        coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { coordinator, _ in
            let angle = coordinator.videoRotationAngleForHorizonLevelPreview
            Task { @MainActor in apply(angle) }
        }
    }

    /// The preview's angle, on both of the preview's paths: the plain layer,
    /// and the video data output the drawn preview and the filter cards read.
    private func applyPreviewAngle(_ angle: CGFloat) {
        engine.setPreviewAngle(angle)
        guard let connection = previewView.previewLayer.connection,
              connection.isVideoRotationAngleSupported(angle) else { return }
        connection.videoRotationAngle = angle
    }

    func flip() async {
        adopt(await engine.flip())
    }

    /// Whether a snapshot has told this side the camera's numbers yet.
    private var hasReported = false

    /// ⚠️ **THE ENGINE CONVERTS, ON ITS QUEUE, WITH THE CAMERA IT IS ON.** This
    /// used to multiply by `displayScale` here, which is the camera of the
    /// last snapshot: before the first one it was 1 — and device factor 1 is
    /// the ULTRA-WIDE on a triple-camera phone — and during a flip it was the
    /// other camera's. The engine answers with the zoom it applied, which is
    /// what the chips then show.
    func setZoom(_ factor: CGFloat, smoothly: Bool) {
        if hasReported { zoom = min(max(factor, zoomRange.lowerBound), zoomRange.upperBound) }
        engine.setZoom(display: factor, smoothly: smoothly) { [weak self] applied in
            Task { @MainActor in
                guard let self else { return }
                self.zoom = applied
                self.onStateChange?()
            }
        }
    }

    func focus(at point: CGPoint) {
        let layerPoint = CGPoint(x: point.x * previewView.bounds.width, y: point.y * previewView.bounds.height)
        let devicePoint = previewView.previewLayer.captureDevicePointConverted(fromLayerPoint: layerPoint)
        engine.focus(at: devicePoint)
    }

    func capturePhoto(flash: CaptureFlashMode, into folder: CaptureFolder) async throws -> CapturedPhoto {
        let url = folder.newFile("capture", pathExtension: "jpg")
        return try await engine.photograph(to: url, flash: flash)
    }

    func startRecording(to url: URL, torch: Bool, limit: TimeInterval) -> CaptureClipPromise {
        engine.record(to: url, torch: torch, limit: limit)
    }

    func stopRecording() { engine.stopRecording() }

    var recordedDuration: TimeInterval { engine.recordedDuration }

    func setDeliversFrames(_ on: Bool) {
        feed.wantsFrames = on
        engine.refreshFrameDelivery()
    }
}

/// A view whose layer IS the preview layer, so it lays itself out.
@MainActor
final class CapturePreviewLayerView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer {
        // swiftlint:disable:next force_cast
        layer as! AVCaptureVideoPreviewLayer
    }
}

/// The session and everything that touches it, on its own serial queue.
///
/// ⚠️ **NONISOLATED, FOR THE TRAP `SimulatedCaptureEngine` STATES.** Every
/// closure handed to AVFoundation — the sample-buffer delegate, the photo and
/// recording delegates, the queue blocks — is formed in here. A delegate
/// written as a `@MainActor` type compiles and traps on the first callback.
final class AVCaptureEngine: NSObject, @unchecked Sendable {
    struct Snapshot: Sendable {
        var position: CapturePosition
        var displayScale: CGFloat
        var lensFactors: [CGFloat]
        var zoomRange: ClosedRange<CGFloat>
        var zoom: CGFloat
        var hasFlash: Bool
        /// The camera in use, by identifier — a `String` crosses to the main
        /// actor where a device may not, and is all the preview's rotation
        /// coordinator needs to find it again.
        var deviceID: String?
    }

    let session = AVCaptureSession()
    private let feed: CaptureFrameFeed
    private let queue = DispatchQueue(label: "capture.session")
    private let frameQueue = DispatchQueue(label: "capture.frames", qos: .userInteractive)
    private let photoOutput = AVCapturePhotoOutput()
    private let movieOutput = AVCaptureMovieFileOutput()
    private let dataOutput = AVCaptureVideoDataOutput()
    /// Touched on `queue` only.
    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private var isConfigured = false
    private var photoDelegates: [Int64: PhotoDelegate] = [:]
    /// What records a clip — the movie output, or a test's double.
    private let recorder: any CaptureMovieRecording
    /// Whether a recording has been ASKED FOR and has not finished — see
    /// `stopRecording()`. Touched on `queue` only.
    private var recordingRequested = false
    private var currentPosition: CapturePosition = .back
    /// The angle the PREVIEW is drawn at, handed down from the main actor's
    /// coordinator — see `setPreviewAngle`. 90 until it reports: a phone held
    /// upright, which is how a sheet is opened.
    private var previewAngle: CGFloat = 90
    /// Watches the current camera for a changed scene after a tap-to-focus.
    private var subjectAreaObserver: (any NSObjectProtocol)?
    /// Whether the screen wants the camera running — so a reset that arrives
    /// after `stop()` does not start a camera behind a closed sheet. Touched
    /// on `queue` only.
    private var wantsRunning = false
    private var sessionObservers: [any NSObjectProtocol] = []
    private let wantsAudio = Mutex(false)
    /// Filming to a sound the app plays (#3113), and whether the voice goes with
    /// the next clip.
    private let soundRules = Mutex((filmsToSound: false, recordsVoice: true))
    /// Told when a clip's first picture was taken, on the host clock. Set once,
    /// before anything records.
    var onOpened: (@Sendable (CMTime) -> Void)?

    var filmsToSound: Bool {
        get { soundRules.withLock { $0.filmsToSound } }
        set { soundRules.withLock { $0.filmsToSound = newValue } }
    }

    var recordsVoice: Bool {
        get { soundRules.withLock { $0.recordsVoice } }
        set { soundRules.withLock { $0.recordsVoice = newValue } }
    }

    var includesAudio: Bool {
        get { wantsAudio.withLock { $0 } }
        set { wantsAudio.withLock { $0 = newValue } }
    }

    /// `recorder` is the movie output unless a test hands in a double.
    init(feed: CaptureFrameFeed, recorder: (any CaptureMovieRecording)? = nil) {
        self.feed = feed
        self.recorder = recorder ?? MovieFileRecorder(output: movieOutput)
        super.init()
        self.recorder.onOpened = { [weak self] stamp in self?.clipOpened(at: stamp) }
        watchSession()
    }

    /// ⚠️ **A SESSION THAT DIES IS STARTED AGAIN.** A media-services reset
    /// (`AVError.mediaServicesWereReset`) stops the session for good, and the
    /// first version left the camera black until the sheet was closed and
    /// opened again. An interruption — a call, another app taking the camera
    /// in Split View — ends with the session usually resuming itself; if it
    /// has not, it is started here. Both only while the screen wants a camera.
    /// Formed here, in the nonisolated engine, for the queue-trap reason.
    private func watchSession() {
        let center = NotificationCenter.default
        let restart: @Sendable (Notification) -> Void = { [weak self] _ in
            guard let self else { return }
            queue.async { [self] in
                if wantsRunning, !session.isRunning { session.startRunning() }
            }
        }
        sessionObservers = [
            center.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil) { note in
                let code = (note.userInfo?[AVCaptureSessionErrorKey] as? NSError)?.code
                guard code == AVError.mediaServicesWereReset.rawValue else { return }
                restart(note)
            },
            center.addObserver(
                forName: AVCaptureSession.interruptionEndedNotification, object: session, queue: nil, using: restart
            )
        ]
    }

    func start(_ report: @escaping @Sendable (Snapshot) -> Void) {
        queue.async { [self] in
            wantsRunning = true
            if !isConfigured {
                isConfigured = true
                configure()
            }
            if !session.isRunning { session.startRunning() }
            report(snapshot())
        }
    }

    func stop() {
        queue.async { [self] in
            wantsRunning = false
            stopRequestedRecording()
            if session.isRunning { session.stopRunning() }
        }
    }

    private func configure() {
        session.beginConfiguration()
        defer {
            session.commitConfiguration()
            adoptPhotoDimensions()
        }
        // 1080p, 16:9 — video and photographs share the frame the preview shows,
        // so the ratio's crop is the same rectangle on both.
        session.sessionPreset = .high
        // ⚠️ THE AUTHOR'S MUSIC KEEPS PLAYING. Left at its default the session
        // configures the app's audio session to interrupt every other one, so
        // opening the camera — to take a PHOTOGRAPH — stopped whatever was
        // playing. Mixed, it plays on (and is heard in a clip, as it is in the
        // room). `UISound` still never touches the audio session itself.
        //
        // ⚠️ EXCEPT WHILE FILMING TO A SOUND (#3113). The app then plays through
        // its audio session as the microphone joins it for each clip. Left to
        // configure that session, the capture session would change its category
        // under the sound, which cuts it, and out of the one mode iOS takes the
        // speaker's sound out of the microphone in (`VoiceSessionRole.filming`).
        if filmsToSound {
            session.automaticallyConfiguresApplicationAudioSession = false
        } else {
            session.configuresApplicationAudioSessionToMixWithOthers = true
        }
        // ⚠️ THE BACK CAMERA IF THERE IS ONE — NOT ONLY IF. A Mac or a Vision
        // Pro running this iPad app, or a device whose one camera faces the
        // author, has no back camera, and the first version then ran a session
        // with no video input at all.
        if let device = Self.installable(preferring: .back) { install(device) }
        // ⚠️ AND NO MICROPHONE UNTIL A CLIP RECORDS — see `attachMicrophone`.
        if session.canAddOutput(photoOutput) {
            session.addOutput(photoOutput)
            photoOutput.maxPhotoQualityPrioritization = .balanced
        }
        if session.canAddOutput(movieOutput) { session.addOutput(movieOutput) }
        dataOutput.alwaysDiscardsLateVideoFrames = true
        dataOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        dataOutput.setSampleBufferDelegate(self, queue: frameQueue)
        // ⚠️ iOS 16 LIFTED THE OLD RULE that a movie file output and a video
        // data output could not share a session; this target is iOS 26.
        if session.canAddOutput(dataOutput) { session.addOutput(dataOutput) }
        applyConnections()
    }

    /// The camera to install for `position`: that one, else the other one,
    /// else whatever the system calls its default video device.
    static func installable(preferring position: CapturePosition) -> AVCaptureDevice? {
        device(for: position) ?? device(for: position.flipped) ?? AVCaptureDevice.default(for: .video)
    }

    private static func device(for position: CapturePosition) -> AVCaptureDevice? {
        let types: [AVCaptureDevice.DeviceType] = position == .back
            ? [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera]
            : [.builtInTrueDepthCamera, .builtInWideAngleCamera]
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: types, mediaType: .video, position: position == .back ? .back : .front
        )
        // The discovery lists in the order of `deviceTypes`, most capable first.
        return discovery.devices.first
    }

    /// Installs `device` in place of the camera in use. A device facing the
    /// author is the front camera; anything else is treated as the back one.
    private func install(_ device: AVCaptureDevice) {
        guard let input = try? AVCaptureDeviceInput(device: device) else { return }
        if let videoInput { session.removeInput(videoInput) }
        guard session.canAddInput(input) else {
            if let videoInput { session.addInput(videoInput) }
            return
        }
        session.addInput(input)
        videoInput = input
        currentPosition = device.position == .front ? .front : .back
        // ⚠️ NO COORDINATOR OF ITS OWN: every output takes the preview's angle
        // (`applyConnections`), from the main actor's coordinator, which knows
        // the layer — `AVCaptureSource.followPreviewRotation`.
        // Start on the wide lens, which is display factor 1.
        if (try? device.lockForConfiguration()) != nil {
            device.videoZoomFactor = Self.displayScale(of: device)
            if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
            device.unlockForConfiguration()
        }
        watchSubjectArea(of: device)
    }

    /// The largest photograph the active format offers.
    ///
    /// ⚠️ **AFTER THE COMMIT, AND ONLY ONCE THE OUTPUT IS CONNECTED.** The
    /// preset picks the device's format at `commitConfiguration()`, and
    /// `maxPhotoDimensions` raises an exception for any size the ACTIVE format
    /// does not list — so read inside the configuration block it could name a
    /// size from the format being replaced, on a camera just switched to.
    private func adoptPhotoDimensions() {
        guard photoOutput.connection(with: .video) != nil,
              let largest = videoInput?.device.activeFormat.supportedMaxPhotoDimensions
                  .max(by: { $0.width * $0.height < $1.width * $1.height })
        else { return }
        photoOutput.maxPhotoDimensions = largest
    }

    /// Mirroring follows what the author SAW: a front-camera capture keeps the
    /// reflection the preview showed, the social cameras' convention.
    ///
    /// ⚠️ **THE DATA OUTPUT TAKES THE PREVIEW'S ANGLE — AND SO, NOW, DO THE
    /// FILES.** Its frames ARE a preview — the drawn look and the filter cards.
    /// Given the capture angle, which follows gravity rather than the
    /// interface, they turned a quarter and were cropped by the aspect fill
    /// whenever the phone was held sideways over a portrait screen.
    private func applyConnections() {
        let mirrored = currentPosition == .front
        // ⚠️ **ONE ANGLE FOR EVERYTHING: THE ONE THE AUTHOR SEES.** Files used
        // to take the gravity-level CAPTURE angle while the preview and the
        // ratio's window took the interface's. Under Portrait Orientation Lock
        // with the phone held sideways, the window framed a portrait 9:16 of a
        // picture that was written LANDSCAPE, and the 9:16 crop computed from
        // the file kept a sliver 0.32 of its width wide. A capture now has the
        // orientation of the frame the author framed it in; where the
        // interface does rotate, the two angles agree anyway.
        let outputs: [(AVCaptureOutput, CGFloat)] = [
            (photoOutput, previewAngle), (movieOutput, previewAngle), (dataOutput, previewAngle)
        ]
        for (output, angle) in outputs {
            guard let connection = output.connection(with: .video) else { continue }
            if connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = mirrored
            }
        }
        dataOutput.connection(with: .video)?.isEnabled = feed.wantsFrames
    }

    /// Display factor 1 in device terms: the first switch-over when the virtual
    /// device starts on an ultra-wide.
    private static func displayScale(of device: AVCaptureDevice) -> CGFloat {
        let startsWide = device.constituentDevices.first?.deviceType == .builtInUltraWideCamera
        guard startsWide, let first = device.virtualDeviceSwitchOverVideoZoomFactors.first else { return 1 }
        return CGFloat(truncating: first)
    }

    private func snapshot() -> Snapshot {
        guard let device = videoInput?.device else {
            return Snapshot(
                position: currentPosition, displayScale: 1, lensFactors: [1],
                zoomRange: 1...1, zoom: 1, hasFlash: false, deviceID: nil
            )
        }
        let scale = Self.displayScale(of: device)
        let low = device.minAvailableVideoZoomFactor / scale
        // A cap well short of the digital maximum, where the picture is mush.
        let high = max(low, min(device.maxAvailableVideoZoomFactor, scale * 15) / scale)
        var factors = [low] + device.virtualDeviceSwitchOverVideoZoomFactors.map { CGFloat(truncating: $0) / scale }
        // The 2× the system Camera offers from the main sensor's centre.
        if !factors.contains(where: { abs($0 - 2) < 0.2 }), high >= 2, factors.contains(where: { abs($0 - 1) < 0.01 }) {
            factors.append(2)
        }
        factors = Array(Set(factors.map { ($0 * 10).rounded() / 10 })).sorted()
        return Snapshot(
            position: currentPosition, displayScale: scale, lensFactors: factors,
            zoomRange: low...high, zoom: device.videoZoomFactor / scale,
            hasFlash: device.isFlashAvailable || device.hasTorch,
            deviceID: device.uniqueID
        )
    }

    /// Turns to the other camera — the other one from the camera in use when
    /// this runs, on the queue.
    ///
    /// ⚠️ **NOT A TARGET WORKED OUT ON THE MAIN ACTOR.** The first version was
    /// handed `position.flipped`, read from a `position` that updates only once
    /// a flip has finished: two quick flips both asked for the front camera,
    /// and the second one did nothing while its animation said otherwise.
    /// Resolved here, each queued flip turns the camera the one before it left.
    func flip() async -> Snapshot {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                session.beginConfiguration()
                // Only a camera that really faces the other way: with one camera
                // there is nothing to flip to, and the one in use stays.
                if let other = Self.device(for: currentPosition.flipped) { install(other) }
                applyConnections()
                session.commitConfiguration()
                adoptPhotoDimensions()
                continuation.resume(returning: snapshot())
            }
        }
    }

    /// Zooms the camera in use to the DISPLAY factor `display`, converted with
    /// that camera's own scale here on the queue, and reports the display
    /// factor it applied.
    func setZoom(display: CGFloat, smoothly: Bool, applied: @escaping @Sendable (CGFloat) -> Void) {
        queue.async { [self] in
            guard let device = videoInput?.device, (try? device.lockForConfiguration()) != nil else { return }
            let scale = Self.displayScale(of: device)
            // The same ceiling `snapshot()` offers the author.
            let highest = min(device.maxAvailableVideoZoomFactor, scale * 15)
            let clamped = min(max(display * scale, device.minAvailableVideoZoomFactor), highest)
            if smoothly {
                device.ramp(toVideoZoomFactor: clamped, withRate: 8)
            } else {
                device.videoZoomFactor = clamped
            }
            device.unlockForConfiguration()
            applied(clamped / scale)
        }
    }

    func focus(at devicePoint: CGPoint) {
        queue.async { [self] in
            guard let device = videoInput?.device, (try? device.lockForConfiguration()) != nil else { return }
            if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.autoFocus) {
                device.focusPointOfInterest = devicePoint
                device.focusMode = .autoFocus
            }
            if device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.autoExpose) {
                device.exposurePointOfInterest = devicePoint
                device.exposureMode = .autoExpose
            }
            device.isSubjectAreaChangeMonitoringEnabled = true
            device.unlockForConfiguration()
        }
    }

    /// The angle the preview is drawn at, from the main actor's coordinator.
    func setPreviewAngle(_ angle: CGFloat) {
        queue.async { [self] in
            previewAngle = angle
            guard let connection = dataOutput.connection(with: .video),
                  connection.isVideoRotationAngleSupported(angle) else { return }
            connection.videoRotationAngle = angle
        }
    }

    /// ⚠️ **A TAP LOCKS FOCUS AND EXPOSURE ON ONE POINT — UNTIL THE SCENE
    /// CHANGES.** `focus(at:)` switches subject-area monitoring on, and the
    /// first version never listened to it: one tap and the camera held that
    /// focus and that exposure for the rest of the session, whatever it was
    /// pointed at next. When the device reports the subject area changed, the
    /// camera goes back to continuous focus and exposure on the centre, as
    /// Apple's AVCam does. On `queue`.
    private func watchSubjectArea(of device: AVCaptureDevice) {
        if let subjectAreaObserver { NotificationCenter.default.removeObserver(subjectAreaObserver) }
        subjectAreaObserver = NotificationCenter.default.addObserver(
            forName: AVCaptureDevice.subjectAreaDidChangeNotification, object: device, queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            queue.async { self.resumeContinuousFocus() }
        }
    }

    /// On `queue`.
    private func resumeContinuousFocus() {
        guard let device = videoInput?.device, (try? device.lockForConfiguration()) != nil else { return }
        let centre = CGPoint(x: 0.5, y: 0.5)
        if device.isFocusPointOfInterestSupported { device.focusPointOfInterest = centre }
        if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
        if device.isExposurePointOfInterestSupported { device.exposurePointOfInterest = centre }
        if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
        device.isSubjectAreaChangeMonitoringEnabled = false
        device.unlockForConfiguration()
    }

    deinit {
        if let subjectAreaObserver { NotificationCenter.default.removeObserver(subjectAreaObserver) }
        for observer in sessionObservers { NotificationCenter.default.removeObserver(observer) }
    }

    /// Switches the data output on or off to match `feed.wantsFrames`.
    func refreshFrameDelivery() {
        queue.async { [self] in
            dataOutput.connection(with: .video)?.isEnabled = feed.wantsFrames
        }
    }

    // MARK: - Photograph

    /// ⚠️ **NO SHUTTER SOUND OF OUR OWN.** `AVCapturePhotoOutput` plays the
    /// system's, which some regions require by law and which cannot be
    /// suppressed there; a second one would sound twice.
    func photograph(to url: URL, flash: CaptureFlashMode) async throws -> CapturedPhoto {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                applyConnections()
                // ⚠️ `capturePhoto` RAISES — an Objective-C exception, not an
                // error — without an active, enabled video connection. No camera
                // installed is a failed photograph, never a crash.
                guard let connection = photoOutput.connection(with: .video), connection.isActive, connection.isEnabled else {
                    continuation.resume(throwing: CaptureSourceError.photoFailed)
                    return
                }
                let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
                settings.maxPhotoDimensions = photoOutput.maxPhotoDimensions
                let wanted: AVCaptureDevice.FlashMode = switch flash {
                case .off: .off
                case .auto: .auto
                case .on: .on
                }
                if photoOutput.supportedFlashModes.contains(wanted) { settings.flashMode = wanted }
                let id = settings.uniqueID
                let delegate = PhotoDelegate(url: url) { [self] result in
                    queue.async { [self] in photoDelegates[id] = nil }
                    continuation.resume(with: result)
                }
                photoDelegates[id] = delegate
                photoOutput.capturePhoto(with: settings, delegate: delegate)
            }
        }
    }

    // MARK: - Recording

    var recordedDuration: TimeInterval {
        recorder.isRecording ? recorder.recordedSeconds : 0
    }

    func record(to url: URL, torch: Bool, limit: TimeInterval) -> CaptureClipPromise {
        let promise = CaptureClipPromise()
        queue.async { [self] in
            guard !recordingRequested, !recorder.isRecording else {
                promise.fulfil(.failure(CaptureSourceError.recordingFailed))
                return
            }
            // ⚠️ AND `startRecording` RAISES WITHOUT A VIDEO CONNECTION, as
            // `capturePhoto` does. Asked of the recorder, so the engine stays
            // testable with no camera attached.
            guard recorder.canRecord else {
                promise.fulfil(.failure(CaptureSourceError.recordingFailed))
                return
            }
            attachMicrophone()
            applyConnections()
            setTorch(torch)
            recordingRequested = true
            // ⚠️ THE TAKE'S BUDGET AS THE OUTPUT'S OWN HARD STOP: the
            // recording ends at exactly `limit`, reported as a successful
            // finish (`AVErrorMaximumDurationReached` with
            // `AVErrorRecordingSuccessfullyFinishedKey`).
            // ⚠️ **WEAK: THE RECORDER KEEPS ITS LAST COMPLETION.** The movie
            // output's recorder holds the last clip's delegate, the delegate
            // holds this closure — and with `self` captured strongly that was a
            // cycle through the engine's own `recorder`: every camera that
            // recorded a clip leaked its engine, its session and its frame feed,
            // and through the feed's consumer the Metal renderer.
            recorder.start(to: url, limit: limit) { [weak self] result in
                // Cleared on the queue BEFORE the promise resolves, so the
                // next clip's `record` — which can only follow the promise —
                // never finds this one still standing.
                self?.queue.async { [weak self] in
                    guard let self else { return }
                    setTorch(false)
                    recordingRequested = false
                    detachMicrophone()
                }
                promise.fulfil(result)
            }
        }
        return promise
    }

    /// ⚠️ **THE MICROPHONE IS AN INPUT ONLY WHILE A CLIP RECORDS.** Added at
    /// configuration, it held the microphone — and the system's orange
    /// microphone indicator — for as long as the camera was open, photographs
    /// included. The cost of adding it per clip is a reconfiguration at the
    /// start of each recording, which touches no video format, so the preview
    /// runs on. The movie output's audio connection is made when the input is
    /// added, which is before `startRecording`. On `queue`.
    private func attachMicrophone() {
        guard includesAudio, recordsVoice, audioInput == nil,
              let microphone = AVCaptureDevice.default(for: .audio),
              let input = try? AVCaptureDeviceInput(device: microphone) else { return }
        session.beginConfiguration()
        if session.canAddInput(input) {
            session.addInput(input)
            audioInput = input
        }
        session.commitConfiguration()
        allowHapticsWhileRecording()
    }

    /// ⚠️ **iOS MUTES HAPTICS WHILE THE MICROPHONE RECORDS** (#1887 §6, felt
    /// on the owner's phone 2026-10-29: the lock's `armed` never came
    /// through), unless the app's audio session allows them. The capture
    /// session configures that audio session itself when the microphone
    /// joins, so this is asked AFTER it, for each clip, rather than once: a
    /// player setting its category in between must not undo it. The cost the
    /// default avoids — the actuator's faint click heard by the microphone —
    /// is one haptic at the lock, and the owner chose it. On `queue`.
    private func allowHapticsWhileRecording() {
        let audio = AVAudioSession.sharedInstance()
        guard !audio.allowHapticsAndSystemSoundsDuringRecording else { return }
        try? audio.setAllowHapticsAndSystemSoundsDuringRecording(true)
    }

    /// On `queue`.
    private func detachMicrophone() {
        guard let audioInput else { return }
        session.beginConfiguration()
        session.removeInput(audioInput)
        session.commitConfiguration()
        self.audioInput = nil
    }

    /// The movie output opened a clip: its first picture's time, read on the
    /// capture session's clock (the microphone's, once it has joined) and told on
    /// the host's, which is the one a player can be started on.
    private func clipOpened(at stamp: CMTime) {
        let host = CMClock.hostTimeClock
        onOpened?(session.synchronizationClock?.convertTime(stamp, to: host) ?? stamp)
    }

    /// ⚠️ **A STOP FOLLOWS WHAT WAS ASKED FOR, NOT WHAT THE OUTPUT REPORTS.**
    /// `isRecording` stays false until the first sample is written, so the
    /// first version — `if movieOutput.isRecording { stop }` — dropped the stop
    /// of a hold released at once, or of a second tap on a locked clip that
    /// came quickly: the output then started a moment later and recorded
    /// until the take's remaining budget, up to three minutes, with no finger
    /// on anything. `stopRecording()` has no precondition and queues behind the
    /// start, and `didFinishRecordingTo` is always called.
    func stopRecording() {
        queue.async { [self] in stopRequestedRecording() }
    }

    /// On `queue`.
    private func stopRequestedRecording() {
        if recordingRequested || recorder.isRecording { recorder.stop() }
    }

    private func setTorch(_ on: Bool) {
        guard let device = videoInput?.device, device.hasTorch,
              (try? device.lockForConfiguration()) != nil else { return }
        device.torchMode = on ? .on : .off
        device.unlockForConfiguration()
    }
}

extension AVCaptureEngine: AVCaptureVideoDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(
        _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection
    ) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        // Mirroring is already in the pixels (`applyConnections`).
        feed.deliver(CaptureFrame(
            pixelBuffer: buffer, time: CMSampleBufferGetPresentationTimeStamp(sampleBuffer), isMirrored: false
        ))
    }
}

/// One photograph's delegate: writes the file, reports once.
private final class PhotoDelegate: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    private let url: URL
    private let done: @Sendable (Result<CapturedPhoto, any Error>) -> Void
    private var reported = false

    init(url: URL, done: @escaping @Sendable (Result<CapturedPhoto, any Error>) -> Void) {
        self.url = url
        self.done = done
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: (any Error)?) {
        guard !reported else { return }
        reported = true
        guard error == nil, let data = photo.fileDataRepresentation(),
              (try? data.write(to: url)) != nil else {
            done(.failure(error ?? CaptureSourceError.photoFailed))
            return
        }
        done(.success(CapturedPhoto(url: url, uprightSize: CapturedMediaLibrary.uprightImageSize(at: url) ?? .zero)))
    }
}

/// What records one clip at a time — `AVCaptureMovieFileOutput` on a phone.
///
/// ⚠️ **A SEAM FOR ONE REASON: THE STOP THAT COMES BEFORE THE FIRST SAMPLE.**
/// The engine's stop logic is the only thing on this side of AVFoundation that
/// can be wrong without a camera, and a double whose `isRecording` stays false
/// is exactly the output in the moment that mattered. Everything else still
/// goes through the output itself.
protocol CaptureMovieRecording: AnyObject {
    /// True once the first sample has been written, as the movie output says.
    var isRecording: Bool { get }
    /// Whether a recording can start at all — the output has an active,
    /// enabled video connection.
    var canRecord: Bool { get }
    var recordedSeconds: TimeInterval { get }
    /// Starts one clip, ending by itself after `limit` seconds. `finished` is
    /// called exactly once, on any queue.
    func start(to url: URL, limit: TimeInterval, finished: @escaping @Sendable (Result<CaptureClip, any Error>) -> Void)
    func stop()
    /// Told when a clip's first picture was taken, on the capture session's
    /// clock.
    var onOpened: (@Sendable (CMTime) -> Void)? { get set }
}

/// A recorder with nobody to tell (a test's).
extension CaptureMovieRecording {
    var onOpened: (@Sendable (CMTime) -> Void)? { get { nil } set {} }
}

/// The movie output behind `CaptureMovieRecording`. Touched on the engine's
/// queue only.
private final class MovieFileRecorder: CaptureMovieRecording {
    private let output: AVCaptureMovieFileOutput
    /// ⚠️ HELD HERE UNTIL THE CLIP FINISHES: kept alive by the engine, never
    /// left to whatever the output does with it.
    private var delegate: RecordingDelegate?
    var onOpened: (@Sendable (CMTime) -> Void)?

    init(output: AVCaptureMovieFileOutput) {
        self.output = output
    }

    var isRecording: Bool { output.isRecording }
    var canRecord: Bool {
        guard let connection = output.connection(with: .video) else { return false }
        return connection.isActive && connection.isEnabled
    }
    var recordedSeconds: TimeInterval { output.recordedDuration.seconds }

    func start(to url: URL, limit: TimeInterval, finished: @escaping @Sendable (Result<CaptureClip, any Error>) -> Void) {
        output.maxRecordedDuration = CMTime(seconds: limit, preferredTimescale: 600)
        let delegate = RecordingDelegate(opened: onOpened, done: finished)
        self.delegate = delegate
        output.startRecording(to: url, recordingDelegate: delegate)
    }

    func stop() { output.stopRecording() }
}

/// One clip's delegate.
private final class RecordingDelegate: NSObject, AVCaptureFileOutputRecordingDelegate, @unchecked Sendable {
    private let opened: (@Sendable (CMTime) -> Void)?
    private let done: @Sendable (Result<CaptureClip, any Error>) -> Void

    init(
        opened: (@Sendable (CMTime) -> Void)?, done: @escaping @Sendable (Result<CaptureClip, any Error>) -> Void
    ) {
        self.opened = opened
        self.done = done
    }

    func fileOutput(
        _ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, startPTS: CMTime,
        from connections: [AVCaptureConnection]
    ) {
        opened?(startPTS)
    }

    func fileOutput(
        _ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL,
        from connections: [AVCaptureConnection], error: (any Error)?
    ) {
        // ⚠️ AN ERROR CAN BE A SUCCESS: reaching `maxRecordedDuration` arrives
        // as an error whose user info says the file finished cleanly.
        let finished = (error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool
        guard error == nil || finished == true else {
            done(.failure(error ?? CaptureSourceError.recordingFailed))
            return
        }
        done(.success(CaptureClip(url: outputFileURL, duration: output.recordedDuration.seconds)))
    }
}
