import CoreModels
import DesignSystem
import EmoteKit
import UIKit

/// A quick comment over the post (#2760): the app's composer
/// (`CommentsInputBar`) docked on the keyboard, the post under a dim, no
/// sheet. ONE host for every surface that comments quickly — the media page
/// and the text page now, the post lists' inline composer next (#2442); a
/// second copy is not acceptable.
///
/// ```
///   ┌───────────────────────────────┐
///   │   post (dim)                  │  ← stays put, plays on; a tap here closes
///   │(💬→ 12)(👏 👑 👍 😆 🤣 😮 →)  │  ← the accessory row, in glass (#2913)
///   │[◉][Add a comment…   🎙 hold…][☺]│  ← the composer: the one look, every host
///   │▓▓▓▓▓▓▓▓▓ keyboard ▓▓▓▓▓▓▓▓▓▓▓│  ← dark keys over media
///   └───────────────────────────────┘
/// ```
///
/// - **One look** (#2913, the owner 2026-12-13): the conversation's row —
///   the avatar, the glass field, the emote capsule, the send in the field.
///   #2783's dark tray and plain field are gone; over a moving picture the
///   dim is stronger and the keys stay dark, so the words still read over a
///   white frame (`dimAlpha`, #2760's measure).
/// - **The accessory slot** (`accessory`): "View comments" and the reaction
///   rail, or the rail alone. A tap on the rail REACTS to the post (`onReact`,
///   reverses #2783's insert), the keys staying up. From the draft's second
///   line the row folds into one reaction bubble (`ComposerAccessoryFold`);
///   a tap on it brings the rail back while the field drops to one line.
///
/// - **One movement:** the bar stands on the window's keyboard guide, so it
///   rides up with the keys on their own curve; the dim fades on their time.
/// - **The page holds still:** the host covers the window while it is up —
///   no page change, no side list, no back swipe reaches the page; a touch
///   outside the bar puts the keys away, and nothing else.
/// - **Send:** `send` posts the words; done, the composer closes with the
///   keys and the draft goes; thrown, it stays open with the words and says
///   so.
/// - **The draft is kept per target** through a dismissal, and comes back on
///   the next open.
/// - **It grows out of the field that opened it** (`present(…from:)`, the
///   owner on the device, 2026-12-06: "faire croire que c'est le même input
///   que celui du post"; the bar's field since #3090): a ghost of the field
///   — its ground, its glyph and words, unscaled — rides from where it stood
///   to the composer's field on the keys' curve, the composer fading in over
///   it; the same way back as the keys go. The field itself hides meanwhile.
///   The composer keeps its own margins, wherever the field stood.
@MainActor
public final class QuickComposer {
    /// The composer: the host's to dress (its viewer, its voice recorder).
    public let bar = CommentsInputBar()
    /// The target being commented on while the composer is up.
    public private(set) var targetID: String?
    public var isPresented: Bool { targetID != nil }
    /// Posts `text` to `targetID`; a throw keeps the composer open with it.
    public var send: ((_ text: String, _ targetID: String) async throws -> Void)?
    /// "View comments (n)": the keys go, and the host opens the comments at
    /// rest.
    public var onViewComments: ((String) -> Void)?
    /// A tap on the rail: `emote` given to the post `targetID` as the
    /// page's reactions are (the media page's footer emotes, #2651).
    public var onReact: ((_ emote: Emote, _ targetID: String) -> Void)?
    /// Up or gone, for the host (a toast after a send, a page's state).
    public var onPresentedChange: ((Bool) -> Void)?
    /// The view the composer stands in, over the window: where a voice
    /// recorder floats its mic and lock (`VoiceComposer.attach`).
    public var surface: UIView { host }
    /// What stands in the accessory slot (#2913): "View comments" and the
    /// rail by default; the rail alone where the comments are the page the
    /// composer stands over (a text page, #2844).
    public var accessory: Accessory = .viewCommentsAndRail
    /// Whether it stands over a moving picture (the media page): the whole
    /// composer wears the dark look there — the keys (#2913), the glass of
    /// the row and of its accessory row (#3008) — whatever the device's
    /// theme. A text page's follows its appearance.
    public var standsOverMedia = true

