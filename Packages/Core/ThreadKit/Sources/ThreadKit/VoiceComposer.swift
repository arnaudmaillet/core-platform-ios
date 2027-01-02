import DesignSystem
import UIKit
import VoiceKit
import VoiceKitUI

/// Recording a voice message from a conversation's composer (#2102): hold
/// the empty field to talk (#2183), slide to cancel, slide up to lock, then
/// pause, listen back, resume, delete or send.
///
/// The bar reports the finger (`CommentsInputBar.VoiceHoldEvent`), the
/// thresholds are `VoiceHoldGesture`'s, the take is #2101's `VoiceRecorder`,
/// and the sends are the thread's (`onSend`, #2103). This draws in the
/// field's place (`VoiceRecordingStrip`), on the row's own action bubble
/// (it grows into the mic while the field is held,
/// `CommentsInputBar.beginVoiceHold`) and over the content (the lock).
@MainActor
public final class VoiceComposer {
    public enum Phase: Equatable {
        case idle
        /// The finger is down; the UI shows `revealDelay` after touch-down.
        case holding(revealed: Bool)
        case locked
        /// Paused: `resumable` while the take is still open — after a listen
        /// back or an interruption it is a finished draft, and the 🎙 records
        /// on from its end as a second take, joined to it (`earlier`).
        case paused(resumable: Bool)
    }

    private(set) var phase: Phase = .idle {
        didSet { onPhaseChange?(phase) }
    }

    public var onSend: ((ConversationThreadVoiceTake) -> Void)?
    /// Refused before: the screen offers Settings.
    public var onPermissionDenied: (() -> Void)?
    /// "Hold to record, release to send": a tap, or a take under 1 s.
    public var onHint: ((String) -> Void)?
    public var onPhaseChange: ((Phase) -> Void)?

    static let hint = "Hold to record, release to send"

    /// Locked or paused takes left behind, per conversation, for the app's
    /// session (#2102): coming back shows the paused bar.
    private static var drafts: [String: VoiceDraft] = [:]

    let recorder: VoiceRecorder
    private let draftKey: String?
    private let now: () -> Date
    private weak var bar: CommentsInputBar?
    private weak var host: UIView?
    private let strip = VoiceRecordingStrip()
    private let lock = VoiceLockCapsule()
    private var holdStarted: Date?
    /// Counts the holds: a reveal answers for its own only.
    private var holds = 0
    private var draft: VoiceDraft?
    /// Recording on after a listen back (the owner, 2026-11-08): the take
    /// before, closed, joined to the one recording now once it closes in
    /// turn (`closeTake`).
    private var earlier: VoiceDraft?
    /// Two closed takes as one: `VoiceTakeJoin` in the app, a fake in tests.
    private let join: (VoiceDraft, VoiceDraft) async throws -> VoiceDraft
    /// Plays the take back: the app's one voice player.
    private let player: VoicePlayer
    /// A join on its way: listening and sending wait for it.
    private(set) var isJoining = false
    private var clock: Timer?

    public init(
        recorder: VoiceRecorder = VoiceRecorder(), draftKey: String?, now: @escaping () -> Date = Date.init,
        limit: TimeInterval = VoiceRecorder.maximumDuration,
        timerStyle: VoiceView.TimerStyle = .clock, player: VoicePlayer = .shared,
        join: @escaping (VoiceDraft, VoiceDraft) async throws -> VoiceDraft = { first, second in
            try await VoiceTakeJoin.join(
                first, second,
                in: FileManager.default.temporaryDirectory.appending(path: "voice-takes", directoryHint: .isDirectory)
            )
        }
    ) {
        self.recorder = recorder
        self.player = player
        recorder.limit = limit
        // A voice post's take reads in seconds, a message's on the clock (#2294).
        strip.timerStyle = timerStyle
        self.draftKey = draftKey
        self.now = now
        self.join = join
        recorder.onLevel = { [weak self] level in self?.levelChanged(level) }
        recorder.onAutoFinish = { [weak self] outcome in self?.autoFinished(outcome) }
        recorder.onTimeRunningOut = { [weak self] in self?.tickClock() }
        strip.onPause = { [weak self] in self?.pause() }
        strip.onResume = { [weak self] in self?.resume() }
        strip.onPlay = { [weak self] in self?.listenBack() }
        strip.onSeek = { [weak self] fraction in self?.seekListenBack(to: fraction) }
    }

