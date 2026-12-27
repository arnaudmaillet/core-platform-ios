import AVFoundation
import CoreModels
import DesignSystem
import Testing
import UIKit
import VoiceKit
@testable import ThreadKit

/// A voice take in the one field (#3170, the owner 2026-12-25): recorded in the
/// bar's place, nothing above it, and the bar has its field back however it
/// ends. The recorder is the app's, over a fake microphone.
@MainActor
struct QuickComposerTakeTests {
    private final class BarItem: UIView, LentField {
        var capsuleInWindow: CGRect? { window.map { convert(bounds, to: $0) } }
        var restingWords: LentFieldWords? {
            LentFieldWords(text: "Add a comment…", font: .appFont(forTextStyle: .body), ink: .secondaryLabel, leading: 17)
        }
        var neighbour: (any LentField)?
        private(set) var timesLent = 0
        /// Told as it is given back, the composer's field still over it.
        var onReturn: (() -> Void)?
        var isLent = false {
            didSet {
                if isLent, !oldValue { timesLent += 1 }
                if !isLent, oldValue { onReturn?() }
            }
        }
        /// Swollen about its centre, as UIKit's glass under a finger.
        var isPressed = false {
            didSet { transform = isPressed ? CGAffineTransform(scaleX: 1.04, y: 1.04) : .identity }
        }
        var capsuleAtRest: CGRect? {
            CGRect(
                x: center.x - bounds.width / 2, y: center.y - bounds.height / 2,
                width: bounds.width, height: bounds.height
            )
        }
    }

    private final class Session: VoiceAudioSessionControlling {
        var isInputAvailable = true
        func setCategory(_ category: AVAudioSession.Category, mode: AVAudioSession.Mode, options: AVAudioSession.CategoryOptions) throws {}
        func setActive(_ active: Bool, options: AVAudioSession.SetActiveOptions) throws {}
    }

    private final class Permission: VoiceMicrophonePermission {
        var state = VoicePermissionState.granted
        /// Told while the system's question is up.
        var asks: (() async -> Void)?
        func request() async -> Bool {
            await asks?()
            state = .granted
            return true
        }
    }

    private final class Microphone: VoiceRecordingDevice {
        var currentTime: TimeInterval = 3
        func prepare(writingTo url: URL) throws { FileManager.default.createFile(atPath: url.path, contents: Data([0])) }
        func record() -> Bool { true }
        func pause() {}
        private(set) var stops = 0
        func stop() { stops += 1 }
        /// Held, it opens only when told (`opens`).
        var isSlow = false
        private var opening: CheckedContinuation<Void, Never>?
        var isOpening: Bool { opening != nil }
        func open(writingTo url: URL) async throws {
            try prepare(writingTo: url)
            if isSlow { await withCheckedContinuation { opening = $0 } }
        }
        func opens() {
            isSlow = false
            opening?.resume()
            opening = nil
        }
        func meter() -> (average: Float, peak: Float) { (-20, -10) }
    }

    private final class Ticker: VoiceTicking {
        func start(interval: TimeInterval, _ tick: @escaping @MainActor () -> Void) {}
        func stop() {}
    }

    private final class Clock {
        var now = Date(timeIntervalSince1970: 0)
    }

    @MainActor private final class Stage {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let field = BarItem(frame: CGRect(x: 28, y: 798, width: 286, height: 48))
        let read = BarItem(frame: CGRect(x: 326, y: 798, width: 48, height: 48))
        let composer = QuickComposer(followsSystemKeyboard: false)
        let recorder: VoiceComposer
        let microphone = Microphone()
        let permission = Permission()
        private let clock: Clock
        var sent = 0
        var bar: CommentsInputBar { composer.bar }

        init(neighbour: Bool = true, rightToLeft: Bool = false) {
            let microphone = microphone
            let clock = Clock()
            self.clock = clock
            recorder = VoiceComposer(
                recorder: VoiceRecorder(
                    session: Session(), permission: permission, makeDevice: { microphone }, ticker: Ticker(),
                    notifications: NotificationCenter(), focus: AudioFocus(), keepAwake: { _ in }
                ),
                draftKey: nil, now: { clock.now }
            )
            window.rootViewController = UIViewController()
            window.makeKeyAndVisible()
            if rightToLeft {
                window.traitOverrides.layoutDirection = .rightToLeft
                composer.host.semanticContentAttribute = .forceRightToLeft
                bar.semanticContentAttribute = .forceRightToLeft
                field.frame.origin.x = 402 - field.frame.maxX
                read.frame.origin.x = 402 - read.frame.maxX
            }
            window.addSubview(field)
            window.addSubview(read)
            field.neighbour = neighbour ? read : nil
            if !neighbour { field.frame = CGRect(x: 28, y: 798, width: 346, height: 48) }
            recorder.onSend = { [unowned self] _ in sent += 1 }
            recorder.onPhaseChange = { [unowned self] phase in if phase == .idle { composer.voiceTakeEnded() } }
            recorder.attach(to: bar, host: composer.surface)
        }