    /// The dim over the post (#2913: up from #2760's 0.32, the top of the
    /// owner's 35–40 %): the clip still reads under it, and over a white
    /// frame the glass, its placeholder, the rail and the send still read —
    /// #2760's measure, against a white picture (dark glass, white ink:
    /// about 3:1 at 0.38 in the simulator, 2026-12-13).
    public static let dimAlpha: CGFloat = 0.40
    /// What a failed send says, over the field.
    public static let failureText = "Couldn't post your comment. Try again."

    let host = QuickComposerHost()
    let dim = UIView()
    /// The accessory row over the field (#2913).
    private let accessoryRow = ComposerAccessoryRow()
    /// The row folded into its bubble, or peeking (#2913).
    private var fold = ComposerAccessoryFold()
    private var drafts: [String: String] = [:]
    private var commentCount = 0
    private let observers = NotificationTokens()
    private(set) var isKeyboardUp = false
    /// Up without its keys, for a voice hold begun elsewhere (#2844): it goes
    /// when the take does (`voiceTakeEnded`).
    public private(set) var isUpForHold = false
    /// The field the composer grew out of, its alpha before, and where it
    /// stood in the window.
    private weak var source: UIView?
    private var sourceAlpha: CGFloat = 1
    private var sourceFrame: CGRect?
    /// Its ghost, riding between the field and the composer's.
    private var ghost: UIView?
    /// The composer's edges: its own margin — the source's, for a field
    /// nearer the edge —, its end open to the same margin once up; the
    /// source's end while it grows.
    private var margin: CGFloat = Spacing.lg
    private var barTrailing: NSLayoutConstraint?
    /// The lowest the composer stands: on the source's row, or over it.
    private var barFloor: NSLayoutConstraint?
    private var growingTrailing: CGFloat = Spacing.lg

