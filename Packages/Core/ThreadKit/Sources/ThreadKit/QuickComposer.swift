import CoreModels
import DesignSystem
import EmoteKit
import UIKit

/// A quick comment over the post (#2760): the app's composer
/// (`CommentsInputBar`) docked on the keyboard, the post left as it is, no
/// sheet. ONE host for every surface that comments quickly — the media page
/// and the text page now, the post lists' inline composer next (#2442); a
/// second copy is not acceptable.
///
/// ```
///   ┌───────────────────────────────┐
///   │   post (untouched)            │  ← stays put, plays on; a tap here closes
///   │(👏 👑 👍 😆 🤣 😮 😍 🔥 →)     │  ← the accessory row, in glass (#2913)
///   │╭ Add a comment…            ╮│  ← the composer: one block of two lines
///   │╰ (◉)                  ☺  🎙 ╯│    (#3160), the one look of every host
///   │▓▓▓▓▓▓▓▓▓ keyboard ▓▓▓▓▓▓▓▓▓▓▓│  ← dark keys over media
///   └───────────────────────────────┘
/// ```
///
/// - **One look** (#2913, the owner 2026-12-13): what every host writes in,
///   one glass block of two lines, the words over the avatar, the emotes and
///   the microphone or the send (#3160, `CommentsInputBar+Block`). A voice held
///   in the bar keeps the bar's one line.
///   #2783's dark tray and plain field are gone; over a moving picture the
///   glass and the keys are dark, the glass UIKit's own as the bar's (#3170).
/// - **No veil over the page** (#3040, the owner 2026-12-19: « retirer
///   complètement ce voile foncé »): the keys come up and nothing darkens
///   the page — same colours, same brightness, the clip playing on, on
///   every host. #2913's 35–40 % dim is gone, and no lighter veil or
///   gradient stands in for it: the host covers the window transparent.
/// - **The row over it**: the reaction rail. A tap REACTS to the post (`onReact`,
///   reverses #2783's insert), the keys staying up. It stays while
///   you write, on the field's top (the owner, 2026-12-26).
///
/// - **One movement:** the bar stands on the window's keyboard guide, so it
///   rides up with the keys on their own curve.
/// - **The page holds still:** the host covers the window while it is up —
///   no page change, no side list, no back swipe reaches the page; a touch
///   outside the bar puts the keys away, and nothing else.
/// - **Send:** `send` posts the words; done, the composer closes with the
///   keys and the draft goes; thrown, it stays open with the words and says
///   so.
/// - **The draft is kept per target** through a dismissal, and comes back on
///   the next open.
/// - **It IS the field that opened it** (`present(…from:)`; #3170, the owner
///   2026-12-25: « il faudrait que ça soit le même input »): its own field
///   takes that field's capsule and words in the bar, rides up on the keys,
///   and brings them back — one capsule on screen throughout, never under the
///   keys (`QuickComposer+Rise`).
@MainActor
public final class QuickComposer {
    /// The composer: the host's to dress (its viewer, its voice recorder).
    public let bar = CommentsInputBar()
    /// The target being commented on while the composer is up.
    public private(set) var targetID: String?
    public var isPresented: Bool { targetID != nil }
    /// Posts `text` to `targetID`; a throw keeps the composer open with it.
    public var send: ((_ text: String, _ targetID: String) async throws -> Void)?
    /// A tap on the rail: `emote` given to the post `targetID` as the
    /// page's reactions are (the media page's footer emotes, #2651).
    public var onReact: ((_ emote: Emote, _ targetID: String) -> Void)?
    /// Up or gone, for the host (a toast after a send, a page's state).
    public var onPresentedChange: ((Bool) -> Void)?
    /// The view the composer stands in, over the window: where a voice
    /// recorder floats its mic and lock (`VoiceComposer.attach`).
    public var surface: UIView { host }
    /// Whether it stands over a moving picture (the media page): the whole
    /// composer wears the dark look there — the keys (#2913), the glass of
    /// the row and of its accessory row (#3008) — whatever the device's
    /// theme. A text page's follows its appearance.
    public var standsOverMedia = true

    /// What a failed send says, over the field.
    public static let failureText = "Couldn't post your comment. Try again."