        /// The bar's field held until the take shows.
        func hold() async -> Bool {
            down()
            return await QuickComposerTakeTests.settle { self.recorder.phase == .holding(revealed: true) }
        }

        func down() {
            composer.present(for: "p1", in: window, from: field, raisesKeys: false)
            composer.relayVoiceHold(.began)
        }

        func lift(after seconds: TimeInterval = 3) {
            clock.now += seconds
            composer.relayVoiceHold(.ended(leading: 0))
        }

        /// The disc is home: the row's last bubble is the kept take's send.
        func sendIsHome() async -> Bool {
            await QuickComposerTakeTests.settle { self.bar.debugTrailingLabel == "Send voice message" }
        }

        /// Where the resting words stand, in the window.
        var words: CGRect { bar.docking.words.convert(bar.docking.words.bounds, to: window) }
        /// The composer's field as laid out and moved, in the window.
        var standing: CGRect { bar.field.convert(bar.field.bounds, to: window) }
    }

    /// Looks until `condition` holds. ⚠️ A budget of looks, never a clock: on a
    /// starved runner three looks took 25 s (#2392).
    fileprivate static func settle(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<3_000 {
            await Task.yield()
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    private static func near(_ one: CGRect, _ other: CGRect, within limit: CGFloat = 0.5) -> Bool {
        [one.minX - other.minX, one.maxX - other.maxX, one.minY - other.minY, one.maxY - other.maxY]
            .allSatisfy { abs($0) < limit }
    }

    /// Held, the take shows in the bar's capsule and nowhere else: no second
    /// field, no emote row, no avatar; the mic where the next item stood.
    @Test(arguments: [false, true])
    func aHeldTakeIsInTheBarsOneField(rightToLeft: Bool) async {
        let stage = Stage(rightToLeft: rightToLeft)
        defer { stage.window.isHidden = true }
        #expect(await stage.hold())
        #expect(stage.field.isLent && stage.read.isLent, "two fields in the bar")
        #expect(Self.near(stage.standing, stage.field.frame), "\(stage.standing) for \(stage.field.frame)")
        #expect(stage.recorder.debugStrip.isDescendant(of: stage.bar.field))
        #expect(!stage.composer.accessoryRow.isShown, "the emote row stands over the page")
        #expect(stage.bar.leadingBubble.effect == nil && stage.bar.leadingBubble.contentView.alpha == 0)
        #expect(stage.bar.docking.words.alpha == 0 && stage.bar.placeholderLabel.alpha == 0, "words under the take")
        let mic = stage.bar.debugOwnBubbleFrame
        let place = stage.bar.convert(mic, to: stage.window)
        #expect(stage.bar.isVoiceHolding && abs(place.midX - stage.read.frame.midX) < 12, "the mic is at \(place)")
    }

    /// Alone in the bar, the field gives the mic the room at its end.
    @Test func withNothingBesideItTheFieldMakesRoomForTheMic() async {
        let stage = Stage(neighbour: false)
        defer { stage.window.isHidden = true }
        #expect(await stage.hold())
        let mic = stage.bar.convert(stage.bar.debugOwnBubbleFrame, to: stage.window)
        #expect(abs(stage.standing.minX - stage.field.frame.minX) < 0.5)
        #expect(mic.midX < stage.field.frame.maxX && mic.midX > stage.standing.maxX, "the mic is at \(mic)")
    }

    /// Locked, the bin and the take's controls share the line: from where the
    /// field began to the end of the bar, nothing above it.
    @Test func aLockedTakeKeepsTheLine() async {
        let stage = Stage()
        defer { stage.window.isHidden = true }
        #expect(await stage.hold())
        stage.composer.relayVoiceHold(.moved(leading: 0, up: 130))
        stage.lift()
        #expect(stage.recorder.phase == .locked)
        let bin = stage.bar.leadingBubble.convert(stage.bar.leadingBubble.bounds, to: stage.window)
        #expect(stage.bar.debugShowsVoiceDelete && stage.bar.leadingBubble.contentView.alpha == 1)
        #expect(abs(bin.minX - stage.field.frame.minX) < 0.5 && abs(bin.midY - stage.field.frame.midY) < 0.5, "\(bin)")
        #expect(abs(stage.standing.minX - bin.maxX - Spacing.sm) < 0.5)
        let send = stage.bar.convert(stage.bar.debugOwnBubbleFrame, to: stage.window)
        #expect(abs(send.maxX - stage.read.frame.maxX) < 0.5, "the send is at \(send)")
        #expect(abs(stage.standing.maxX - (send.minX - Spacing.sm)) < 0.5, "\(stage.standing)")
        #expect(stage.bar.emoteButton.alpha == 0, "the emote under the pause")
        #expect(abs(stage.standing.midY - stage.field.frame.midY) < 0.5)
        #expect(!stage.composer.accessoryRow.isShown)
        // A touch on the page leaves it there.
        stage.composer.debugTouchOutside()
        #expect(stage.composer.isPresented && !stage.composer.isLeaving && stage.recorder.phase == .locked)
    }

    /// A locked take's send takes its touch, where the microphone stood: from
    /// the bar, and over the keys as every composer.
    @Test(arguments: [false, true])
    func aLockedTakesSendTakesItsTouch(overTheKeys: Bool) async throws {
        let stage = Stage()
        defer { stage.window.isHidden = true }
        if overTheKeys {
            stage.composer.present(for: "p1", in: stage.window, from: stage.field)
            stage.composer.debugKeys(up: true)
            stage.recorder.handle(.began)
            #expect(await Self.settle { stage.recorder.phase == .holding(revealed: true) })
        } else {
            #expect(await stage.hold())
        }
        stage.recorder.handle(.moved(leading: 0, up: 130))
        #expect(stage.recorder.phase == .locked)
        #expect(await stage.sendIsHome(), "the microphone never became the send")
        stage.window.layoutIfNeeded()
        let send = stage.bar.convert(stage.bar.debugOwnBubbleFrame, to: stage.window)
        let hit = stage.window.hitTest(CGPoint(x: send.midX, y: send.midY), with: nil)
        let button: UIView = overTheKeys ? stage.bar.block.end : stage.bar.bubbleBar
        #expect(hit?.isDescendant(of: button) == true, "the touch went to \(String(describing: hit))")
    }

    enum Ending: CaseIterable {
        case sent, slidAway, lockedAndSent, lockedAndThrownAway, takenBySystem, underASecond
    }

    /// However it ends, the bar has its field back, and the next composer
    /// starts as new.
    @Test(arguments: Ending.allCases)
    func everyEndingGivesTheFieldBack(ending: Ending) async {
        let stage = Stage()
        defer { stage.window.isHidden = true }
        #expect(await stage.hold())
        switch ending {
        case .sent: stage.lift()
        case .slidAway: stage.composer.relayVoiceHold(.moved(leading: 100, up: 0))
        case .takenBySystem: stage.composer.relayVoiceHold(.cancelled)
        case .underASecond: stage.lift(after: 0.1)
        case .lockedAndSent:
            stage.composer.relayVoiceHold(.moved(leading: 0, up: 130))
            #expect(await stage.sendIsHome())
            stage.bar.debugTapTrailing()
        case .lockedAndThrownAway:
            stage.composer.relayVoiceHold(.moved(leading: 0, up: 130))
            #expect(await stage.sendIsHome())
            stage.bar.debugTapVoiceDelete()
        }
        #expect(await Self.settle { !stage.composer.isPresented }, "the composer stays")
        #expect(!stage.field.isLent && !stage.read.isLent, "the bar has not its items back")
        #expect(stage.sent == ([.sent, .lockedAndSent].contains(ending) ? 1 : 0))
        #expect(stage.composer.host.superview == nil && stage.composer.source == nil)
        // It fades beside the field's way home, and both end within a frame:
        // either may be told first.
        #expect(await Self.settle { stage.bar.debugHoldGlyph.isHidden }, "the hold's mic never goes")

        stage.composer.present(for: "p1", in: stage.window, from: stage.field)
        stage.composer.debugKeys(up: true)
        #expect(stage.composer.accessoryRow.isShown && stage.bar.docking.surrounds && !stage.composer.rider.isHidden)
        #expect(!stage.bar.debugShowsVoiceDelete, "the bin is left in the avatar's place")
        #expect(stage.bar.trailingFace == .microphone && stage.bar.debugHoldGlyph.isHidden, "the hold's mic is left there")
        #expect(stage.bar.block.end.worn?.face == .microphone && stage.bar.debugTrailingItem == nil)
        #expect(stage.bar.emoteButton.alpha == 1 && !stage.bar.emoteButton.isHidden)
        #expect(stage.bar.textView.alpha == 1 && !stage.bar.textView.isHidden)
    }

    /// The held disc leaves the bar as it was: no resting microphone put on it
    /// on its way out (filmed, 2026-12-25).
    @Test(arguments: [true, false])
    func noMicrophoneOnTheDiscsWayOut(sent: Bool) async {
        let stage = Stage()
        defer { stage.window.isHidden = true }
        #expect(await stage.hold())
        var glyphsOnTheWay: [UIImage?] = []
        stage.field.onReturn = { [unowned stage] in
            glyphsOnTheWay.append(stage.bar.debugTrailingItem?.image)
        }
        if sent { stage.lift() } else { stage.composer.relayVoiceHold(.moved(leading: 100, up: 0)) }
        #expect(stage.bar.debugTrailingItem == nil)
        #expect(await Self.settle { !stage.composer.isPresented })
        #expect(glyphsOnTheWay.count == 1 && glyphsOnTheWay.allSatisfy { $0 == nil })
    }

    /// Lifted before the take shows, or a touch elsewhere meanwhile: the bar
    /// never lent its field, and nothing is recorded.
    @Test(arguments: [true, false])
    func aHoldTooShortNeverTouchesTheBar(lifted: Bool) async {
        let stage = Stage()
        defer { stage.window.isHidden = true }
        stage.down()
        #expect(stage.composer.rider.isHidden, "the composer shows before its take")
        if lifted { stage.lift(after: 0.1) } else { stage.composer.debugTouchOutside() }
        #expect(await Self.settle { !stage.composer.isPresented && stage.recorder.phase == .idle })
        #expect(stage.field.timesLent == 0 && stage.read.timesLent == 0 && stage.sent == 0)
    }

    /// Over the keys, a reply's hold: the emote row goes while the take is in
    /// the field and comes back after it; the field folds to one line on the same
    /// foot (#3160).
    @Test func overTheKeysTheEmoteRowGoesWhileItRecords() async {
        let stage = Stage()
        defer { stage.window.isHidden = true }
        stage.composer.present(for: "p1", in: stage.window, from: stage.field)
        stage.composer.debugKeys(up: true)
        #expect(stage.composer.accessoryRow.isShown)
        let before = stage.standing
        stage.recorder.handle(.began)
        #expect(await Self.settle { stage.recorder.phase == .holding(revealed: true) })
        #expect(!stage.composer.accessoryRow.isShown, "the emote row stays over the take")
        stage.window.layoutIfNeeded()
        let during = stage.standing
        #expect(abs(during.maxY - before.maxY) < 0.5 && abs(during.minX - before.minX) < 0.5 && abs(during.maxX - before.maxX) < 0.5)
        #expect(abs(during.height - ComposerBlock.toolsHeight) < 0.5 && before.height > during.height + 10, "\(before) then \(during)")
        // A touch on the page, or a swipe down: the take, and the reply, stay.
        stage.composer.debugTouchOutside()
        #expect(!stage.composer.isLeaving && stage.recorder.phase == .holding(revealed: true), "the page took it away")
        stage.recorder.handle(.cancelled)
        #expect(stage.composer.accessoryRow.isShown && stage.composer.isPresented)
    }

    // MARK: - The microphone opens behind the interface (#3173)

    /// The take shows while the microphone still opens; lifted then, nothing is
    /// sent and the microphone closes.
    @Test func theTakeShowsBeforeItsMicrophoneIsOpen() async {
        let stage = Stage()
        defer { stage.window.isHidden = true }
        stage.microphone.isSlow = true
        #expect(await stage.hold(), "the take waits for the microphone")
        #expect(stage.microphone.isOpening && stage.field.isLent)
        stage.lift()
        #expect(await Self.settle { !stage.composer.isPresented })
        stage.microphone.opens()
        #expect(await Self.settle { stage.microphone.stops == 1 }, "the microphone is left open")
        #expect(stage.sent == 0 && stage.recorder.phase == .idle && !stage.field.isLent)
    }

    /// Locked while it opens, a pause waits for something to pause.
    @Test func aPauseWaitsForTheMicrophone() async {
        let stage = Stage()
        defer { stage.window.isHidden = true }
        stage.microphone.isSlow = true
        #expect(await stage.hold())
        #expect(await Self.settle { stage.microphone.isOpening })
        stage.composer.relayVoiceHold(.moved(leading: 0, up: 130))
        stage.recorder.debugStrip.debugTap("Pause recording")
        #expect(stage.recorder.phase == .locked, "paused with nothing recorded")
        stage.microphone.opens()
        #expect(await Self.settle {
            stage.recorder.debugStrip.debugTap("Pause recording")
            return stage.recorder.phase == .paused(resumable: true)
        })
    }