    /// The room the field leaves at the composer's end: the emote capsule
    /// and its gap.
    static var trailingRoom: CGFloat { CommentsInputBar.Metrics.controlSize + Spacing.sm }
    /// How long the ghost and the composer cross, as a share of the keys'.
    static let crossShare: Double = 0.5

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
        dim.backgroundColor = .black
        dim.isUserInteractionEnabled = false
        host.onTouchOutside = { [weak self] in self?.dismiss() }
        bar.tracksKeyboard = false
        bar.onSend = { [weak self] text in self?.submit(text) }
        bar.showsStake = false
        // The avatar leads, as on every host (#2913; it had none here). No
        // column over the post: no rail slot, the field runs to the emote
        // capsule (the owner on the device, 2026-12-06: "que le input prenne
        // toute la largeur restante").
        bar.railFace = .noSlot
        // The fold follows the draft's lines (#2913).
        bar.onTextChange = { [weak self] _ in self?.draftChanged() }
        accessoryRow.onViewComments = { [weak self] in self?.viewCommentsTapped() }
        accessoryRow.onReact = { [weak self] emote in self?.react(with: emote) }
        accessoryRow.onBubbleTap = { [weak self] in self?.tapBubble() }
        // A touch anywhere on the composer's row while the rail peeks folds
        // it back (#2913) — the row's own work goes on.
        host.onTouchInBar = { [weak self] in self?.touchedElsewhere() }
        host.watchedBar = bar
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
                self.keyboardWillShow(duration: timing.duration, curve: timing.curve)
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
                guard let self, self.isKeyboardUp else { return }
                self.tearDown()
            }
        })
    }

    /// The rail's emotes for the next `present`: the host's order, most
    /// given first — the first is the folded bubble's face.
    public func setEmotes(_ emotes: [Emote]) {
        accessoryRow.setEmotes(emotes)
    }

    /// The composer up over `window` for `id`, its draft back, the keys
    /// asked for at once — grown out of `source`, the field that opened it,
    /// when there is one on screen. `raisesKeys` false: up without them, for
    /// a voice hold begun on `source` (`relayVoiceHold`) — it stands over that
    /// field, which stays under the finger holding it.
    public func present(
        for id: String, commentCount: Int, in window: UIWindow, from source: UIView? = nil, raisesKeys: Bool = true
    ) {
        guard targetID == nil else { return }
        targetID = id
        isUpForHold = !raisesKeys
        let standing = source.flatMap { $0.window === window ? $0.convert($0.bounds, to: window) : nil }
        let sourceFrame = raisesKeys ? standing : nil
        let lowest = raisesKeys ? standing?.maxY : standing.map { $0.minY - Spacing.md }
        self.source = sourceFrame == nil ? nil : source
        self.sourceFrame = sourceFrame
        margin = sourceFrame.map { min(max(0, $0.minX), Spacing.lg) } ?? Spacing.lg
        growingTrailing = sourceFrame.map { max(margin, window.bounds.width - $0.maxX - Self.trailingRoom) } ?? margin
        self.commentCount = commentCount
        host.frame = window.bounds
        host.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.addSubview(host)
        dim.frame = host.bounds
        dim.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        dim.alpha = 0
        host.addSubview(dim)
        accessoryRow.translatesAutoresizingMaskIntoConstraints = false
        accessoryRow.showsViewComments = accessory == .viewCommentsAndRail
        accessoryRow.isHidden = accessory == .none
        bar.translatesAutoresizingMaskIntoConstraints = false
        // Over a moving picture (#2913, #3008): the ground the row's glass
        // is tinted for, from which the bar and the accessory row take the
        // dark look and the keys theirs; a page's follow the device.
        bar.configuration.ground = standsOverMedia ? .media : .page
        accessoryRow.ground = bar.configuration.ground
        host.addSubview(bar)
        // ⚠️ THE ROW OVER THE BAR (the owner on the device, 2026-12-13: a
        // tap on the folded bubble closed the composer). A field of several
        // lines makes the bar claim its whole band, the room over the emote
        // capsule included (`CommentsInputBar.point(inside:)`): under it, the
        // bubble lost its touch to the bar, whose touch rose to the host and
        // closed. On top, the row answers for its capsules only.
        host.addSubview(accessoryRow)
        let guide = host.keyboardLayoutGuide
        guide.usesBottomSafeArea = false
        let trailing = bar.trailingAnchor.constraint(
            equalTo: host.trailingAnchor, constant: -(sourceFrame == nil ? margin : growingTrailing)
        )
        barTrailing = trailing
        // Out of the source's row: the keys carry it up from there. Held, it
        // stands over it.
        let floor = bar.bottomAnchor.constraint(
            lessThanOrEqualTo: host.topAnchor, constant: lowest ?? window.bounds.height
        )
        barFloor = floor
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: margin),
            trailing,
            bar.bottomAnchor.constraint(equalTo: guide.topAnchor, constant: -Spacing.sm).withPriority(.defaultHigh),
            bar.bottomAnchor.constraint(lessThanOrEqualTo: host.safeAreaLayoutGuide.bottomAnchor),
            floor,
            // The accessory row: the composer's width, on the ONE-LINE row's
            // top — so it never moves with the field's lines (it folds from
            // the second), its end on the emote capsule's.
            accessoryRow.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            accessoryRow.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            accessoryRow.heightAnchor.constraint(equalToConstant: ComposerAccessoryRow.height),
            accessoryRow.bottomAnchor.constraint(
                equalTo: bar.bottomAnchor, constant: -(CommentsInputBar.Metrics.controlSize + ComposerAccessoryRow.gap)
            ),
        ])
        setViewCommentsTitle()
        bar.holdsOneLine = false
        bar.draftText = drafts[id] ?? ""
        host.layoutIfNeeded()
        // The draft's lines at the composer's width: a long draft comes back
        // folded, in place.
        fold.reset()
        fold.draftChanged(lines: bar.fieldLineCount)
        applyFold(animated: false)
        standGhost()
        if followsSystemKeyboard, raisesKeys {
            bar.focusComposer()
            awaitKeys(for: id)
        }
        onPresentedChange?(true)
        #if DEBUG
        runDemoIfAsked()
        #endif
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
        guard isPresented else { return }
        bar.endEditing(true)
        // No keys came up (a test, a hardware keyboard): nothing will say
        // they went.
        if !isKeyboardUp { tearDown() }
    }

    private func viewCommentsTapped() {
        guard let id = targetID else { return }
        dismiss()
        onViewComments?(id)
    }

    @objc private func swipedDown() { dismiss() }

    private func setViewCommentsTitle(failure: String? = nil) {
        // A failure says so in the capsule's place, until the next try.
        if let failure { return accessoryRow.setViewCommentsFailure(failure) }
        accessoryRow.setViewComments(count: commentCount > 0 ? commentCount : nil)
    }

    // MARK: - The fold (#2913)

    /// The draft changed — typed, deleted, sent, set: its lines decide the
    /// fold, and a typed character ends a peek.
    private func draftChanged() {
        guard isPresented else { return }
        let was = fold
        fold.draftChanged(lines: bar.fieldLineCount)
        if fold != was { applyFold(animated: true) }
    }

    /// A tap on the bubble: the rail back to its one-line place, the field
    /// down to one line, in one movement.
    private func tapBubble() {
        fold.tapBubble()
        applyFold(animated: true)
    }

    /// A touch on the composer's row while the rail peeks: back into the
    /// bubble, the field grown back.
    private func touchedElsewhere() {
        guard fold.isPeeking else { return }
        fold.foldBack()
        applyFold(animated: true)
    }

    /// A tap on the rail: the reaction, the keys staying up; a peeking rail
    /// folds back.
    private func react(with emote: Emote) {
        guard let id = targetID else { return }
        onReact?(emote, id)
        guard fold.isPeeking else { return }
        fold.foldBack()
        applyFold(animated: true)
    }

    /// The row and the field as the fold says: the rail shrinks into the
    /// bubble (or grows out of it) on one spring, while the field holds one
    /// line or grows back on its own growth spring, in the same turn.
    private func applyFold(animated: Bool) {
        let folded = fold.shape == .bubble
        let change = {
            self.accessoryRow.setFolded(folded)
            self.accessoryRow.layoutIfNeeded()
        }
        if animated, host.window != nil, !MotionPreference.reducesMotion {
            UIView.animate(
                springDuration: Self.foldSpringDuration, bounce: Self.foldSpringBounce,
                options: [.allowUserInteraction, .beginFromCurrentState], animations: change
            )
        } else {
            UIView.performWithoutAnimation(change)
        }
        // The field's own growth spring, in the same turn.
        bar.holdsOneLine = fold.holdsFieldOnOneLine
    }

    /// The fold's spring: the field's growth's length, a touch of bounce as
    /// glass settles.
    static let foldSpringDuration: TimeInterval = 0.4
    static let foldSpringBounce: CGFloat = 0.12

    private func submit(_ text: String) {
        guard let id = targetID, let send else { return }
        bar.isSending = true
        setViewCommentsTitle()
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
                setViewCommentsTitle(failure: Self.failureText)
            }
        }
    }

    /// What rides on the keys: down together with them as they go.
    private var trayParts: [UIView] { [accessoryRow, bar] }

    private func keyboardWillShow(duration: TimeInterval, curve: UIView.AnimationOptions) {
        guard isPresented else { return }
        isKeyboardUp = true
        // Back from a way down cut short (the keys came back up).
        for part in trayParts { part.transform = .identity }
        UIView.animate(withDuration: duration, delay: 0, options: [curve, .beginFromCurrentState]) {
            self.dim.alpha = Self.dimAlpha
            self.barTrailing?.constant = -self.margin
            self.host.layoutIfNeeded()
            guard let ghost = self.ghost else { return }
            let field = self.composerFieldFrame
            ghost.frame = field
            ghost.layer.cornerRadius = field.height / 2
        }
        cross(toComposer: true, duration: duration)
    }

    private func keyboardWillHide(duration: TimeInterval, curve: UIView.AnimationOptions) {
        // Only keys it raised: by now its field has let them go.
        guard isPresented, isKeyboardUp else { return }
        // ⚠️ THE COMPOSER GOES DOWN WITH THE KEYS, off the screen, on their
        // curve (#2783, the owner on the device, 2026-12-08): the field is
        // held above the home indicator, so it stopped at the bottom and
        // vanished at once when the keys had gone. Grown out of a field, the
        // ghost's way back stands in for it.
        let top = min(accessoryRow.isHidden ? bar.frame.minY : accessoryRow.frame.minY, bar.frame.minY)
        let travel = ghost == nil ? max(0, host.bounds.height - top) : 0
        UIView.animate(withDuration: duration, delay: 0, options: [curve, .beginFromCurrentState]) {
            self.dim.alpha = 0
            if travel > 0 {
                let down = CGAffineTransform(translationX: 0, y: travel)
                for part in self.trayParts { part.transform = down }
            }
            guard let frame = self.sourceFrame, let ghost = self.ghost else { return }
            self.barTrailing?.constant = -self.growingTrailing
            self.host.layoutIfNeeded()
            ghost.frame = frame
            ghost.layer.cornerRadius = frame.height / 2
        }
        cross(toComposer: false, duration: duration)
    }

    // MARK: - The morph

    /// Whether `view` or one of its subviews is the first responder: the
    /// keys coming up are its own.
    private static func holdsFirstResponder(_ view: UIView) -> Bool {
        view.isFirstResponder || view.subviews.contains(where: holdsFirstResponder)
    }

    /// The keys' duration and curve, from their notification.
    private nonisolated static func timing(
        of note: Notification
    ) -> (duration: TimeInterval, curve: UIView.AnimationOptions) {
        let duration = (note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
        let raw = (note.userInfo?[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt) ?? 7
        return (duration, UIView.AnimationOptions(rawValue: raw << 16))
    }

    /// Where the composer's field stands in the host: after the avatar,
    /// short of the emote capsule, on the bar's foot.
    private var composerFieldFrame: CGRect {
        let side = CommentsInputBar.Metrics.controlSize
        let field = bar.convert(bar.field.frame, to: host)
        return CGRect(x: field.minX, y: bar.frame.maxY - side, width: max(side, field.width), height: side)
    }

    /// The source's ghost where the source stands — its ground and its
    /// content, unscaled, so the words never stretch as it grows — the
    /// source hidden, the composer waiting at 0 over it.
    private func standGhost() {
        guard let source, let frame = sourceFrame else { return }
        let ghost = UIView(frame: frame)
        ghost.isUserInteractionEnabled = false
        ghost.backgroundColor = source.backgroundColor
        ghost.clipsToBounds = true
        ghost.layer.cornerCurve = .continuous
        ghost.layer.cornerRadius = frame.height / 2
        for part in source.subviews where !part.isHidden && part.alpha > 0.01 {
            guard let picture = part.snapshotView(afterScreenUpdates: false) else { continue }
            picture.frame = part.frame
            // Pinned to the leading edge, centred on the height.
            picture.autoresizingMask = [.flexibleRightMargin, .flexibleTopMargin, .flexibleBottomMargin]
            ghost.addSubview(picture)
        }
        host.insertSubview(ghost, aboveSubview: dim)
        self.ghost = ghost
        sourceAlpha = source.alpha
        source.alpha = 0
        bar.alpha = 0
        accessoryRow.alpha = 0
    }

    /// The ghost and the composer cross, in the middle of the keys' move.
    private func cross(toComposer: Bool, duration: TimeInterval) {
        guard ghost != nil else { return }
        let change = {
            self.ghost?.alpha = toComposer ? 0 : 1
            self.bar.alpha = toComposer ? 1 : 0
            self.accessoryRow.alpha = toComposer ? 1 : 0
        }
        guard duration > 0 else { return change() }
        UIView.animate(
            withDuration: duration * Self.crossShare, delay: duration * (1 - Self.crossShare) / 2,
            options: [.beginFromCurrentState], animations: change
        )
    }

    /// How long a composer grown out of a field waits for its keys.
    private static let keysGrace: TimeInterval = 0.5

    private func awaitKeys(for id: String) {
        guard ghost != nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.keysGrace) { [weak self] in
            guard let self, targetID == id else { return }
            standWithoutKeys(duration: 0.25)
        }
    }

    /// ⚠️ NO KEYS CAME (a hardware keyboard): the composer grown out of a
    /// field waits for them at 0, under a ghost that looks like that field —
    /// it would never show (the simulator, 2026-12-23). It stands over the
    /// field instead, as it does for a hold.
    private func standWithoutKeys(duration: TimeInterval) {
        guard isPresented, !isKeyboardUp, ghost != nil, let frame = sourceFrame else { return }
        barFloor?.constant = frame.minY - Spacing.md
        barTrailing?.constant = -margin
        host.layoutIfNeeded()
        source?.alpha = sourceAlpha
        cross(toComposer: true, duration: duration)
    }

    /// The composer gone, its draft kept for its target.
    private func tearDown() {
        guard let id = targetID else { return }
        isKeyboardUp = false
        isUpForHold = false
        let draft = bar.draftText
        if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { drafts[id] = nil } else { drafts[id] = draft }
        bar.endEditing(true)
        bar.removeFromSuperview()
        accessoryRow.removeFromSuperview()
        dim.removeFromSuperview()
        ghost?.removeFromSuperview()
        ghost = nil
        source?.alpha = sourceAlpha
        source = nil
        sourceFrame = nil
        barTrailing = nil
        barFloor = nil
        bar.alpha = 1
        accessoryRow.alpha = 1
        bar.holdsOneLine = false
        fold.reset()
        accessoryRow.setFolded(false)
        for part in trayParts { part.transform = .identity }
        host.removeFromSuperview()
        targetID = nil
        onPresentedChange?(false)
    }

    #if DEBUG
    /// The draft kept for `id`. Tests.
    public func debugDraft(for id: String) -> String? { drafts[id] }
    /// What "View comments" says. Tests.
    public var debugViewCommentsTitle: String? { accessoryRow.viewCommentsTitle }
    /// The count's badge, nil when it shows none. Tests.
    public var debugCountBadge: String? { accessoryRow.viewCommentsCount.map { CountFormatter.compactString(for: $0) } }
    /// Taps "View comments". Tests.
    public func debugTapViewComments() { viewCommentsTapped() }
    /// A touch outside the bar. Tests.
    public func debugTouchOutside() { host.onTouchOutside?() }
    /// What the host's hit test answers at `point`, in its space. Tests.
    func debugHitTest(_ point: CGPoint) -> UIView? { host.hitTest(point, with: nil) }
    /// The dim's alpha now. Tests.
    public var debugDimAlpha: CGFloat { dim.alpha }
    /// The window's view the composer stands in, while up. Tests.
    public var debugHost: UIView? { host.superview == nil ? nil : host }
    /// The source's ghost, while it rides. Tests.
    public var debugGhost: UIView? { ghost }
    /// Runs the keys' rise or fall without a keyboard. Tests.
    public func debugKeys(up: Bool) {
        if up { keyboardWillShow(duration: 0, curve: []) } else { keyboardWillHide(duration: 0, curve: []) }
    }
    /// The keys gone, as their did-hide would say. Tests.
    public func debugKeysDidHide() { if isKeyboardUp { tearDown() } }
    /// The wait for the keys over, none having come. Tests.
    func debugNoKeysCame() { standWithoutKeys(duration: 0) }
    /// Whether its keys are up. Tests.
    public var debugIsKeyboardUp: Bool { isKeyboardUp }
    /// The accessory row (#2913). Tests.
    var debugAccessoryRow: ComposerAccessoryRow { accessoryRow }
    /// The fold as it stands (#2913). Tests.
    var debugFold: ComposerAccessoryFold { fold }
    /// Taps the folded bubble (#2913). Tests.
    func debugTapBubble() { tapBubble() }
    /// A touch on the composer's row (#2913). Tests.
    func debugTouchInBar() { touchedElsewhere() }
    #endif
}

/// The composer's host, over the whole window: its subviews take their
/// touches; any other touch it takes itself and reports once, as it begins.
/// A touch that lands in the composer's row is told too (`onTouchInBar`),
/// and goes on to the row.
final class QuickComposerHost: UIView {
    var onTouchOutside: (() -> Void)?
    var onTouchInBar: (() -> Void)?
    weak var watchedBar: UIView?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard Self.closes(touchedView: touches.first?.view, host: self) else { return }
        onTouchOutside?()
    }

    /// Whether a touch the host hears closes the composer: only one that
    /// landed on the host itself, outside everything. A touch on the bar or
    /// the row that no control kept rises here through the responder chain —
    /// it is the composer's, and never closes it. Pure, for tests.
    static func closes(touchedView: UIView?, host: UIView) -> Bool {
        touchedView == nil || touchedView === host
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        if event?.type == .touches, let hit, let bar = watchedBar, hit.isDescendant(of: bar) { onTouchInBar?() }
        return hit
    }
}

private extension NSLayoutConstraint {
    func withPriority(_ priority: UILayoutPriority) -> NSLayoutConstraint {
        self.priority = priority
        return self
    }
}