    let host = QuickComposerHost()
    /// The accessory row over the field (#2913).
    let accessoryRow = ComposerAccessoryRow()
    private var drafts: [String: String] = [:]
    private let observers = NotificationTokens()
    var isKeyboardUp = false
    /// Up without its keys, for a voice hold begun elsewhere (#2844): it goes
    /// when the take does (`voiceTakeEnded`).
    public private(set) var isUpForHold = false
    /// The field the composer rises from and comes back to (#3170); nil for a
    /// composer opened from elsewhere, or until a hold's take shows.
    var source: (any LentField)?
    /// The bar's field a finger holds: its place is taken once the take shows.
    weak var heldField: UIView?
    /// Where its capsule stands, in the host.
    var restingCapsule: CGRect = .zero
    /// What the keys carry: the composer and its accessory row.
    let rider = QuickComposerRider()
    /// Whether the row over the field has its place: always, written in or not
    /// (the owner, 2026-12-26; it left at the first letter), but for a take,
    /// whose lock stands there.
    var wantsAccessoryRow: Bool { bar.voiceOverlay == nil }
    /// The composer's margin on the screen's sides.
    var margin: CGFloat { bar.writesInBlock ? ComposerBlock.margin : Spacing.lg }
    /// How far the keys have carried it, and how far over its ride the
    /// resting capsule stands.
    var keysPath = KeysPath()
    var slack: CGFloat = 0
    /// Its edges: its own margins on the keys, the capsule's in the bar.
    var barLeading: NSLayoutConstraint?
    var barTrailing: NSLayoutConstraint?
    /// On its way back to the bar, the keys going.
    private(set) var isLeaving = false {
        // Its field takes no touch by itself then: the host turns it round.
        didSet { rider.isUserInteractionEnabled = !isLeaving }
    }
    /// Up with no keys to stand on (a hardware keyboard).
    var standsWithoutKeys = false

    #if DEBUG
    /// Where its field stands against the keys (`-quick-composer-probe`).
    private lazy var probe = QuickComposerProbe()
    #endif

    /// Whether it follows the system's keyboard: its notifications, and
    /// the keys raised on `present`.
    private let followsSystemKeyboard: Bool

    public convenience init() { self.init(followsSystemKeyboard: true) }

