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
    private let viewComments = UIButton(type: .system)
    /// The post's count, a badge after "View comments" rather than "(12)"
    /// in its words (the owner on the device, 2026-12-06).
    private let countBadge = QuickComposerCountBadge()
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
        viewComments.titleLabel?.font = .scaledFont(forTextStyle: .footnote, weight: .semibold)
        viewComments.setTitleColor(.white.withAlphaComponent(0.85), for: .normal)
        viewComments.contentHorizontalAlignment = .leading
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
    /// when there is one on screen.
    public func present(for id: String, commentCount: Int, in window: UIWindow, from source: UIView? = nil) {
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
        viewComments.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(bar)
        host.addSubview(viewComments)
        countBadge.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(countBadge)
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
            viewComments.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: Spacing.lg),
            // The row between the line and the field, closest to the field;
            // it and the line move up as the field grows.
            emoteRow.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            emoteRow.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            emoteRow.heightAnchor.constraint(equalToConstant: emoteRow.emotes.isEmpty ? 0 : QuickComposerEmoteRow.height),
            emoteRow.bottomAnchor.constraint(equalTo: bar.topAnchor, constant: -Spacing.xs),
            viewComments.bottomAnchor.constraint(equalTo: emoteRow.topAnchor, constant: -Spacing.xs),
            // The tray: from above the line to the screen's bottom, behind
            // the keys, riding with them.
            tray.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            tray.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            tray.topAnchor.constraint(equalTo: viewComments.topAnchor, constant: -QuickComposerTray.topInset),
            tray.bottomAnchor.constraint(equalTo: host.bottomAnchor),
            countBadge.leadingAnchor.constraint(equalTo: viewComments.trailingAnchor, constant: Spacing.xs),
            countBadge.centerYAnchor.constraint(equalTo: viewComments.centerYAnchor),
            countBadge.trailingAnchor.constraint(lessThanOrEqualTo: bar.trailingAnchor, constant: -Spacing.lg),
        ])
        setViewCommentsTitle()
        bar.draftText = drafts[id] ?? ""
        host.layoutIfNeeded()
        standGhost()
        if followsSystemKeyboard { bar.focusComposer() }
        onPresentedChange?(true)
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
        viewComments.setTitle(failure ?? "View comments", for: .normal)
        countBadge.text = failure == nil && commentCount > 0 ? CountFormatter.compactString(for: commentCount) : nil
        viewComments.accessibilityLabel = failure ?? (commentCount > 0 ? "View \(commentCount) comments" : nil)
        viewComments.setTitleColor(failure == nil ? .white.withAlphaComponent(0.85) : .systemRed, for: .normal)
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

    private func keyboardWillShow(duration: TimeInterval, curve: UIView.AnimationOptions) {
        guard isPresented else { return }
        isKeyboardUp = true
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
        UIView.animate(withDuration: duration, delay: 0, options: [curve, .beginFromCurrentState]) {
            self.dim.alpha = 0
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
        countBadge.alpha = 0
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
            self.countBadge.alpha = toComposer ? 1 : 0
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
        viewComments.removeFromSuperview()
        countBadge.removeFromSuperview()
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
        countBadge.alpha = 1
        tray.alpha = 1
        emoteRow.alpha = 1
        host.removeFromSuperview()
        targetID = nil
        onPresentedChange?(false)
    }

    #if DEBUG
    /// The draft kept for `id`. Tests.
    public func debugDraft(for id: String) -> String? { drafts[id] }
    /// What the line over the field says. Tests.
    public var debugViewCommentsTitle: String? { viewComments.title(for: .normal) }
    /// The count's badge, nil when it shows none. Tests.
    public var debugCountBadge: String? { countBadge.isHidden ? nil : countBadge.text }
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

/// The post's count after "View comments": a capsule, white on a light
/// veil of white like the line's words, a circle for one digit.
private final class QuickComposerCountBadge: UIView {
    private let label = UILabel()
    static let height: CGFloat = 18

    var text: String? {
        get { label.text }
        set {
            label.text = newValue
            isHidden = newValue == nil
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        isHidden = true
        backgroundColor = UIColor(white: 1, alpha: 0.22)
        layer.cornerCurve = .continuous
        layer.cornerRadius = Self.height / 2
        label.font = .scaledFont(forTextStyle: .caption2, weight: .bold)
        label.adjustsFontForContentSizeCategory = false
        label.textColor = .white
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Self.height),
            widthAnchor.constraint(greaterThanOrEqualToConstant: Self.height),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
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