    /// A recorder for the voice a host declares in its composer contract
    /// (`ComposerConfiguration.voice`, #2308): its limit and its timer.
    public convenience init(for voice: ComposerConfiguration.Voice, draftKey: String?) {
        self.init(draftKey: draftKey, limit: voice.limit, timerStyle: voice.timerStyle)
    }

    /// The bar it records from and the view the mic and the lock float in.
    /// The bar records where its host's contract declares a voice
    /// (`ComposerConfiguration.voice`): this only listens to its hold.
    public func attach(to bar: CommentsInputBar, host: UIView) {
        self.bar = bar
        self.host = host
        bar.onVoiceHold = { [weak self] event in self?.handle(event) }
        if let key = draftKey, let kept = Self.drafts.removeValue(forKey: key) {
            draft = kept
            showPaused(resumable: false)
        }
    }

    // MARK: - Another bar

    /// The bar and the view it was attached to, while it records in a bar that
    /// stands in for that one.
    private weak var homeBar: CommentsInputBar?
    private weak var homeHost: UIView?

    /// The recorder goes on in `bar`, which stands in for its own over the keys
    /// (the comments sheet's, #3160), until `returnHome`.
    public func standIn(_ bar: CommentsInputBar, host: UIView) {
        guard homeBar == nil else { return }
        (homeBar, homeHost) = (self.bar, self.host)
        bar.onVoiceHold = { [weak self] event in self?.handle(event) }
        move(to: bar, host: host)
    }

    /// Back in its own bar, a take kept with it: it shows there as it stood.
    public func returnHome() {
        guard let homeBar, let homeHost else { return }
        (self.homeBar, self.homeHost) = (nil, nil)
        move(to: homeBar, host: homeHost)
    }

    private func move(to bar: CommentsInputBar, host: UIView) {
        // The finger is on the bar that goes.
        if case .holding = phase { cancel() }
        let kept = hasTake
        if kept {
            self.bar?.showVoiceOverlay(nil)
            self.bar?.showVoiceDelete(nil)
        }
        (self.bar, self.host) = (bar, host)
        guard kept else { return }
        bar.showVoiceOverlay(strip, onSend: { [weak self] in self?.send() })
        showBin()
    }

    // MARK: - The finger

    func handle(_ event: CommentsInputBar.VoiceHoldEvent) {
        switch event {
        case .began:
            guard phase == .idle else { return }
            holdStarted = now()
            phase = .holding(revealed: false)
            revealSoon()
            Task { await self.start(locked: false) }
        case .handsFree:
            handsFree()
        case .moved(let leading, let up):
            guard case .holding(true) = phase else { return }
            switch VoiceHoldGesture.outcome(leading: leading, up: up) {
            case .cancelled: cancel()
            case .locked: lockTake()
            case .holding(let cancel, let lockProgress):
                strip.setCancelProgress(cancel)
                lock.setProgress(lockProgress)
                bar?.moveVoiceHold(cancel: cancel, travel: VoiceHoldGesture.cancelTravel)
            }
        case .ended(let leading):
            guard case .holding = phase else { return }
            switch VoiceHoldGesture.release(heldFor: now().timeIntervalSince(holdStarted ?? now()), leading: leading) {
            case .tap:
                recorder.cancel()
                recorder.reset()
                reset()
                onHint?(Self.hint)
            case .cancel:
                cancel()
            case .send:
                send()
            }
        case .cancelled:
            if case .holding = phase { cancel() }
        }
    }

