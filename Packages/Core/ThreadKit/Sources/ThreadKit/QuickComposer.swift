import CoreModels
import DesignSystem
import UIKit

/// A quick comment over the post (#2760): the app's composer
/// (`CommentsInputBar`) docked on the keyboard, the post under a light dim,
/// no sheet. ONE host for every surface that comments quickly — the
/// full-screen media page now, the post lists' inline composer next
/// (#2442); a second copy is not acceptable.
///
/// ```
///   ┌──────────┐
///   │   post   │  ← stays put, plays on, under the dim; a tap here closes
///   │░░░░░░░░░░│
///   │ View comments (12)          ← the way to the sheet, at rest
///   │[◉][ Add a comment… ][☺]│    ← the composer, on the keys' top
///   │▓▓▓▓ keyboard ▓▓▓▓▓▓▓▓▓▓│
///   └──────────┘
/// ```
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
    private let viewComments = UIButton(type: .system)
    private var drafts: [String: String] = [:]
    private var commentCount = 0
    private let observers = NotificationTokens()
    private var isKeyboardUp = false

    public init() {
        dim.backgroundColor = .black
        dim.isUserInteractionEnabled = false
        host.onTouchOutside = { [weak self] in self?.dismiss() }
        bar.tracksKeyboard = false
        bar.onSend = { [weak self] text in self?.submit(text) }
        bar.showsStake = false
        // No avatar over the keys, the detached composer's rule (the owner,
        // 2026-11-04): the field takes its room.
        bar.showsAvatar = false
        viewComments.titleLabel?.font = .scaledFont(forTextStyle: .footnote, weight: .semibold)
        viewComments.setTitleColor(.white.withAlphaComponent(0.85), for: .normal)
        viewComments.contentHorizontalAlignment = .leading
        viewComments.addAction(UIAction { [weak self] _ in self?.viewCommentsTapped() }, for: .primaryActionTriggered)
        let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swipedDown))
        swipe.direction = .down
        swipe.cancelsTouchesInView = false
        bar.addGestureRecognizer(swipe)
        let center = NotificationCenter.default
        observers.add(center.addObserver(
            forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main
        ) { [weak self] note in
            let duration = (note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
            MainActor.assumeIsolated { self?.keyboardWillShow(duration: duration) }
        })
        observers.add(center.addObserver(
            forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main
        ) { [weak self] note in
            let duration = (note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
            MainActor.assumeIsolated { self?.keyboardWillHide(duration: duration) }
        })
        observers.add(center.addObserver(
            forName: UIResponder.keyboardDidHideNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.tearDown() } })
    }

    /// The composer up over `window` for `id`, its draft back, the keys
    /// asked for at once.
    public func present(for id: String, commentCount: Int, in window: UIWindow) {
        guard targetID == nil else { return }
        targetID = id
        self.commentCount = commentCount
        host.frame = window.bounds
        host.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.addSubview(host)
        dim.frame = host.bounds
        dim.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        dim.alpha = 0
        host.addSubview(dim)
        bar.translatesAutoresizingMaskIntoConstraints = false
        viewComments.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(bar)
        host.addSubview(viewComments)
        let guide = host.keyboardLayoutGuide
        guide.usesBottomSafeArea = false
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: host.safeAreaLayoutGuide.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: host.safeAreaLayoutGuide.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: guide.topAnchor, constant: -Spacing.sm).withPriority(.defaultHigh),
            bar.bottomAnchor.constraint(lessThanOrEqualTo: host.safeAreaLayoutGuide.bottomAnchor),
            viewComments.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: Spacing.lg),
            viewComments.trailingAnchor.constraint(lessThanOrEqualTo: bar.trailingAnchor, constant: -Spacing.lg),
            viewComments.bottomAnchor.constraint(equalTo: bar.topAnchor, constant: -Spacing.xs),
        ])
        setViewCommentsTitle()
        bar.draftText = drafts[id] ?? ""
        host.layoutIfNeeded()
        bar.focusComposer()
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
        let title = failure ?? (commentCount > 0 ? "View comments (\(commentCount))" : "View comments")
        viewComments.setTitle(title, for: .normal)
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

    private func keyboardWillShow(duration: TimeInterval) {
        guard isPresented else { return }
        isKeyboardUp = true
        UIView.animate(withDuration: duration) { self.dim.alpha = Self.dimAlpha }
    }

    private func keyboardWillHide(duration: TimeInterval) {
        guard isPresented else { return }
        UIView.animate(withDuration: duration) { self.dim.alpha = 0 }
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
        dim.removeFromSuperview()
        host.removeFromSuperview()
        targetID = nil
        onPresentedChange?(false)
    }

    #if DEBUG
    /// The draft kept for `id`. Tests.
    public func debugDraft(for id: String) -> String? { drafts[id] }
    /// What the line over the field says. Tests.
    public var debugViewCommentsTitle: String? { viewComments.title(for: .normal) }
    /// Taps "View comments". Tests.
    public func debugTapViewComments() { viewCommentsTapped() }
    /// A touch outside the bar. Tests.
    public func debugTouchOutside() { host.onTouchOutside?() }
    /// The dim's alpha now. Tests.
    public var debugDimAlpha: CGFloat { dim.alpha }
    /// The window's view the composer stands in, while up. Tests.
    public var debugHost: UIView? { host.superview == nil ? nil : host }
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
