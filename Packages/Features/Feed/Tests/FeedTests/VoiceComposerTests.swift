import CoreModels
import AVFoundation
import DesignSystem
import FeedInterface
import Testing
import UIKit
import VoiceKit
@testable import Feed
@testable import ThreadKit

/// Recording from the composer (#2102), over #2101's recorder with a fake
/// device: no microphone.
@MainActor
struct VoiceComposerTests {
    final class Session: VoiceAudioSessionControlling {
        var isInputAvailable = true
        func setCategory(_ category: AVAudioSession.Category, mode: AVAudioSession.Mode, options: AVAudioSession.CategoryOptions) throws {}
        func setActive(_ active: Bool, options: AVAudioSession.SetActiveOptions) throws {}
    }

    final class Permission: VoiceMicrophonePermission {
        var state: VoicePermissionState
        init(_ state: VoicePermissionState) { self.state = state }
        func request() async -> Bool { state = .granted; return true }
    }

    final class Device: VoiceRecordingDevice {
        var currentTime: TimeInterval = 0
        private(set) var pauses = 0
        func prepare(writingTo url: URL) throws {
            FileManager.default.createFile(atPath: url.path, contents: Data([0]))
        }
        func record() -> Bool { true }
        func pause() { pauses += 1 }
        func stop() {}
        func meter() -> (average: Float, peak: Float) { (-20, -10) }
    }

    final class Ticker: VoiceTicking {
        func start(interval: TimeInterval, _ tick: @escaping @MainActor () -> Void) {}
        func stop() {}
    }

    final class Clock {
        var now = Date(timeIntervalSince1970: 0)
    }

    let device = Device()
    let clock = Clock()

    func composer(
        _ permission: VoicePermissionState = .granted, key: String = "conv-\(UUID().uuidString)",
        join: ((VoiceDraft, VoiceDraft) async throws -> VoiceDraft)? = nil
    ) -> (VoiceComposer, CommentsInputBar, Sent) {
        let fake = device
        let recorder = VoiceRecorder(
            session: Session(), permission: Permission(permission), makeDevice: { fake }, ticker: Ticker(),
            notifications: NotificationCenter(), focus: AudioFocus(), keepAwake: { _ in }
        )
        let time = clock
        let composer = VoiceComposer(
            recorder: recorder, draftKey: key, now: { time.now },
            // Its own: the app's takes the sound from every clip of the run.
            player: VoicePlayer(session: Session(), notifications: NotificationCenter(), focus: AudioFocus(), activity: AppActivity()),
            join: join ?? { first, second in
                VoiceDraft(fileURL: first.fileURL, duration: first.duration + second.duration, waveform: first.waveform)
            }
        )
        let bar = CommentsInputBar()
        // A conversation's contract: its field records a message (#2308).
        bar.configuration = .conversation(voice: .message, attachments: [])
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        host.addSubview(bar)
        composer.attach(to: bar, host: host)
        let sent = Sent()
        composer.onSend = { sent.takes.append($0) }
        composer.onHint = { sent.hints.append($0) }
        composer.onPermissionDenied = { sent.denied += 1 }
        return (composer, bar, sent)
    }

    final class Sent {
        var takes: [ConversationThreadVoiceTake] = []
        var hints: [String] = []
        var denied = 0
    }

    private func settle(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<300 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    /// Hold, wait past 200 ms, release: sent.
    @Test func holdThenReleaseSends() async {
        let (composer, bar, sent) = composer()
        #expect(bar.speaksFromField)
        composer.handle(.began)
        #expect(await settle { composer.phase == .holding(revealed: true) }, "the strip never showed")
        #expect(bar.voiceOverlay === composer.debugStrip)
        device.currentTime = 3
        clock.now += 3
        composer.handle(.ended(leading: 0))
        #expect(sent.takes.count == 1)
        #expect(sent.takes.first?.duration == 3)
        #expect(composer.phase == .idle)
        #expect(bar.voiceOverlay == nil, "the field was not given back")
    }

    /// A quick lift is a tap: the hint, nothing recorded or sent.
    @Test func aTapShowsTheHint() async {
        let (composer, _, sent) = composer()
        composer.handle(.began)
        clock.now += 0.1
        composer.handle(.ended(leading: 0))
        #expect(await settle { sent.hints == [VoiceComposer.hint] })
        #expect(sent.takes.isEmpty)
        #expect(composer.phase == .idle)
    }

    /// Held, but under a second of sound: refused, with the hint.
    @Test func underASecondIsNotSent() async {
        let (composer, _, sent) = composer()
        composer.handle(.began)
        #expect(await settle { composer.phase == .holding(revealed: true) })
        device.currentTime = 0.6
        clock.now += 0.6
        composer.handle(.ended(leading: 0))
        #expect(sent.takes.isEmpty)
        #expect(sent.hints == [VoiceComposer.hint])
    }

    /// Slid 100 pt toward the leading edge: cancelled, nothing sent.
    @Test func slidingAwayCancels() async {
        let (composer, _, sent) = composer()
        composer.handle(.began)
        #expect(await settle { composer.phase == .holding(revealed: true) })
        device.currentTime = 4
        composer.handle(.moved(leading: 100, up: 0))
        #expect(composer.phase == .idle)
        composer.handle(.ended(leading: 100))
        #expect(sent.takes.isEmpty)
    }

    /// Slid up past the lock: the finger is free; pause, then ↑ sends once.
    @Test func lockPauseThenSend() async {
        let (composer, bar, sent) = composer()
        composer.handle(.began)
        #expect(await settle { composer.phase == .holding(revealed: true) })
        composer.handle(.moved(leading: 0, up: 101))
        #expect(composer.phase == .locked)
        composer.handle(.ended(leading: 0))
        #expect(composer.phase == .locked, "lifting the finger after the lock ended the take")
        #expect(composer.debugStrip.debugVisibleControls == ["Pause recording"])
        #expect(bar.debugTrailingLabel == "Send voice message", "the send stands in the row's last bubble")
        #expect(composer.debugStrip.debugShowsWaveform, "locked, the bars fill the field")
        #expect(bar.debugShowsVoiceDelete, "the bin stands in the avatar's place")
        composer.debugStrip.debugTap("Pause recording")
        #expect(composer.phase == .paused(resumable: true))
        #expect(device.pauses == 1)
        #expect(composer.debugStrip.debugVisibleControls == ["Play recording", "Resume recording"],
                "paused, the chip plays the take back")
        #expect(bar.debugShowsVoiceDelete)
        device.currentTime = 7
        bar.debugTapTrailing()
        #expect(sent.takes.count == 1)
        #expect(bar.voiceOverlay == nil)
        #expect(!bar.debugShowsVoiceDelete, "the face is back")
    }