    /// A tap on the microphone (#3160): the take locked straight away, no
    /// finger to hold. The bar never waits for the microphone (#3173); only
    /// behind the system's question, or a refusal, does nothing show.
    private func handsFree() {
        switch phase {
        case .idle:
            if recorder.mayRecord { lockTake() }
            Task { await self.start(locked: true) }
        case .holding:
            // Pressed a little long for a tap, let go of before the take
            // showed: the one under way goes on.
            if recorder.mayRecord { lockTake() }
        case .locked, .paused:
            break
        }
    }

    private func start(locked: Bool) async {
        if case .finished = recorder.state { recorder.reset() }
        if recorder.state == .cancelled { recorder.reset() }
        switch await recorder.start() {
        case .started:
            // The microphone hears: the moment to speak, felt.
            Haptics.play(.commit)
            guard locked else { return }
            UIAccessibility.post(notification: .announcement, argument: "Recording")
        case .cancelled:
            // The finger lifted, or slid away, while the microphone was opening:
            // the bar already went back.
            break
        case .askedPermission:
            // Nothing records behind the alert: the gesture ends there.
            reset()
        case .denied:
            reset()
            onPermissionDenied?()
        case .failed:
            reset()
        }
    }

    // MARK: - The phases

    /// ⚠️ THE INTERFACE NEVER WAITS FOR THE MICROPHONE (#3173, the owner's
    /// recording): it came once the take ran, 0.75 s late over a video. Only
    /// behind the system's question does nothing show.
    private func revealSoon() {
        holds += 1
        guard recorder.mayRecord else { return }
        let hold = holds
        DispatchQueue.main.asyncAfter(deadline: .now() + VoiceHoldGesture.revealDelay) { [weak self] in
            guard let self, hold == holds, phase == .holding(revealed: false) else { return }
            reveal()
        }
    }

    private func reveal() {
        phase = .holding(revealed: true)
        strip.apply(.recording)
        strip.setCancelProgress(0)
        // The time is there before the strip shows, so it is laid out with
        // it — set by the clock's first tick, it came in from nothing
        // inside the bubble's spring.
        strip.setTime(recorder.elapsed, remaining: nil)
        bar?.showVoiceOverlay(strip)
        // The bubble itself grows into the mic (the owner, 2026-11-07).
        bar?.beginVoiceHold()
        startClock()
        guard let bar, let host else { return }
        let anchor = bar.voiceHoldAnchor.convert(
            CGPoint(x: bar.voiceHoldAnchor.bounds.midX, y: bar.voiceHoldAnchor.bounds.midY), to: host
        )
        // A lock still leaving (the last take's) comes back from where it is.
        lockGeneration += 1
        lock.layer.removeAllAnimations()
        lock.transform = .identity
        lock.setProgress(0)
        lock.center = CGPoint(
            x: anchor.x, y: anchor.y - CommentsInputBar.voiceHoldSide / 2 - VoiceLockCapsule.size.height / 2 - 16
        )
        host.addSubview(lock)
        lock.alpha = 1
        if window(host) && !MotionPreference.reducesMotion {
            // It rises out of the bubble, small, and settles in its place.
            lock.alpha = 0
            lock.transform = CGAffineTransform(translationX: 0, y: 24).scaledBy(x: 0.6, y: 0.6)
            MotionPace.animate(.element, .arriving, today: .spring(0.45, bounce: 0.3)) {
                self.lock.alpha = 1
                self.lock.transform = .identity
            }
        }
    }

    /// Counts the lock's comings and goings, so a removal left over from a
    /// take never takes away the next one's lock.
    private var lockGeneration = 0

    /// The lock goes — locked (closed), sent, cancelled — sinking back into
    /// the bubble it rose from, fading, unless `animated` is false (leaving
    /// the conversation). The owner, 2026-11-08: it rose on its way out
    /// before, the opposite of how it came.
    private func dismissLock(animated: Bool = true) {
        lockGeneration += 1
        guard lock.superview != nil else { return }
        let generation = lockGeneration
        let finish = { [weak self] in
            guard let self, generation == lockGeneration else { return }
            lock.removeFromSuperview()
            lock.alpha = 1
            lock.transform = .identity
        }
        guard animated, lock.window != nil, !MotionPreference.reducesMotion else {
            lock.layer.removeAllAnimations()
            return finish()
        }
        MotionPace.animate(.element, .leaving, today: .ease(0.28), options: [.beginFromCurrentState]) {
            self.lock.alpha = 0
            self.lock.transform = CGAffineTransform(translationX: 0, y: 24).scaledBy(x: 0.6, y: 0.6)
        } completion: { _ in
            finish()
        }
    }