    /// `followsSystemKeyboard` false: a composer the app's keyboard never
    /// reaches — no keys raised, no notification heard (tests: Swift Testing
    /// runs them concurrently, and another test's window or field moves the
    /// app's one keyboard; `debugKeys` and `debugKeysDidHide` drive it).
    init(followsSystemKeyboard: Bool) {
        self.followsSystemKeyboard = followsSystemKeyboard
        host.onTouchOutside = { [weak self] point in self?.touchedOutside(at: point) }
        host.onEscape = { [weak self] in self?.putAway() }
        bar.tracksKeyboard = false
        bar.onSend = { [weak self] text in self?.submit(text) }
        bar.showsStake = false
        // The avatar leads, as on every host (#2913; it had none here). No
        // column over the post: no rail slot, the field runs to the own
        // bubble (the owner on the device, 2026-12-06: "que le input prenne
        // toute la largeur restante").
        bar.railFace = .noSlot
        bar.onTextChange = { [weak self] _ in self?.draftChanged() }
        bar.onVoiceOverlayChange = { [weak self] _ in self?.takeChanged() }
        accessoryRow.onReact = { [weak self] emote in self?.react(with: emote) }
        let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swipedDown))
        swipe.direction = .down
        swipe.cancelsTouchesInView = false
        bar.addGestureRecognizer(swipe)
        if followsSystemKeyboard { observeKeyboard() }
    }

    private func observeKeyboard() {
        let center = NotificationCenter.default
        observers.add(center.addObserver(
            forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main
        ) { [weak self] note in
            let timing = Self.timing(of: note)
            MainActor.assumeIsolated {
                // Its own keys only: another field's keyboard moves nothing.
                guard let self, Self.holdsFirstResponder(self.bar) else { return }
                self.keyboardWillShow(top: timing.top, duration: timing.duration, curve: timing.curve)
            }
        })
        observers.add(center.addObserver(
            forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main
        ) { [weak self] note in
            let timing = Self.timing(of: note)
            MainActor.assumeIsolated { self?.keyboardWillHide(duration: timing.duration, curve: timing.curve) }
        })
        observers.add(center.addObserver(
            forName: UIResponder.keyboardDidHideNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                // Not when the keys came back up meanwhile.
                guard let self, self.isKeyboardUp, self.isLeaving else { return }
                self.tearDown()
            }
        })
    }

    /// The rail's emotes for the next `present`: the host's order, most
    /// given first.
    public func setEmotes(_ emotes: [Emote]) {
        accessoryRow.setEmotes(emotes)
    }

    /// The composer up over `window` for `id`, its draft back, the keys
    /// asked for at once — risen from `source`, the field that opened it,
    /// when there is one on screen. `raisesKeys` false: up without them, for
    /// a voice hold begun on `source` (`relayVoiceHold`), nothing drawn until
    /// its take shows, in that field's place (`QuickComposer+Take`). Asked
    /// again for the same target on its way down, it turns round where it
    /// stands.
    public func present(
        for id: String, in window: UIWindow, from source: UIView? = nil, raisesKeys: Bool = true
    ) {
        if isLeaving {
            if targetID == id { return turnRound() }
            tearDown()
        }
        guard targetID == nil else { return }
        targetID = id
        isUpForHold = !raisesKeys
        let source = source?.window === window ? source : nil
        heldField = raisesKeys ? nil : source
        host.frame = window.bounds
        host.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.addSubview(host)
        if rider.superview == nil { rider.pin(to: host) }
        accessoryRow.translatesAutoresizingMaskIntoConstraints = false
        // A voice held in the bar keeps the bar's one line (#3160).
        bar.writesInBlock = raisesKeys
        accessoryRow.failure = nil
        bar.translatesAutoresizingMaskIntoConstraints = false
        // Over a moving picture (#2913, #3008): the ground the row's glass
        // is tinted for, from which the bar and the accessory row take the
        // dark look and the keys theirs; a page's follow the device.
        bar.configuration.ground = standsOverMedia ? .media : .page
        accessoryRow.ground = bar.configuration.ground
        rider.addSubview(bar)
        // Over the bar, which claims its whole band once the field has grown.
        rider.addSubview(accessoryRow)
        activateConstraints(standsInTheBar: source != nil)
        bar.draftText = drafts[id] ?? ""
        host.layoutIfNeeded()
        if raisesKeys, let source { takeOver(source) }
        rider.isHidden = heldField != nil
        // A take left in the field shows at once.
        if bar.voiceOverlay != nil { takeChanged() }
        if followsSystemKeyboard, raisesKeys {
            bar.focusComposer()
            awaitKeys(for: id)
        }
        onPresentedChange?(true)
        #if DEBUG
        runDemoIfAsked()
        if QuickComposerProbe.isOn {
            probe.watch(self) { [weak self, weak window, weak source] in
                guard let self, let window else { return }
                present(for: id, in: window, from: source)
            }
        }
        #endif
    }

    /// On the keyboard guide, `sm` over the keys. A composer that stands in
    /// for the bar's field stands on nothing else: the keys alone carry it, all
    /// the way (`QuickComposer+Rise`). Any other stays over the home indicator.
    private func activateConstraints(standsInTheBar: Bool) {
        let guide = host.keyboardLayoutGuide
        guide.usesBottomSafeArea = false
        let leading = bar.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: margin)
        let trailing = bar.trailingAnchor.constraint(equalTo: host.trailingAnchor, constant: -margin)
        (barLeading, barTrailing) = (leading, trailing)
        var constraints = [
            leading,
            trailing,
            bar.bottomAnchor.constraint(equalTo: guide.topAnchor, constant: -Spacing.sm).withPriority(.defaultHigh),
            // The accessory row: the composer's width, on the field's top,
            // whatever its lines.
            accessoryRow.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            accessoryRow.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            accessoryRow.heightAnchor.constraint(equalToConstant: ComposerAccessoryRow.height),
            accessoryRow.bottomAnchor.constraint(equalTo: bar.field.topAnchor, constant: -ComposerAccessoryRow.gap),
        ]
        if !standsInTheBar {
            constraints.append(bar.bottomAnchor.constraint(lessThanOrEqualTo: host.safeAreaLayoutGuide.bottomAnchor))
        }
        NSLayoutConstraint.activate(constraints)
    }

    /// A voice hold begun outside the field — a bar's field held (#2844,
    /// #3090) — recorded in the composer's field as its own hold would be:
    /// the finger's events, relayed to the field's recorder while the
    /// composer is up for it.
    public func relayVoiceHold(_ event: CommentsInputBar.VoiceHoldEvent) {
        guard isUpForHold else { return }
        bar.onVoiceHold?(event)
    }

    /// The recorder is at rest again: a composer that came up for a hold
    /// goes with its take.
    public func voiceTakeEnded() {
        guard isUpForHold else { return }
        dismiss()
    }

    /// The keys away; the composer goes with them.
    public func dismiss() {
        guard isPresented, !isLeaving else { return }
        // Up for a hold, it goes when its take has left the field.
        guard !isUpForHold || bar.voiceOverlay == nil else { return }
        isLeaving = true
        if isUpForHold {
            return leaveTheTake { [weak self] in
                guard let self, isLeaving else { return }
                tearDown()
            }
        }
        bar.endEditing(true)
        // No keys came up (a test, a hardware keyboard): nothing will say
        // they went.
        guard !isKeyboardUp else { return }
        guard standsWithoutKeys, followsSystemKeyboard else { return tearDown() }
        returnWithoutKeys { [weak self] in
            guard let self, isLeaving, !isKeyboardUp else { return }
            tearDown()
        }
    }

    /// A touch outside puts the keys away. On its way down, one on the field
    /// — where it is drawn, or where it lands — brings it back up.
    private func touchedOutside(at point: CGPoint? = nil) {
        guard isLeaving else { return putAway() }
        if let point, !isUpForHold, fieldCatches(point) { turnRound() }
    }

    /// Closed from outside its controls: never over a take, which goes by its
    /// own (sent, or thrown away) — closed, it recorded on, unseen. A hold not
    /// shown yet ends with it.
    private func putAway() {
        guard bar.voiceOverlay == nil else { return }
        relayVoiceHold(.cancelled)
        dismiss()
    }

    /// Back up from where it stands: the field takes the keys again.
    ///
    /// ⚠️ UIKit still says the keys went (did-hide) before it says they come:
    /// nothing is torn down by then, the composer no longer leaves.
    private func turnRound() {
        guard isLeaving, let targetID else { return }
        isLeaving = false
        guard followsSystemKeyboard else { return }
        awaitKeys(for: targetID)
        bar.focusComposer()
    }

    @objc private func swipedDown() { putAway() }

    /// The draft changed — typed, deleted, sent, set.
    private func draftChanged() {
        guard isPresented else { return }
        accessoryRow.failure = nil
    }

    /// A tap on the rail: the reaction, the keys staying up.
    private func react(with emote: Emote) {
        guard let id = targetID else { return }
        onReact?(emote, id)
    }

    private func submit(_ text: String) {
        guard let id = targetID, let send else { return }
        bar.isSending = true
        accessoryRow.failure = nil
        Task { [weak self] in
            do {
                try await send(text, id)
                guard let self else { return }
                bar.isSending = false
                drafts[id] = nil
                guard targetID == id else { return }
                bar.draftText = ""
                dismiss()
            } catch {
                guard let self else { return }
                bar.isSending = false
                drafts[id] = text
                guard targetID == id else { return }
                bar.draftText = text
                accessoryRow.failure = Self.failureText
            }
        }
    }

    private func keyboardWillShow(top: CGFloat, duration: TimeInterval, curve: UIView.AnimationOptions) {
        guard isPresented else { return }
        isKeyboardUp = true
        isLeaving = false
        guard source == nil else {
            rideKeys(up: true, height: max(0, host.bounds.height - top), duration: duration, curve: curve)
            return
        }
        // Back from a way down cut short (the keys came back up).
        UIView.animate(withDuration: duration, delay: 0, options: [curve, .beginFromCurrentState]) {
            self.rider.transform = .identity
            self.host.layoutIfNeeded()
        }
    }

    private func keyboardWillHide(duration: TimeInterval, curve: UIView.AnimationOptions) {
        // Only keys it raised: by now its field has let them go.
        guard isPresented, isKeyboardUp else { return }
        isLeaving = true
        guard source == nil else {
            rideKeys(up: false, height: 0, duration: duration, curve: curve)
            return
        }
        // ⚠️ THE COMPOSER GOES DOWN WITH THE KEYS, off the screen, on their
        // curve (#2783, the owner on the device, 2026-12-08): the field is
        // held above the home indicator, so it stopped at the bottom and
        // vanished at once when the keys had gone.
        let top = min(accessoryRow.isHidden ? bar.frame.minY : accessoryRow.frame.minY, bar.frame.minY)
        let travel = max(0, host.bounds.height - top)
        UIView.animate(withDuration: duration, delay: 0, options: [curve, .beginFromCurrentState]) {
            self.rider.transform = CGAffineTransform(translationX: 0, y: travel)
        }
    }

    /// Whether `view` or one of its subviews is the first responder: the
    /// keys coming up are its own.
    private static func holdsFirstResponder(_ view: UIView) -> Bool {
        view.isFirstResponder || view.subviews.contains(where: holdsFirstResponder)
    }

    /// Where the keys go, their duration and curve, from their notification.
    private nonisolated static func timing(
        of note: Notification
    ) -> (top: CGFloat, duration: TimeInterval, curve: UIView.AnimationOptions) {
        let end = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
        let duration = (note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
        let raw = (note.userInfo?[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt) ?? 7
        return (end?.minY ?? .greatestFiniteMagnitude, duration, UIView.AnimationOptions(rawValue: raw << 16))
    }

    /// How long a composer risen from a field waits for its keys.
    private static let keysGrace: TimeInterval = 0.5
    private var keysWait: DispatchWorkItem?

    private func awaitKeys(for id: String) {
        guard source != nil else { return }
        keysWait?.cancel()
        let wait = DispatchWorkItem { [weak self] in
            guard let self, targetID == id else { return }
            standWithoutKeys(duration: Self.withoutKeysDuration)
        }
        keysWait = wait
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.keysGrace, execute: wait)
    }

    /// The composer gone, its draft kept for its target.
    private func tearDown() {
        guard let id = targetID else { return }
        keysWait?.cancel()
        isKeyboardUp = false
        isLeaving = false
        isUpForHold = false
        heldField = nil
        let draft = bar.draftText
        if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { drafts[id] = nil } else { drafts[id] = draft }
        bar.endEditing(true)
        giveBack()
        bar.removeFromSuperview()
        accessoryRow.removeFromSuperview()
        undress()
        host.removeFromSuperview()
        targetID = nil
        onPresentedChange?(false)
    }

    #if DEBUG
    /// The draft kept for `id`. Tests.
    public func debugDraft(for id: String) -> String? { drafts[id] }
    /// A touch outside the bar. Tests.
    public func debugTouchOutside() { touchedOutside() }
    /// A touch at `point`, in the host's space. Tests.
    func debugTouch(at point: CGPoint) { touchedOutside(at: point) }
    /// What the host's hit test answers at `point`, in its space. Tests.
    func debugHitTest(_ point: CGPoint) -> UIView? { host.hitTest(point, with: nil) }
    /// The window's view the composer stands in, while up. Tests.
    public var debugHost: UIView? { host.superview == nil ? nil : host }
    /// Runs the keys' rise or fall without a keyboard. Tests.
    public func debugKeys(up: Bool, duration: TimeInterval = 0) {
        guard up else { return keyboardWillHide(duration: duration, curve: []) }
        keyboardWillShow(top: host.bounds.height - 300, duration: duration, curve: [])
    }
    /// The keys gone, as their did-hide would say. Tests.
    public func debugKeysDidHide() { if isKeyboardUp, isLeaving { tearDown() } }
    /// The wait for the keys over, none having come. Tests.
    func debugNoKeysCame() { standWithoutKeys(duration: 0) }
    /// Whether its keys are up. Tests.
    public var debugIsKeyboardUp: Bool { isKeyboardUp }
    /// The accessory row (#2913). Tests.
    var debugAccessoryRow: ComposerAccessoryRow { accessoryRow }
    #endif
}

