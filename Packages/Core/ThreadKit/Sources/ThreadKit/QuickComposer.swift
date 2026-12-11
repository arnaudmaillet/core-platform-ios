import CoreModels
import DesignSystem
import EmoteKit
import UIKit

/// A quick comment over the post (#2760): the app's composer
/// (`CommentsInputBar`) docked on the keyboard, the post under a light dim,
/// no sheet. ONE host for every surface that comments quickly — the
/// full-screen media page now, the post lists' inline composer next
/// (#2442); a second copy is not acceptable.
///
/// ```
///   ┌──────────────────┐
///   │   post (dim)     │  ← stays put, plays on; a tap here closes
///   │╭────────────────╮│  ← the tray (#2783): dark, blurred, no glass
///   ││ View comments 12││  ← the way to the sheet, at rest
///   ││ 👏 👑 👍 😆 🤣 → ││  ← the post's emotes: a tap writes one
///   ││[Add a comment…]☺││  ← the composer, plain (`Material.tray`)
///   ││▓▓▓ keyboard ▓▓▓▓││  ← dark keys, on the tray to the bottom
///   ╰╰────────────────╯╯
/// ```
///
/// - **The tray** (`QuickComposerTray`, #2783): one dark surface from above
///   "View comments" to the screen's bottom, behind the keys; the bar wears
///   its plain look (`CommentsInputBar.Material.tray`) and the keys go dark.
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
///   que celui du post"): the composer stands on that field's leading edge,
///   and a ghost of the field — its ground, its glyph and words, unscaled —
///   rides from where it stood to the composer's field on the keys' curve,
///   the composer fading in over it; the same way back as the keys go. The
///   field itself hides meanwhile.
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
    /// Up or gone, for the host (a toast after a send, a page's state).
    public var onPresentedChange: ((Bool) -> Void)?
    /// The view the composer stands in, over the window: where a voice
    /// recorder floats its mic and lock (`VoiceComposer.attach`).
    public var surface: UIView { host }
    /// Whether the tray leads with "View comments": off where the comments
    /// are the page the composer stands over (a text page, #2844).
    public var offersViewComments = true

    /// The dim over the post: light, so the clip still reads under it; set
    /// against a white picture (#2760's measure), the composer's edge still
    /// stands off it.
    public static let dimAlpha: CGFloat = 0.32
    /// What a failed send says, over the field.
    public static let failureText = "Couldn't post your comment. Try again."

    private let host = QuickComposerHost()
    private let dim = UIView()
    private let tray = QuickComposerTray()
    private let emoteRow = QuickComposerEmoteRow()
    /// "View comments 12", ONE bubble leading the row (#2783, the owner
    /// 2026-12-08): the app's button with words (`AppButton`), the count in
    /// its words (compact, monospaced, read as its value). Its ground is the
    /// field's own fill (`CommentsInputBar.trayFieldFill`), white ink — the
    /// two controls of the tray one family; the quiet ground read as a heavy
    /// dark pill on the dark tray. No glass on the tray.
    private let viewComments: AppButton = {
        let button = AppButton(
            aspect: .pill(.prominent), size: .compact, content: AppButton.Content(title: "View comments")
        )
        button.prominentColor = CommentsInputBar.trayFieldFill
        button.inkColor = .white
        return button
    }()
    private var drafts: [String: String] = [:]
    private var commentCount = 0
    private let observers = NotificationTokens()
    private var isKeyboardUp = false
    /// The field the composer grew out of, its alpha before, and where it
    /// stood in the window.
    private weak var source: UIView?
    private var sourceAlpha: CGFloat = 1
    private var sourceFrame: CGRect?
    /// Its ghost, riding between the field and the composer's.
    private var ghost: UIView?
    /// The composer's edges: on the source's leading edge, its end open to
    /// the same margin once up — the source's width while it grows.
    private var margin: CGFloat = Spacing.lg
    private var barTrailing: NSLayoutConstraint?
    private var growingTrailing: CGFloat = Spacing.lg

    /// The room the field leaves at the composer's end: the send (or rail)
    /// button and its gap.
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
        // No avatar over the keys, the detached composer's rule (the owner,
        // 2026-11-04): the field takes its room.
        bar.showsAvatar = false
        // No column over the post: no rail slot, the field runs to the end's
        // button (the owner on the device, 2026-12-06: "que le input prenne
        // toute la largeur restante").
        bar.railFace = .noSlot
        // Plain on the tray: no glass over a moving picture (#2783).
        bar.material = .tray
        emoteRow.onEmote = { [weak self] emote in self?.bar.insertIntoComposer(emote.insertionText) }
        // The tray is dark whatever the system's appearance: so is its row.
        emoteRow.overrideUserInterfaceStyle = .dark
        viewComments.addAction(UIAction { [weak self] _ in self?.viewCommentsTapped() }, for: .primaryActionTriggered)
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

    /// The tray's emotes for the next `present` (#2783): the host's order.
    public func setEmotes(_ emotes: [Emote]) {
        emoteRow.setEmotes(emotes)
    }

    /// The composer up over `window` for `id`, its draft back, the keys
    /// asked for at once — grown out of `source`, the field that opened it,
    /// when there is one on screen. `raisesKeys` false: up without them, for
    /// a voice hold begun elsewhere (`relayVoiceHold`).
    public func present(
        for id: String, commentCount: Int, in window: UIWindow, from source: UIView? = nil, raisesKeys: Bool = true
    ) {
        guard targetID == nil else { return }
        targetID = id
        let sourceFrame = source.flatMap { $0.window === window ? $0.convert($0.bounds, to: window) : nil }
        self.source = sourceFrame == nil ? nil : source
        self.sourceFrame = sourceFrame
        margin = sourceFrame.map { max(0, $0.minX) } ?? Spacing.lg
        growingTrailing = sourceFrame.map { max(margin, window.bounds.width - $0.maxX - Self.trailingRoom) } ?? margin
        self.commentCount = commentCount
        host.frame = window.bounds
        host.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.addSubview(host)
        dim.frame = host.bounds
        dim.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        dim.alpha = 0
        host.addSubview(dim)
        tray.translatesAutoresizingMaskIntoConstraints = false
        tray.applyTransparency()
        host.addSubview(tray)
        emoteRow.translatesAutoresizingMaskIntoConstraints = false
        emoteRow.contentInset = UIEdgeInsets(top: 0, left: margin, bottom: 0, right: margin)
        emoteRow.contentOffset = CGPoint(x: -margin, y: 0)
        host.addSubview(emoteRow)
        bar.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(bar)
        // "View comments 12", one bubble, leads the row, then the emotes
        // (the owner, 2026-12-08).
        if offersViewComments { emoteRow.setLeadingItem(viewComments) } else { emoteRow.setLeadingItem(nil) }
        let guide = host.keyboardLayoutGuide
        guide.usesBottomSafeArea = false
        let trailing = bar.trailingAnchor.constraint(
            equalTo: host.trailingAnchor, constant: -(sourceFrame == nil ? margin : growingTrailing)
        )
        barTrailing = trailing
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: margin),
            trailing,
            bar.bottomAnchor.constraint(equalTo: guide.topAnchor, constant: -Spacing.sm).withPriority(.defaultHigh),
            bar.bottomAnchor.constraint(lessThanOrEqualTo: host.safeAreaLayoutGuide.bottomAnchor),
            // Out of the source's row: the keys carry it up from there.
            bar.bottomAnchor.constraint(
                lessThanOrEqualTo: host.topAnchor, constant: sourceFrame?.maxY ?? window.bounds.height
            ),
            // The row over the field; it moves up as the field grows.
            emoteRow.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            emoteRow.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            emoteRow.heightAnchor.constraint(equalToConstant: QuickComposerEmoteRow.height),
            // Room between the row and the field (the owner, 2026-12-08).
            emoteRow.bottomAnchor.constraint(equalTo: bar.topAnchor, constant: -Spacing.sm),
            // The tray: from above the row to the screen's bottom, behind
            // the keys, riding with them.
            tray.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            tray.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            tray.topAnchor.constraint(equalTo: emoteRow.topAnchor, constant: -QuickComposerTray.topInset),
            tray.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
        setViewCommentsTitle()
        bar.draftText = drafts[id] ?? ""
        host.layoutIfNeeded()
        standGhost()
        if followsSystemKeyboard, raisesKeys { bar.focusComposer() }
        onPresentedChange?(true)
    }

    /// A voice hold begun outside the field — a bar's 💬 held (#2844) —
    /// recorded in the composer's field as its own hold would be: the
    /// finger's events, relayed to the field's recorder.
    public func relayVoiceHold(_ event: CommentsInputBar.VoiceHoldEvent) {
        bar.onVoiceHold?(event)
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
        // A failure says so in the bubble's place, until the next try.
        let content = AppButton.Content(
            title: failure ?? "View comments", count: failure == nil && commentCount > 0 ? commentCount : nil
        )
        if viewComments.content != content { viewComments.setContent(content, animated: viewComments.window != nil) }
        viewComments.isEnabled = failure == nil
    }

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

    /// What rides in the tray: down together with the keys as they go.
    private var trayParts: [UIView] { [tray, emoteRow, bar] }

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
        // ⚠️ THE TRAY GOES DOWN WITH THE KEYS, off the screen, on their
        // curve (#2783, the owner on the device, 2026-12-08): the field is
        // held above the home indicator, so the tray stopped at the bottom
        // and vanished at once when the keys had gone. Grown out of a field,
        // the ghost's way back stands in for it.
        let travel = ghost == nil ? max(0, host.bounds.height - tray.frame.minY) : 0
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

    /// Where the composer's field stands in the host: the bar's leading run,
    /// short of its end's button, on its foot.
    private var composerFieldFrame: CGRect {
        let side = CommentsInputBar.Metrics.controlSize
        let frame = bar.frame
        return CGRect(
            x: frame.minX, y: frame.maxY - side, width: max(side, frame.width - Self.trailingRoom), height: side
        )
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
        viewComments.alpha = 0
        tray.alpha = 0
        emoteRow.alpha = 0
    }

    /// The ghost and the composer cross, in the middle of the keys' move.
    private func cross(toComposer: Bool, duration: TimeInterval) {
        guard ghost != nil else { return }
        let change = {
            self.ghost?.alpha = toComposer ? 0 : 1
            self.bar.alpha = toComposer ? 1 : 0
            self.viewComments.alpha = toComposer ? 1 : 0
            self.tray.alpha = toComposer ? 1 : 0
            self.emoteRow.alpha = toComposer ? 1 : 0
        }
        guard duration > 0 else { return change() }
        UIView.animate(
            withDuration: duration * Self.crossShare, delay: duration * (1 - Self.crossShare) / 2,
            options: [.beginFromCurrentState], animations: change
        )
    }

    /// The composer gone, its draft kept for its target.
    private func tearDown() {
        guard let id = targetID else { return }
        isKeyboardUp = false
        let draft = bar.draftText
        if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { drafts[id] = nil } else { drafts[id] = draft }
        bar.endEditing(true)
        bar.removeFromSuperview()
        // The line and its count stay in their stack: the row keeps it.
        emoteRow.removeFromSuperview()
        tray.removeFromSuperview()
        dim.removeFromSuperview()
        ghost?.removeFromSuperview()
        ghost = nil
        source?.alpha = sourceAlpha
        source = nil
        sourceFrame = nil
        barTrailing = nil
        bar.alpha = 1
        viewComments.alpha = 1
        tray.alpha = 1
        emoteRow.alpha = 1
        for part in trayParts { part.transform = .identity }
        host.removeFromSuperview()
        targetID = nil
        onPresentedChange?(false)
    }

    #if DEBUG
    /// The draft kept for `id`. Tests.
    public func debugDraft(for id: String) -> String? { drafts[id] }
    /// What the line over the field says. Tests.
    public var debugViewCommentsTitle: String? { viewComments.content.title }
    /// The count's badge, nil when it shows none. Tests.
    public var debugCountBadge: String? { viewComments.content.count.map { CountFormatter.compactString(for: $0) } }
    /// Taps "View comments". Tests.
    public func debugTapViewComments() { viewCommentsTapped() }
    /// A touch outside the bar. Tests.
    public func debugTouchOutside() { host.onTouchOutside?() }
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
    /// Whether its keys are up. Tests.
    public var debugIsKeyboardUp: Bool { isKeyboardUp }
    /// The tray, while up (#2783). Tests.
    var debugTray: QuickComposerTray? { tray.superview == nil ? nil : tray }
    /// The emote row (#2783). Tests.
    var debugEmoteRow: QuickComposerEmoteRow { emoteRow }
    #endif
}

/// The composer's host, over the whole window: its subviews take their
/// touches; any other touch it takes itself and reports once, as it begins.
private final class QuickComposerHost: UIView {
    var onTouchOutside: (() -> Void)?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        onTouchOutside?()
    }
}

private extension NSLayoutConstraint {
    func withPriority(_ priority: UILayoutPriority) -> NSLayoutConstraint {
        self.priority = priority
        return self
    }
}