    private func window(_ view: UIView) -> Bool { view.window != nil }

    private func lockTake() {
        // A commit, felt: the take is the finger's no longer (the owner,
        // 2026-11-07 — the boundary's light tap went unfelt).
        Haptics.play(.commit)
        lock.close()
        phase = .locked
        dismissLock()
        // Laid out with the strip, as a hold's (`reveal`).
        if bar?.voiceOverlay == nil { strip.setTime(elapsed, remaining: nil) }
        // Kept first, so the bubble goes home as the take's send.
        showKeptTake(.locked)
        bar?.endVoiceHold()
        showBin()
        startClock()
    }

    /// The locked or paused strip in the field, the row's last bubble its send.
    private func showKeptTake(_ mode: VoiceRecordingStrip.Mode) {
        bar?.showVoiceOverlay(strip, onSend: { [weak self] in self?.send() }, restyle: { [strip] animated in
            strip.apply(mode, animated: animated)
        })
    }

    private func pause() {
        guard phase == .locked, !recorder.isOpening else { return }
        recorder.pause()
        showPaused(resumable: true)
    }

    /// The 🎙 on the paused bar: the open take resumes, a closed one records
    /// on (`recordOn`).
    private func resume() {
        if phase == .paused(resumable: false) { return recordOn() }
        guard phase == .paused(resumable: true) else { return }
        player.stop()
        recorder.resume()
        phase = .locked
        strip.apply(.locked, animated: true)
        startClock()
    }

    /// Records on from a closed take's end: a second take, joined to it when
    /// it closes in turn — listened back, sent, or left.
    private func recordOn() {
        guard let taken = draft, !isJoining else { return }
        player.stop()
        Task {
            if case .finished = recorder.state { recorder.reset() }
            if recorder.state == .cancelled { recorder.reset() }
            guard case .started = await recorder.start(), phase == .paused(resumable: false), draft == taken else {
                return
            }
            earlier = taken
            draft = nil
            Haptics.play(.commit)
            phase = .locked
            strip.apply(.locked, animated: true)
            startClock()
        }
    }

    /// The take as one closed draft: the one kept, or the recorder's own —
    /// joined to the part before a record-on. A join that fails, or a second
    /// part under a second, leaves the part before.
    private func closeTake(_ done: @escaping (VoiceRecorder.FinishOutcome?) -> Void) {
        if let draft {
            // Sent or left while the microphone was opening to record on: it
            // closes, or it would go on recording behind (#3173).
            if recorder.isOpening { recorder.cancel() }
            return done(.draft(draft))
        }
        let outcome = recorder.finish()
        guard let before = earlier else { return done(outcome) }
        earlier = nil
        guard case .draft(let after) = outcome else { return done(.draft(before)) }
        isJoining = true
        Task {
            let joined: VoiceDraft
            do {
                joined = try await join(before, after)
            } catch {
                try? FileManager.default.removeItem(at: after.fileURL)
                joined = before
            }
            isJoining = false
            done(.draft(joined))
        }
    }

    private func showPaused(resumable: Bool) {
        phase = .paused(resumable: resumable)
        stopClock()
        showKeptTake(.paused(resumable: resumable, playing: false))
        showBin()
        strip.layoutIfNeeded()
        if let draft {
            strip.showTake(levels: draft.waveform, duration: draft.duration, progress: 0)
        } else {
            strip.setTime(elapsed, remaining: nil)
        }
    }

    /// ▶︎ on the paused bar. A take still open is finished first — an `.m4a`
    /// plays only once closed — so it can no longer be resumed.
    private func listenBack() {
        guard !isJoining, !recorder.isOpening else { return }
        closeTake { [weak self] outcome in
            guard let self else { return }
            guard case .draft(let finished) = outcome else { return reset() }
            draft = finished
            let id = "voice-draft-\(finished.fileURL.lastPathComponent)"
            player.onChange = { [weak self] in self?.listenBackChanged(id: id) }
            player.toggle(id, url: finished.fileURL)
            listenBackChanged(id: id)
        }
    }