/// The composer's host, over the whole window: its subviews take their
/// touches; any other touch it takes itself and reports once, as it begins.
final class QuickComposerHost: UIView {
    /// A touch outside the composer, where it landed.
    var onTouchOutside: ((CGPoint) -> Void)?
    /// VoiceOver's escape: what the swipe down does (#2843).
    var onEscape: (() -> Void)?

    override func accessibilityPerformEscape() -> Bool {
        guard let onEscape else { return false }
        onEscape()
        return true
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard Self.closes(touchedView: touches.first?.view, host: self) else { return }
        onTouchOutside?(touches.first?.location(in: self) ?? .zero)
    }

    /// Whether a touch the host hears closes the composer: only one that
    /// landed on the host itself, outside everything. A touch on the bar or
    /// the row that no control kept rises here through the responder chain —
    /// it is the composer's, and never closes it. Pure, for tests.
    static func closes(touchedView: UIView?, host: UIView) -> Bool {
        touchedView == nil || touchedView === host
    }
}

/// What the keys carry in the host: laid out over all of it, moved as one, its
/// own room never touched — a touch there is the host's.
final class QuickComposerRider: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}

private extension NSLayoutConstraint {
    func withPriority(_ priority: UILayoutPriority) -> NSLayoutConstraint {
        self.priority = priority
        return self
    }
}