    /// Held, the action bubble itself grows into the mic, wears the bin
    /// once the finger slides toward cancel, and — cancelled — goes back to
    /// its place, size and waveform (the owner, 2026-11-07).
    @Test func theBubbleGrowsIntoTheMicAndComesBack() async {
        let (composer, bar, _) = composer()
        // In a window: the bubble animates its way back, as on screen.
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.addSubview(bar)
        window.isHidden = false
        defer { window.isHidden = true }
        bar.layoutIfNeeded()
        let rest = bar.debugOwnBubbleFrame
        composer.handle(.began)
        #expect(await settle { composer.phase == .holding(revealed: true) })
        bar.layoutIfNeeded()
        #expect(bar.isVoiceHolding)
        #expect(abs(bar.debugOwnBubbleFrame.width - CommentsInputBar.voiceHoldSide) < 0.5, "\(bar.debugOwnBubbleFrame)")
        #expect(abs(bar.debugOwnBubbleFrame.midX - rest.midX) < 0.5 && abs(bar.debugOwnBubbleFrame.midY - rest.midY) < 0.5,
                "it grew about its own centre")
        let glyph = bar.debugHoldGlyph
        #expect(!glyph.isHidden && glyph.image != nil, "no mic on the held bubble")
        // Within a point: the symbol's own frame rounds to the pixel.
        #expect(abs(glyph.frame.midX - bar.debugOwnBubbleFrame.midX) < 1 && abs(glyph.frame.midY - bar.debugOwnBubbleFrame.midY) < 1,
                "the mic is off the bubble's centre: \(glyph.frame) \(bar.debugOwnBubbleFrame)")
        device.currentTime = 4
        composer.handle(.moved(leading: 40, up: 0))
        bar.layoutIfNeeded()
        #expect(bar.debugOwnBubbleFrame.midX < rest.midX, "the bubble did not follow the finger")
        #expect(abs(glyph.frame.midX - bar.debugOwnBubbleFrame.midX) < 1, "the glyph drifted off centre as the bubble moved")
        #expect((bar.ownBubbleGlass.effect as? UIGlassEffect)?.tintColor == .systemRed, "no bin on the way to cancel")
        composer.handle(.moved(leading: 100, up: 0))
        #expect(composer.phase == .idle)
        bar.layoutIfNeeded()
        #expect(!bar.isVoiceHolding)
        #expect(bar.debugOwnBubbleFrame == rest, "the bubble did not come back: \(bar.debugOwnBubbleFrame) vs \(rest)")
        #expect((bar.ownBubbleGlass.effect as? UIGlassEffect)?.tintColor != .systemRed, "the bubble kept the bin's red")
        // The waveform rides home on the bar's glyph, centred all the way —
        // handed to the button in the big bubble, it came back from the
        // corner (filmed, 2026-11-07) — and the button takes it once landed.
        #expect(!glyph.isHidden, "the waveform did not ride home on the glyph")
        if !glyph.isHidden {
            #expect(bar.debugTrailingItem == nil, "two glyphs on the way back")
            // The item's own size as drawn, or the glyph jumps at the hand-over.
            let size = glyph.intrinsicContentSize, item = (TrailingBubbleBar.microphone?.size.width ?? 0) * TrailingBubbleBar.fit
            #expect(abs(size.width - item) < 1, "the glyph comes back at \(size), the item draws it at \(item)")
            #expect(abs(glyph.frame.midX - bar.debugOwnBubbleFrame.midX) < 1 && abs(glyph.frame.midY - bar.debugOwnBubbleFrame.midY) < 1,
                    "the waveform left the bubble's centre on the way back")
        }
        #expect(await settle { glyph.isHidden }, "the held glyph stayed")
        #expect(bar.debugTrailingItem?.image == TrailingBubbleBar.microphone, "the item never took the glyph back")
    }

    /// Locked, the held disc goes home as the take's send (the owner,
    /// 2026-12-26), and the microphone is back once the take is gone.
    @Test func theLockedBubbleGoesHomeAsTheSend() async {
        let (composer, bar, _) = composer()
        // In a window: the bubble animates its way back, as on screen.
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.addSubview(bar)
        window.isHidden = false
        defer { window.isHidden = true }
        bar.layoutIfNeeded()
        let glyph = bar.debugHoldGlyph
        composer.handle(.began)
        #expect(await settle { composer.phase == .holding(revealed: true) })
        composer.handle(.moved(leading: 0, up: 101))
        #expect(composer.phase == .locked)
        #expect(bar.debugTrailingItem == nil, "two glyphs on the way home")
        #expect(!glyph.isHidden && glyph.image == CommentsInputBar.sendArrowImage, "the disc does not come home as the send")
        #expect((bar.ownBubbleGlass.effect as? UIGlassEffect)?.tintColor == Palette.tint, "the disc lost the send's colour")
        #expect(await settle { glyph.isHidden }, "the held glyph stayed")
        #expect(bar.debugShowsSend && bar.debugTrailingIsEnabled)
        bar.debugTapVoiceDelete()
        #expect(await settle { composer.phase == .idle })
        #expect(await settle { bar.trailingFace == .microphone }, "the bubble never came back")
        #expect(bar.debugTrailingItem?.image == TrailingBubbleBar.microphone, "the bubble came back bare")
    }

    /// The bin in the avatar's place throws the locked take away.
    @Test func theBinInTheAvatarsPlaceThrowsTheTakeAway() async {
        let (composer, bar, sent) = composer()
        composer.handle(.began)
        #expect(await settle { composer.phase == .holding(revealed: true) })
        #expect(!bar.debugShowsVoiceDelete, "held, the slide cancels: no bin yet")
        composer.handle(.moved(leading: 0, up: 101))
        composer.handle(.ended(leading: 0))
        #expect(bar.debugShowsVoiceDelete)
        bar.debugTapVoiceDelete()
        #expect(composer.phase == .idle)
        #expect(sent.takes.isEmpty)
        #expect(!bar.debugShowsVoiceDelete)
    }

    /// A take that fills the bars never squeezes the buttons: the pause
    /// keeps its size at the field's end (the owner's video, 2026-11-07).
    @Test func fullBarsNeverSqueezeTheButtons() {
        let strip = VoiceRecordingStrip(frame: CGRect(x: 0, y: 0, width: 280, height: 44))
        strip.apply(.locked)
        strip.layoutIfNeeded()
        for _ in 0..<120 {
            strip.appendLevel(0.4)
            strip.layoutIfNeeded()
        }
        let take = strip.debugTakeFrame
        #expect(take.maxX <= strip.bounds.maxX, "the pause leaves the field: \(take)")
        #expect(take.width >= 26, "the pause was squeezed: \(take)")
        #expect(strip.debugWaveformFrame.maxX <= take.minX, "the bars run under the pause")
    }

    /// Locked or paused, the time leads the field on its chip and the bars
    /// fill the rest (the owner, 2026-11-07).
    @Test func theTimeLeadsTheFieldOnItsChip() {
        let strip = VoiceRecordingStrip(frame: CGRect(x: 0, y: 0, width: 260, height: 44))
        strip.apply(.paused(resumable: true, playing: false))
        strip.setTime(42, remaining: nil)
        strip.layoutIfNeeded()
        let chip = strip.debugChipFrame, bars = strip.debugWaveformFrame
        #expect(strip.debugTimerText == "0:42")
        #expect(chip.minX < 1, "the chip leads the field: \(chip)")
        #expect(bars.minX >= chip.maxX, "\(bars) after \(chip)")
        #expect(bars.width > 90, "the bars fill the rest: \(bars)")
        #expect(abs(chip.midY - bars.midY) < 0.5)
        strip.apply(.recording)
        #expect(!strip.debugShowsWaveform, "held: the dot, the time and the hint")
    }

    /// Refused before: a hold offers Settings, and records nothing.
    @Test func aDeniedMicrophoneOffersSettings() async {
        let (composer, _, sent) = composer(.denied)
        composer.handle(.began)
        #expect(await settle { sent.denied == 1 })
        #expect(composer.phase == .idle)
    }

    /// A locked take left behind is the conversation's draft for the app's
    /// session: coming back shows the paused bar.
    @Test func aLockedTakeIsKeptAsTheConversationsDraft() async {
        let key = "conv-draft-\(UUID().uuidString)"
        let (composer, _, _) = composer(key: key)
        composer.handle(.began)
        #expect(await settle { composer.phase == .holding(revealed: true) })
        composer.handle(.moved(leading: 0, up: 101))
        device.currentTime = 5
        composer.leave()
        #expect(VoiceComposer.debugDraft(for: key)?.duration == 5)
        let (again, bar, _) = self.composer(key: key)
        #expect(again.phase == .paused(resumable: false))
        #expect(bar.voiceOverlay != nil)
        #expect(VoiceComposer.debugDraft(for: key) == nil, "the draft was shown and kept")
    }

    /// A SHEET PULLED AND LET GO KEEPS ITS TAKE GOING (#2843): the screen
    /// starts to leave under the finger, and comes back. Only a pull that
    /// closes it leaves the take as its draft.
    @Test func aTakeIsLeftOnlyOnceTheFingerLetsItsScreenGo() async {
        let key = "comment-draft-\(UUID().uuidString)"
        let (composer, bar, _) = composer(key: key)
        composer.handle(.began)
        #expect(await settle { composer.phase == .holding(revealed: true) })
        composer.handle(.moved(leading: 0, up: 101))
        device.currentTime = 5
        let givenUp = FingerTransition()
        composer.leave(with: givenUp)
        #expect(composer.phase == .locked && bar.voiceOverlay != nil, "left as the pull began")
        givenUp.catchAgain()
        #expect(composer.phase == .locked, "left under a finger back on the sheet")
        givenUp.letGo(cancelled: true)
        givenUp.end(cancelled: true)
        #expect(composer.phase == .locked && bar.voiceOverlay != nil, "the sheet came back without its take")
        #expect(VoiceComposer.debugDraft(for: key) == nil)
        #expect(device.pauses == 0, "the pull paused the recording")
        let closes = FingerTransition()
        composer.leave(with: closes)
        closes.letGo(cancelled: false)
        #expect(composer.phase == .idle)
        #expect(VoiceComposer.debugDraft(for: key)?.duration == 5)
    }

    /// With no finger on it — the ✕, a route, a pop — the take is left at
    /// once; and a screen gone without a word of its finger leaves it too.
    @Test(arguments: [false, true]) func aTakeIsLeftWithNoFinger(untold: Bool) async {
        let key = "comment-draft-\(UUID().uuidString)"
        let (composer, _, _) = composer(key: key)
        composer.handle(.began)
        #expect(await settle { composer.phase == .holding(revealed: true) })
        composer.handle(.moved(leading: 0, up: 101))
        device.currentTime = 5
        let transition = FingerTransition()
        if !untold { transition.letGo(cancelled: false) }
        composer.leave(with: transition)
        if untold { transition.end(cancelled: false) }
        #expect(composer.phase == .idle)
        #expect(VoiceComposer.debugDraft(for: key)?.duration == 5)
    }

    /// THE MICROPHONE (#3160): in the own bubble over an empty field, where the
    /// host records; the field's hold records too. A draft brings the send in
    /// its place, and neither hold records any more.
    @Test func theMicrophoneStandsOverAnEmptyField() {
        let (_, bar, _) = composer()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.addSubview(bar)
        window.isHidden = false
        defer { window.isHidden = true }
        bar.layoutIfNeeded()
        #expect(bar.speaksFromField && bar.trailingFace == .microphone)
        #expect(bar.debugTrailingItem?.image == TrailingBubbleBar.microphone && bar.debugTrailingLabel == "Record voice message")
        #expect(bar.debugFieldHoldBegins && bar.debugMicrophoneHoldBegins)
        bar.draftText = "hi"
        #expect(bar.debugShowsSend && !bar.debugFieldHoldBegins && !bar.debugMicrophoneHoldBegins, "a draft's long press records")
        bar.draftText = ""
        #expect(!bar.debugShowsSend && bar.debugMicrophoneHoldBegins)
    }

    /// A tap on the microphone records hands-free (#3160): the take is locked
    /// at once, never a hold that starts and is thrown away, and the microphone
    /// is its send.
    @Test func aTapOnTheMicrophoneRecordsLockedAtOnce() async {
        let (composer, bar, sent) = composer()
        var phases: [VoiceComposer.Phase] = []
        composer.onPhaseChange = { phases.append($0) }
        bar.debugTapTrailing()
        #expect(composer.phase == .locked && bar.voiceOverlay === composer.debugStrip, "the take waits for the microphone")
        #expect(bar.debugShowsVoiceDelete && !bar.isVoiceHolding)
        #expect(await settle { composer.recorder.state == .recording })
        device.currentTime = 3
        bar.debugTapTrailing()
        #expect(sent.takes.map(\.duration) == [3] && sent.hints.isEmpty)
        #expect(phases == [.locked, .idle], "\(phases)")
    }

    /// Pressed a little long for a tap — the hold began, the take not shown
    /// yet — then let go of: the take under way goes on, locked.
    @Test func aSlowTapOnTheMicrophoneGoesOnLocked() async {
        let (composer, _, sent) = composer()
        var phases: [VoiceComposer.Phase] = []
        composer.onPhaseChange = { phases.append($0) }
        composer.handle(.began)
        composer.handle(.handsFree)
        #expect(phases == [.holding(revealed: false), .locked], "\(phases)")
        try? await Task.sleep(for: .seconds(VoiceHoldGesture.revealDelay + 0.1))
        #expect(composer.phase == .locked && composer.recorder.state == .recording && sent.hints.isEmpty)
        #expect(composer.debugLock.superview == nil, "the hold's lock came up")
    }

    /// Refused, a tap offers Settings, as a hold: nothing shows meanwhile.
    @Test func aTapOnARefusedMicrophoneOffersSettings() async {
        let (composer, bar, sent) = composer(.denied)
        composer.handle(.handsFree)
        #expect(bar.voiceOverlay == nil && composer.phase == .idle)
        #expect(await settle { sent.denied == 1 })
        #expect(composer.phase == .idle && bar.voiceOverlay == nil)
    }

    /// The recorder goes on in a bar that stands in for its own (the comments
    /// sheet's, over the keys) and comes back with its take.
    @Test func theRecorderMovesToAStandInBarAndBack() async {
        let (composer, bar, sent) = composer()
        let standIn = CommentsInputBar(), host = UIView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        // Kept here: the recorder holds its own bar's host weakly.
        let home = UIView(frame: host.bounds)
        home.addSubview(bar)
        composer.attach(to: bar, host: home)
        standIn.mirrorLook(of: bar)
        host.addSubview(standIn)
        #expect(standIn.trailingFace == .emptySend, "a microphone nothing listens to")
        composer.standIn(standIn, host: host)
        #expect(standIn.trailingFace == .microphone)
        standIn.debugTapTrailing()
        #expect(standIn.voiceOverlay === composer.debugStrip && standIn.debugShowsVoiceDelete)
        #expect(bar.voiceOverlay == nil)
        #expect(await settle { composer.recorder.state == .recording })

        composer.returnHome()
        #expect(composer.phase == .locked && bar.voiceOverlay === composer.debugStrip && bar.debugShowsVoiceDelete)
        #expect(composer.debugStrip.isDescendant(of: bar) && standIn.voiceOverlay == nil && !standIn.debugShowsVoiceDelete)
        device.currentTime = 3
        bar.debugTapTrailing()
        #expect(sent.takes.count == 1 && bar.voiceOverlay == nil)
    }

    /// The strip is laid out the moment it shows, before the bubble's grow
    /// spring: its parts no longer fly in from the field's top-left corner
    /// (the owner, 2026-11-07).
    @Test func theStripIsLaidOutTheMomentItShows() {
        let bar = CommentsInputBar()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        bar.frame = CGRect(x: 0, y: 700, width: 390, height: 120)
        window.addSubview(bar)
        window.isHidden = false
        defer { window.isHidden = true }
        bar.layoutIfNeeded()
        let strip = VoiceRecordingStrip()
        strip.setTime(0, remaining: nil) // as the composer does, before it shows
        bar.showVoiceOverlay(strip)
        #expect(strip.bounds.width > 0 && strip.bounds.height > 0, "the strip waits for a later pass: \(strip.frame)")
        #expect(strip.debugTimerFrame.width > 0, "the time waits for a later pass")
    }

    /// Locked in sight, the strip springs from the hint to the bars and its
    /// buttons, and ends on the locked bar's parts.
    @Test func aLockInSightEndsOnTheLockedBar() async {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 100))
        window.isHidden = false
        defer { window.isHidden = true }
        let strip = VoiceRecordingStrip(frame: CGRect(x: 0, y: 0, width: 300, height: 44))
        window.addSubview(strip)
        strip.layoutIfNeeded()
        strip.apply(.locked, animated: true)
        #expect(strip.debugShowsWaveform)
        #expect(strip.debugVisibleControls == ["Pause recording"])
        #expect(await settle { strip.debugTimerFrame.width == 0 || strip.debugHidesTimer }, "the hint's time stayed")
    }

    /// The lock leaves once the take is locked — after its way out, not at
    /// once — and the next hold's lock is not taken away by it.
    @Test func theLockLeavesAndANewHoldKeepsItsOwn() async {
        let (composer, bar, _) = composer()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        bar.frame = CGRect(x: 0, y: 700, width: 390, height: 120)
        window.addSubview(bar)
        window.isHidden = false
        defer { window.isHidden = true }
        // The window is the host the lock rises in (the helper's own is gone).
        composer.attach(to: bar, host: window)
        bar.layoutIfNeeded()
        composer.handle(.began)
        #expect(await settle { composer.phase == .holding(revealed: true) })
        #expect(composer.debugLock.superview != nil)
        composer.handle(.moved(leading: 0, up: 101))
        #expect(composer.phase == .locked)
        #expect(await settle { composer.debugLock.superview == nil }, "the lock stayed")
    }

    /// VoiceOver records from the field's own action — holding is
    /// impractical, and the bubble is the emote button.
    @Test func voiceOverRecordsFromTheField() async {
        let (composer, bar, _) = composer()
        let action = bar.debugTextView.accessibilityCustomActions?.first { $0.name == "Record voice message" }
        #expect(action != nil)
        if let action { _ = action.actionHandler?(action) }
        #expect(await settle { composer.phase != .idle }, "VoiceOver's action recorded nothing")
    }

    /// A post's comments from a source that carries no voice (#2308, #2309):
    /// the send in the own bubble, dimmed over an empty field, and no voice:
    /// neither hold records, and nothing promises it.
    @Test func aPostsFieldWithoutVoiceHasTheOwnBubbleAndNoVoice() {
        let bar = CommentsInputBar()
        bar.frame = CGRect(x: 0, y: 0, width: 390, height: 120)
        bar.configuration.voice = .none
        bar.onVoiceHold = { _ in }
        bar.layoutIfNeeded()
        #expect(bar.configuration.voice == .none)
        #expect(!bar.speaksFromField)
        #expect(!bar.debugFieldHoldBegins, "a comment's field records")
        #expect(bar.trailingFace == .emptySend && !bar.debugMicrophoneHoldBegins)
        #expect(!bar.debugTrailingIsEnabled)
        #expect(bar.debugTextView.accessibilityCustomActions == nil)
    }

    final class Joins {
        var pairs: [[TimeInterval]] = []
    }

    /// Listened back, the take is closed — and the 🎙 stays: it records on
    /// from the take's end, and the two parts go as one (the owner,
    /// 2026-11-08).
    @Test func afterAListenBackTheMicRecordsOnAndBothPartsGoAsOne() async {
        let joins = Joins()
        let (composer, bar, sent) = composer(join: { first, second in
            joins.pairs.append([first.duration, second.duration])
            return VoiceDraft(fileURL: first.fileURL, duration: first.duration + second.duration, waveform: first.waveform)
        })
        composer.handle(.began)
        #expect(await settle { composer.phase == .holding(revealed: true) })
        composer.handle(.moved(leading: 0, up: 101))
        composer.handle(.ended(leading: 0))
        device.currentTime = 3
        composer.debugStrip.debugTap("Pause recording")
        composer.debugStrip.debugTap("Play recording")
        #expect(composer.phase == .paused(resumable: false), "the listen back did not close the take")
        #expect(composer.debugStrip.debugVisibleControls.contains("Record more"), "the mic left after the listen back")
        composer.debugStrip.debugTap("Record more")
        #expect(await settle { composer.phase == .locked }, "the mic did not record on")
        device.currentTime = 2
        bar.debugTapTrailing()
        #expect(await settle { sent.takes.count == 1 }, "nothing was sent")
        #expect(joins.pairs == [[3, 2]], "the two parts were not joined, first then second")
        #expect(sent.takes.first?.duration == 5)
    }

    /// A second part under a second is dropped: the part before is sent.
    @Test func aRecordOnUnderASecondSendsThePartBefore() async {
        let joins = Joins()
        let (composer, bar, sent) = composer(join: { first, second in
            joins.pairs.append([first.duration, second.duration])
            return first
        })
        composer.handle(.began)
        #expect(await settle { composer.phase == .holding(revealed: true) })
        composer.handle(.moved(leading: 0, up: 101))
        device.currentTime = 4
        composer.debugStrip.debugTap("Pause recording")
        composer.debugStrip.debugTap("Play recording")
        composer.debugStrip.debugTap("Record more")
        #expect(await settle { composer.phase == .locked })
        device.currentTime = 0.4
        bar.debugTapTrailing()
        #expect(await settle { sent.takes.count == 1 })
        #expect(joins.pairs.isEmpty)
        #expect(sent.takes.first?.duration == 4)
    }

    /// The lock sinks back into the bubble it rose from (the owner,
    /// 2026-11-08: it rose on its way out).
    @Test func theLockSinksBackIntoTheBubble() async {
        let (composer, bar, _) = composer()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        bar.frame = CGRect(x: 0, y: 700, width: 390, height: 120)
        window.addSubview(bar)
        window.isHidden = false
        defer { window.isHidden = true }
        composer.attach(to: bar, host: window)
        bar.layoutIfNeeded()
        composer.handle(.began)
        #expect(await settle { composer.phase == .holding(revealed: true) })
        let resting = composer.debugLock.center.y
        composer.handle(.moved(leading: 0, up: 101))
        #expect(composer.debugLock.superview != nil, "the lock left at once")
        #expect(composer.debugLock.transform.ty > 0, "the lock rose on its way out")
        #expect(composer.debugLock.center.y == resting)
    }

    /// Focused, the field writes: the host's placeholder at the text's start,
    /// and no voice hold or VoiceOver recording (the owner, 2026-11-08). The
    /// microphone beside it records, the keys up (#3160).
    @Test func aFocusedFieldWritesAndItsMicrophoneRecords() async throws {
        let (composer, bar, _) = composer()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        bar.frame = CGRect(x: 0, y: 700, width: 390, height: 120)
        window.addSubview(bar)
        window.makeKeyAndVisible()
        // ⚠️ Focused, but with no system keyboard (`raisesNoKeyboard`), and
        // given back however the test ends.
        defer {
            bar.debugTextView.resignFirstResponder()
            window.isHidden = true
        }
        bar.debugTextView.raisesNoKeyboard()
        bar.defaultPlaceholder = "Message…"
        bar.layoutIfNeeded()
        #expect(bar.debugPlaceholder == "Message…")
        #expect(bar.debugFieldHoldBegins)
        let resting = bar.debugPlaceholderFrame.minX
        bar.debugTextView.becomeFirstResponder()
        try #require(bar.debugTextView.isFirstResponder, "the field took no focus")
        bar.layoutIfNeeded()
        #expect(bar.debugPlaceholder == "Message…")
        #expect(bar.debugPlaceholderAlignment == .natural)
        #expect(abs(bar.debugPlaceholderFrame.minX - resting) < 0.5, "the words moved on focus")
        #expect(!bar.debugFieldHoldBegins, "the focused field's long press records")
        #expect(bar.trailingFace == .microphone && bar.debugMicrophoneHoldBegins)
        #expect(bar.debugTextView.accessibilityCustomActions?.isEmpty ?? true, "VoiceOver still records from the focused field")
        bar.debugTextView.resignFirstResponder()
        #expect(bar.debugFieldHoldBegins)
        #expect(composer.phase == .idle)
    }

    /// ▶︎ to ❚❚, and ❚❚ to 🎙: only the faces change. The row does not spring
    /// (laid out in a spring, the chip's time flew in from its corner and
    /// the symbol's Replace stuttered under a moving frame: the owner's
    /// video, 2026-11-08), and the chip keeps its place and width though ▶︎,
    /// ❚❚ and ● are not the same width. A change that opens or closes the
    /// row still springs.
    @Test func aFaceChangeNeitherSpringsNorMovesTheChip() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 100))
        window.isHidden = false
        defer { window.isHidden = true }
        let strip = VoiceRecordingStrip(frame: CGRect(x: 0, y: 0, width: 300, height: 44))
        window.addSubview(strip)
        strip.apply(.locked)
        strip.setTime(6, remaining: nil)
        strip.layoutIfNeeded()
        strip.apply(.paused(resumable: true, playing: false), animated: true)
        #expect(strip.debugSpringCount == 0, "pausing sprang the row")
        let chip = strip.debugChipFrame
        strip.apply(.paused(resumable: false, playing: true), animated: true)
        strip.setTime(0, remaining: nil)
        strip.layoutIfNeeded()
        #expect(strip.debugSpringCount == 0, "playing back sprang the row")
        // Within a hundredth of a point: Auto Layout's arithmetic differs in
        // the last bits from one pass to the next (11.333…332 vs …336), a
        // difference no screen draws.
        let moved = strip.debugChipFrame
        let still = [moved.minX - chip.minX, moved.minY - chip.minY, moved.width - chip.width, moved.height - chip.height]
            .allSatisfy { abs($0) < 0.01 }
        #expect(still, "the chip moved: \(moved) vs \(chip)")
        strip.apply(.recording, animated: true)
        #expect(strip.debugSpringCount == 1, "a change of parts no longer springs")
    }

    /// The bars cross-dissolve when they change source — the take listened
    /// back, then the take recording on — and redraw at once otherwise
    /// (the owner, 2026-11-08).
    @Test func theBarsCrossDissolveToAnotherSourceOnly() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 100))
        window.isHidden = false
        defer { window.isHidden = true }
        let strip = VoiceRecordingStrip(frame: CGRect(x: 0, y: 0, width: 300, height: 44))
        window.addSubview(strip)
        strip.apply(.locked)
        strip.layoutIfNeeded()
        strip.appendLevel(0.5)
        strip.appendLevel(0.6)
        #expect(strip.debugWaveformTransitions == 0, "the first bars or the same source dissolved")
        strip.apply(.paused(resumable: false, playing: false))
        strip.showTake(levels: Array(repeating: 12, count: 100), duration: 4, progress: 0)
        strip.showTake(levels: Array(repeating: 12, count: 100), duration: 4, progress: 0.5)
        #expect(strip.debugWaveformTransitions == 1, "live to the take did not dissolve once")
        strip.apply(.locked)
        strip.appendLevel(0.4)
        strip.appendLevel(0.3)
        #expect(strip.debugWaveformTransitions == 2, "the take to live did not dissolve once")
        // A new take starts from nothing: no dissolve into its first bars.
        strip.apply(.recording)
        strip.apply(.locked)
        strip.appendLevel(0.4)
        #expect(strip.debugWaveformTransitions == 2)
    }

    /// TWO SIZES (the owner on the device, 2026-12-26; reverses the larger emote
    /// button of 2026-11-08): the tools in the field are a step smaller than what
    /// is alone in a bubble ("+", the microphone), and one size between them, so
    /// the words read first.
    @Test func theFieldsToolsAreSmallerThanTheBubblesGlyphs() throws {
        let emote = try #require(CommentsInputBar.emoteImage), keyboard = try #require(CommentsInputBar.keyboardImage)
        let microphone = try #require(CommentsInputBar.microphoneImage)
        #expect(emote.size.height < microphone.size.height * 0.95, "\(emote.size), \(microphone.size)")
        let tools = try [CommentsInputBar.blockEmoteImage, ComposerBlockEnd.microphone].map { try #require($0) }
        for tool in tools {
            #expect(abs(tool.size.height - emote.size.height) <= emote.size.height * 0.1, "\(tool.size), \(emote.size)")
        }
        #expect(max(keyboard.size.width, emote.size.width) <= CommentsInputBar.Metrics.emoteSlotWidth)
        let (_, bar, _) = composer()
        #expect(bar.attachButton.configuration?.image == AppSymbol.plus.image(role: .control, CommentsInputBar.rowGlyphConfiguration))
    }

    /// The microphone and the send are ONE item of a bar, made again under its
    /// identifier (the owner, 2026-12-26: UIKit's own content morph, which only
    /// a bar's items play). The next letters of a draft leave the item alone, or
    /// the morph would start over at each of them; the row never moves.
    @Test func theMicrophoneBecomesTheSendAsABarsItemDoes() throws {
        let (_, bar, _) = composer()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        bar.frame = CGRect(x: 0, y: 700, width: 390, height: 120)
        window.addSubview(bar)
        window.isHidden = false
        defer { window.isHidden = true }
        bar.layoutIfNeeded()
        let place = bar.debugOwnBubbleFrame, field = bar.field.frame
        var last = try #require(bar.debugTrailingItem)
        let identifier = try #require(last.identifier, "the bubble swells at each change")
        for draft in ["h", "", "h", "he", "hey"] {
            bar.draftText = draft
            let item = try #require(bar.debugTrailingItem, "\(draft.debugDescription)"), microphone = draft.isEmpty
            #expect((item === last) == (draft.count > 1), "\(draft.debugDescription): the morph")
            #expect(item.identifier == identifier && bar.bubbleBar.items?.count == 1)
            #expect(item.image == (microphone ? TrailingBubbleBar.microphone : TrailingBubbleBar.arrow))
            #expect(item.style == (microphone ? .plain : .prominent))
            #expect(bar.debugOwnBubbleFrame == place && bar.field.frame == field, "\(draft.debugDescription): the row moved")
            last = item
        }
        #expect(bar.ownBubbleGlass.effect == nil, "a second glass under the bar's")
        // The bar is drawn at the row's size, on the bubble's place.
        let drawn = bar.bubbleBar.frame
        #expect(abs(drawn.midX - place.midX) < 0.5 && abs(drawn.midY - place.midY) < 0.5 && abs(drawn.width - place.width) < 0.5, "\(drawn)")
    }

    /// ⚠️ A bar laid out for the first time inside an animation — a push,
    /// the keyboard — lays its buttons and glyphs out at once: they grew from
    /// a zero frame at the top-left corner (the owner, 2026-11-08: the emote
    /// button came in from there).
    @Test func aFirstLayoutInsideAnAnimationAnimatesNoButton() {
        let (_, bar, _) = composer()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.isHidden = false
        defer { window.isHidden = true }
        bar.removeFromSuperview()
        bar.draftText = "hi"
        bar.frame = CGRect(x: 0, y: 700, width: 390, height: 120)
        window.addSubview(bar)
        UIView.animate(withDuration: 1) { window.layoutIfNeeded() }
        func frameAnimations(_ view: UIView) -> [String] {
            (view.layer.animationKeys() ?? []).filter { $0.hasPrefix("position") || $0.hasPrefix("bounds") }
                .map { "\(type(of: view)).\($0) \((view.layer.animation(forKey: $0) as? CABasicAnimation)?.fromValue ?? "") \(view.frame)" }
                + view.subviews.flatMap(frameAnimations)
        }
        #expect(frameAnimations(bar.emoteButton).isEmpty, "the emotes grew from a zero frame")
        #expect(frameAnimations(bar.bubbleBar).isEmpty, "the bubble grew from a zero frame: \(frameAnimations(bar.bubbleBar))")
        #expect(bar.emoteButton.frame.minX > 0, "the emotes are still at the corner")
        // Later layouts animate as asked: the keyboard's rise rides its block.
        bar.setNeedsLayout()
        UIView.animate(withDuration: 1) { bar.frame.origin.y = 600; window.layoutIfNeeded() }
        #expect(!(bar.layer.animationKeys() ?? []).isEmpty, "a later layout no longer animates")
    }

    /// A post's comments record a voice comment (#2309, 3), but a bar with
    /// no recorder attached promises nothing: its hold never begins. A host
    /// that turns the voice off has no hold either.
    @Test func aPostsComposerHoldsOnlyWithARecorder() {
        let bar = CommentsInputBar()
        #expect(bar.configuration.voice == .comment)
        #expect(!bar.debugFieldHoldBegins, "no recorder attached")
        bar.configuration.voice = .none
        #expect(!bar.speaksFromField)
        #expect(!bar.debugFieldHoldBegins)
    }
}