    private func listenBackChanged(id: String) {
        guard let draft, case .paused = phase else { return }
        let playing = player.messageID == id && player.state == .playing
        phase = .paused(resumable: false)
        strip.apply(.paused(resumable: false, playing: playing))
        strip.showTake(levels: draft.waveform, duration: draft.duration, progress: player.progress ?? 0)
    }

    private func seekListenBack(to fraction: Double) {
        guard draft != nil else { return }
        player.seek(to: fraction)
    }

    /// Release, or ↑: the take as it is.
    private func send() {
        guard !isJoining else { return }
        stopClock()
        player.stop()
        closeTake { [weak self] outcome in
            guard let self else { return }
            switch outcome {
            case .draft(let take):
                onSend?(ConversationThreadVoiceTake(fileURL: take.fileURL, duration: take.duration, waveform: take.waveform))
            case .tooShort:
                Haptics.play(.warning)
                onHint?(Self.hint)
            case nil:
                break
            }
            recorder.reset()
            reset()
        }
    }

    /// Slid away, released past 55 %, or 🗑: the take goes, with the bin.
    private func cancel() {
        discard()
        Haptics.play(.warning)
    }

    /// The take and its files go, with no feedback: the bar is idle again.
    private func discard() {
        stopClock()
        player.stop()
        recorder.cancel()
        recorder.reset()
        for part in [draft, earlier].compactMap({ $0 }) { try? FileManager.default.removeItem(at: part.fileURL) }
        // Slid away: the bubble goes straight back to its place and face.
        reset()
    }

    // MARK: - A post's draft (#2209)

    /// Whether the bar holds a take a draft could keep: locked or paused.
    public var hasTake: Bool {
        switch phase {
        case .locked, .paused: true
        case .idle, .holding: false
        }
    }

    /// The closed take on the bar, when it is one: a take put back by
    /// `restore(_:)` keeps its file until something is recorded on.
    public var closedTakeURL: URL? { draft?.fileURL }

    /// The take on the bar, closed, for a post's draft to keep — and the bar
    /// idle again. Nil when there is no take, or one under a second. A take
    /// still under the finger goes, as it does on leaving.
    public func takeForDraft(_ done: @escaping (VoiceDraft?) -> Void) {
        switch phase {
        case .locked, .paused:
            guard !isJoining else { return done(nil) }
            player.stop()
            stopClock()
            closeTake { [weak self] outcome in
                // The file is the draft's now: nothing here removes it.
                self?.draft = nil
                self?.earlier = nil
                self?.recorder.reset()
                self?.reset()
                if case .draft(let kept) = outcome { done(kept) } else { done(nil) }
            }
        case .holding:
            discard()
            done(nil)
        case .idle:
            done(nil)
        }
    }

    /// A post's draft reopened with its voice: the take on the paused bar,
    /// as a conversation's kept take comes back (`attach`). Whatever was on
    /// the bar goes.
    public func restore(_ take: VoiceDraft) {
        guard bar != nil else { return }
        if phase != .idle { discard() }
        draft = take
        showPaused(resumable: false)
    }

    /// The take goes without a word: another draft takes the composer.
    public func clearTake() {
        guard phase != .idle else { return }
        discard()
    }

    /// An interruption or the limit: the take stops into the paused bar —
    /// nothing lost, nothing sent.
    private func autoFinished(_ outcome: VoiceRecorder.FinishOutcome) {
        switch outcome {
        case .draft:
            dismissLock()
            bar?.endVoiceHold()
            // Recording on: the part before and this one, as one.
            stopClock()
            closeTakeAfterAutoFinish(outcome)
        case .tooShort:
            if earlier != nil { closeTakeAfterAutoFinish(outcome) } else { reset() }
        }
    }