    /// Behind the system's question nothing shows, however long it stands.
    @Test func nothingShowsBehindTheSystemsQuestion() async {
        let stage = Stage()
        defer { stage.window.isHidden = true }
        stage.permission.state = .undetermined
        var shown: [VoiceComposer.Phase] = []
        stage.permission.asks = {
            try? await Task.sleep(for: .seconds(VoiceHoldGesture.revealDelay + 0.3))
            shown.append(stage.recorder.phase)
        }
        stage.down()
        #expect(await Self.settle { stage.recorder.phase == .idle && !shown.isEmpty })
        #expect(shown == [.holding(revealed: false)] && stage.field.timesLent == 0)
    }

    /// Sent while the microphone opens to record on: the take kept goes, and
    /// the microphone closes instead of recording behind.
    @Test func aTakeSentWhileItRecordsOnClosesTheMicrophone() async {
        let stage = Stage()
        defer { stage.window.isHidden = true }
        stage.composer.present(for: "p1", in: stage.window, from: stage.field)
        stage.composer.debugKeys(up: true)
        let take = FileManager.default.temporaryDirectory.appending(path: "take-\(UUID().uuidString).m4a")
        stage.recorder.restore(VoiceDraft(fileURL: take, duration: 3, waveform: []))
        #expect(stage.recorder.phase == .paused(resumable: false))
        stage.microphone.isSlow = true
        stage.recorder.debugStrip.debugTap("Record more")
        #expect(await Self.settle { stage.microphone.isOpening })
        #expect(await stage.sendIsHome())
        stage.bar.debugTapTrailing()
        #expect(stage.sent == 1)
        stage.microphone.opens()
        #expect(await Self.settle { stage.microphone.stops == 1 }, "it records behind")
        #expect(stage.recorder.phase == .idle)
    }