/// A screen leaving under a finger, which the test lets go.
@MainActor
private final class FingerTransition: NSObject, UIViewControllerTransitionCoordinator {
    private typealias Step = (any UIViewControllerTransitionCoordinatorContext) -> Void
    private var changes: [Step] = []
    private var ends: [Step] = []
    private let container = UIView()
    private(set) var isCancelled = false
    private(set) var isInteractive = true

    func letGo(cancelled: Bool) {
        isCancelled = cancelled
        isInteractive = false
        changes.forEach { $0(self) }
    }

    /// A finger takes the transition back on its way: told too.
    func catchAgain() {
        isCancelled = false
        isInteractive = true
        changes.forEach { $0(self) }
    }

    /// The transition's end, whatever told of the finger.
    func end(cancelled: Bool) {
        isCancelled = cancelled
        isInteractive = false
        ends.forEach { $0(self) }
    }

    func animate(
        alongsideTransition animation: ((any UIViewControllerTransitionCoordinatorContext) -> Void)?,
        completion: ((any UIViewControllerTransitionCoordinatorContext) -> Void)? = nil
    ) -> Bool {
        completion.map { ends.append($0) }
        return true
    }

    func animateAlongsideTransition(
        in view: UIView?,
        animation: ((any UIViewControllerTransitionCoordinatorContext) -> Void)?,
        completion: ((any UIViewControllerTransitionCoordinatorContext) -> Void)? = nil
    ) -> Bool { true }

    func notifyWhenInteractionEnds(
        _ handler: @escaping (any UIViewControllerTransitionCoordinatorContext) -> Void
    ) {}
    func notifyWhenInteractionChanges(
        _ handler: @escaping (any UIViewControllerTransitionCoordinatorContext) -> Void
    ) { changes.append(handler) }

    var isAnimated: Bool { true }
    var presentationStyle: UIModalPresentationStyle { .pageSheet }
    var initiallyInteractive: Bool { true }
    var isInterruptible: Bool { false }
    var transitionDuration: TimeInterval { 0.35 }
    var percentComplete: CGFloat { 0 }
    var completionVelocity: CGFloat { 1 }
    var completionCurve: UIView.AnimationCurve { .easeInOut }
    var containerView: UIView { container }
    var targetTransform: CGAffineTransform { .identity }
    func viewController(forKey key: UITransitionContextViewControllerKey) -> UIViewController? { nil }
    func view(forKey key: UITransitionContextViewKey) -> UIView? { nil }
}