    /// The recorder already closed its take: joined to the part before, if
    /// any, into the paused bar.
    private func closeTakeAfterAutoFinish(_ outcome: VoiceRecorder.FinishOutcome) {
        let finish: (VoiceRecorder.FinishOutcome?) -> Void = { [weak self] closed in
            guard let self else { return }
            guard case .draft(let take) = closed else { return reset() }
            draft = take
            showPaused(resumable: false)
        }
        guard let before = earlier else { return finish(outcome) }
        earlier = nil
        guard case .draft(let after) = outcome else { return finish(.draft(before)) }
        isJoining = true
        Task {
            let joined = (try? await join(before, after)) ?? before
            isJoining = false
            finish(.draft(joined))
        }
    }

    private func reset() {
        stopClock()
        draft = nil
        earlier = nil
        bar?.endVoiceHold()
        dismissLock()
        bar?.showVoiceOverlay(nil)
        bar?.showVoiceDelete(nil)
        phase = .idle
    }

    /// The bin in the avatar's place: the locked and paused bars' delete.
    private func showBin() {
        bar?.showVoiceDelete { [weak self] in self?.cancel() }
    }

    /// Leaving the conversation: a locked or paused take is kept as its
    /// draft for the app's session; one still under the finger goes.
    public func leave() {
        switch phase {
        case .locked, .paused:
            let key = draftKey
            player.stop()
            stopClock()
            bar?.endVoiceHold()
            dismissLock(animated: false)
            phase = .idle
            closeTake { outcome in
                if let key, case .draft(let kept) = outcome { Self.drafts[key] = kept }
            }
            draft = nil
        case .holding:
            cancel()
        case .idle:
            break
        }
    }

    /// The same, as a screen starts to leave: under a finger it may still come
    /// back — a sheet pulled and let go, a back swipe given up — and the take
    /// goes on as it was. It is left once the finger lets the screen go.
    public func leave(with transition: (any UIViewControllerTransitionCoordinator)?) {
        guard let transition, transition.isInteractive else { return leave() }
        // Told too of a finger that takes the screen back on its way.
        transition.notifyWhenInteractionChanges { context in
            if !context.isCancelled, !context.isInteractive { self.leave() }
        }
        // And at its end, whatever drives it: nothing records off screen.
        transition.animate(alongsideTransition: nil) { context in
            if !context.isCancelled { self.leave() }
        }
    }

    // MARK: - The clock and the level

    private func startClock() {
        stopClock()
        tickClock()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tickClock() }
        }
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
    }

    private func stopClock() {
        clock?.invalidate()
        clock = nil
    }

    /// The take's length: the part before a record-on, and this one.
    private var elapsed: TimeInterval { (earlier?.duration ?? 0) + recorder.elapsed }

    private func tickClock() {
        let total = elapsed
        let remaining = recorder.limit - total
        strip.setTime(total, remaining: remaining)
        // Recording on counts from the whole take: the limit is the take's,
        // where the recorder only knows its own part.
        if earlier != nil, remaining <= 0, phase == .locked {
            stopClock()
            recorder.pause()
            showPaused(resumable: true)
            listenBackOrClose()
        }
    }

    /// At the limit while recording on: the take closes into the paused bar.
    private func listenBackOrClose() {
        closeTake { [weak self] outcome in
            guard let self else { return }
            guard case .draft(let take) = outcome else { return reset() }
            draft = take
            showPaused(resumable: false)
        }
    }

    private func levelChanged(_ level: Float) {
        if case .holding = phase { bar?.setVoiceHoldLevel(level) }
        if phase == .locked { strip.appendLevel(level) }
    }

    #if DEBUG
    var debugStrip: VoiceRecordingStrip { strip }
    var debugShowsDisc: Bool { bar?.isVoiceHolding == true }
    static func debugDraft(for key: String) -> VoiceDraft? { drafts[key] }
    static func debugClearDrafts() { drafts = [:] }
    #endif
}

#if DEBUG
extension VoiceComposer {
    /// The lock over the mic, for the specs that watch it come and go.
    var debugLock: UIView { lock }
}
#endif