    // MARK: - Where the field lands (#3170)

    /// Taken over swollen under the finger, the field goes back to the bar's at
    /// rest, its words on the bar's own: neither moves as the bar's takes over.
    @Test(arguments: [false, true])
    func theFieldLandsOnTheBarsAtRest(rightToLeft: Bool) async throws {
        let stage = Stage(rightToLeft: rightToLeft)
        defer { stage.window.isHidden = true }
        let rest = stage.field.frame
        stage.field.isPressed = true
        #expect(await stage.hold())
        #expect(stage.standing.height > rest.height + 1, "it was not taken over as drawn")
        var landed: (field: CGRect, words: CGRect)?
        stage.field.onReturn = { landed = (stage.standing, stage.words) }
        stage.lift()
        #expect(await Self.settle { landed != nil && !stage.composer.isPresented })
        let end = try #require(landed)
        #expect(Self.near(end.field, rest, within: 0.05), "\(end.field) for \(rest)")
        let lead = rightToLeft ? rest.maxX - end.words.maxX : end.words.minX - rest.minX
        #expect(abs(lead - 17) < 0.05, "the words stand at \(lead)")
        #expect(abs(end.words.midY - rest.midY) < 0.5)
    }

    /// Locked, it keeps the bar's line, not the finger's.
    @Test func aLockedTakeStandsAtTheBarsHeight() async {
        let stage = Stage()
        defer { stage.window.isHidden = true }
        let rest = stage.field.frame
        stage.field.isPressed = true
        #expect(await stage.hold())
        stage.composer.relayVoiceHold(.moved(leading: 0, up: 130))
        #expect(abs(stage.standing.minY - rest.minY) < 0.05 && abs(stage.standing.maxY - rest.maxY) < 0.05,
                "\(stage.standing) for \(rest)")
    }
}
