import CoreModels
import DesignSystem
import ThreadKit
import UIKit

/// The comments sheet's composer, edited in a bar of its own over the
/// keyboard — TikTok's and Instagram's way (#2087, the owner, 2026-11-04),
/// on the expanded detent: collapsed, the sheet rides the keys instead.
///
/// ⚠️ UIKIT RAISES A SHEET OVER THE KEYBOARD OF A FIELD IN IT, and nothing
/// turns that off; taking the rise back frame by frame was tried and ran
/// away. A field OUTSIDE the sheet leaves it be (measured, 2026-11-04): the
/// sheet's own bar never edits — a tap on it, a reply, hand this bar the
/// keyboard instead. It stands on the keys' guide, over the rows, on the
/// soft edge the app's composers stand on; the sheet and the media do not
/// move, nor the rows but for a reply, which rises over the bar (#2487,
/// `onRise`). The draft goes back to the sheet's bar as the keyboard goes.
///
/// ⚠️ NOTHING CHANGES AT THE HAND-OVER (the owner, 2026-11-04): the bar
/// takes the sheet's bar's place exactly, and the sheet's own soft edge
/// with it.
///
/// ⚠️ THE SHEET'S SOFT EDGE, NOT A FROST OF ITS OWN (#2745): the bar takes
/// the sheet's bar's pocket over the visible stream (`SoftBottomEdge`) as it
/// detaches and gives it back as it returns, so the edge under it is the
/// one the sheet wears at rest, the conversation's and the text page's. Its
/// hand-built band (a ramped `ProgressiveFrostView` on under the keys) goes.
@MainActor
final class SnapCommentsDetachedComposer {
    private weak var source: CommentsInputBar?
    private let bar = CommentsInputBar()
    /// The sheet's soft bottom edge: the sheet's bar is its pocket, this bar
    /// while it edits.
    private let bottomEdge: SoftBottomEdge
    /// Asked as the sheet's bar is about to edit: false lets it edit where
    /// it stands, the sheet riding the keys as UIKit raises it — a collapsed
    /// sheet's way (the owner, 2026-11-04).
    var detaches: (() -> Bool)?
    /// Whether the bar edits, for the sheet (a tap on it ends editing, its
    /// height holds meanwhile).
    var onEditingChanged: ((Bool) -> Void)?
    /// How far the bar stands over the sheet's bar, in the sheet's own
    /// points, as the keys move it: the panel's rows follow it for a reply
    /// (`PostDetailViewController.followDetachedComposer`, #2487).
    var onRise: ((CGFloat) -> Void)?
    private(set) var isEditingDetached = false
    /// The window's whole bounds: its keyboard guide is the keys' (the
    /// window's own does not follow them, measured 2026-11-04). While the
    /// bar edits, it takes every touch outside the bar.
    private let host = PassThroughView()
    private let observers = NotificationTokens()
    private var isEditing = false

    init(source: CommentsInputBar, bottomEdge: SoftBottomEdge) {
        self.source = source
        self.bottomEdge = bottomEdge
        host.onLayout = { [weak self] in self?.followRise() }
        // Any touch outside the bar while the keys are up puts them away,
        // and nothing else — a row's own action never fires with it
        // (TikTok's way, the owner 2026-11-04).
        host.onTouchOutside = { [weak self] in self?.endEditing() }
        source.shouldBeginEditing = { [weak self] in
            guard let self, detaches?() ?? true else { return true }
            beginEditing()
            return false
        }
        bar.tracksKeyboard = false
        bar.onSend = { [weak self] text in self?.send(text) }
        let center = NotificationCenter.default
        observers.add(center.addObserver(
            forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main
        ) { [weak self] note in
            let duration = (note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
            MainActor.assumeIsolated { self?.setAvatarShown(false, duration: duration) }
        })
        observers.add(center.addObserver(
            forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main
        ) { [weak self] note in
            let duration = (note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
            MainActor.assumeIsolated {
                self?.keyboardWillHide()
                self?.setAvatarShown(true, duration: duration)
            }
        })
        observers.add(center.addObserver(
            forName: UIResponder.keyboardDidHideNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.tearDown() } })
    }

    /// The keyboard into the bar over it, the sheet's bar hidden meanwhile.
    private func beginEditing() {
        guard detach() else { return }
        bar.focusComposer()
    }

    /// The bar over the sheet's, in its place and with its soft edge, the
    /// sheet's bar hidden: the hand-over without the keys (tests drive it
    /// with no keyboard). False when it cannot detach.
    func detach() -> Bool {
        guard !isEditing, let source, let window = source.window else { return false }
        isEditing = true
        bar.mirrorLook(of: source)
        // The sheet's bar's face at the hand-over; the avatar goes as the
        // keys rise (`keyboardWillShow`).
        bar.showsAvatar = true
        bar.draftText = source.draftText
        let frame = source.convert(source.bounds, to: window)
        host.frame = window.bounds
        host.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.addSubview(host)
        bar.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(bar)
        let guide = host.keyboardLayoutGuide
        guide.usesBottomSafeArea = false
        // ⚠️ THE SHEET'S SCALE (measured, 2026-11-04): a floating sheet lays
        // its content out at the screen's width and draws it scaled down
        // (×0.96 on an iPhone 18 Pro) — its bar 43.2 pt high for this one's
        // 45, a jump in size at the hand-over. This bar is laid out at the
        // sheet's bar's own size and drawn at its scale, about its centre:
        // its constraints place it unscaled, so its foot is offset by the
        // half-height the scale takes off.
        let scale = source.bounds.width > 0 ? frame.width / source.bounds.width : 1
        bar.transform = CGAffineTransform(scaleX: scale, y: scale)
        let shrink = source.bounds.height * (1 - scale) / 2
        NSLayoutConstraint.activate([
            bar.widthAnchor.constraint(equalToConstant: source.bounds.width),
            bar.centerXAnchor.constraint(equalTo: host.leadingAnchor, constant: frame.midX),
            // Where the sheet's bar stands with no keyboard, on the keys' top
            // with one, riding them both ways.
            bar.bottomAnchor.constraint(equalTo: guide.topAnchor, constant: shrink - Spacing.sm)
                .withPriority(.defaultHigh),
            bar.bottomAnchor.constraint(lessThanOrEqualTo: host.topAnchor, constant: frame.maxY + shrink),
        ])
        host.layoutIfNeeded()
        // The sheet's soft edge comes with the bar, in its place.
        bottomEdge.move(to: bar)
        hideSource(true)
        isEditingDetached = true
        onEditingChanged?(true)
        return true
    }

    /// ⚠️ THE SHEET'S BAR'S CONTENT, NOT THE BAR (measured, 2026-11-04): the
    /// sheet's bottom soft edge is drawn for its pocket, and went with the
    /// bar's alpha — the sheet's foot lost its edge as the keys rose.
    private var hiddenSourceViews: [UIView] = []

    private func hideSource(_ hidden: Bool) {
        if hidden, let source {
            hiddenSourceViews = source.subviews.filter { $0.alpha > 0 }
            hiddenSourceViews.forEach { $0.alpha = 0 }
        } else {
            hiddenSourceViews.forEach { $0.alpha = 1 }
            hiddenSourceViews = []
        }
    }

    /// The bar's rise, for a reply riding it (#2487).
    private func followRise() {
        guard isEditing else { return }
        onRise?(riseOverSource)
    }

    /// The bar's top over the sheet's bar's, carried into the sheet's
    /// content: the floating sheet's scale is taken off (`beginEditing`).
    /// Model frames both, so it reads where the keys and the sheet are going.
    private var riseOverSource: CGFloat {
        guard let source, let parent = source.superview else { return 0 }
        let top = host.convert(CGPoint(x: bar.frame.midX, y: bar.frame.minY), to: parent).y
        return max(0, source.frame.minY - top)
    }

    /// Through the sheet's bar, which holds the send in flight: while one
    /// is, the draft stays here rather than going nowhere.
    private func send(_ text: String) {
        guard let source else { return }
        guard !source.isSending else {
            bar.draftText = text
            return
        }
        source.draftText = text
        source.send()
    }

    /// No avatar over the keys (the owner, 2026-11-04): it fades as the keys
    /// rise, the field taking its room, and comes back as they go — on the
    /// keys' own time, so the bar lands back on the sheet's bar's face.
    /// The sheet's own bar, editing where it stands, does the same: its
    /// avatar's menu would put the keys away.
    private func setAvatarShown(_ shown: Bool, duration: TimeInterval) {
        let editing: CommentsInputBar
        if isEditing {
            editing = bar
        } else if let source, shown ? !source.showsAvatar : source.isEditingDraft {
            editing = source
        } else {
            return
        }
        guard editing.showsAvatar != shown else { return }
        UIView.animate(withDuration: duration, delay: 0, options: [.beginFromCurrentState, .curveEaseInOut]) {
            editing.showsAvatar = shown
        }
    }

    /// The draft back to the sheet's bar as the keyboard goes.
    private func keyboardWillHide() {
        guard isEditing, let source else { return }
        source.draftText = bar.draftText
    }

    func endEditing() {
        bar.endEditing(true)
    }

    /// The bar gone, the sheet's bar back.
    func tearDown() {
        guard isEditing else { return }
        isEditing = false
        onRise?(0)
        source?.draftText = bar.draftText
        bar.endEditing(true)
        // The sheet's bar takes its soft edge back before this one leaves.
        if let source { bottomEdge.move(to: source) }
        bar.removeFromSuperview()
        bar.transform = .identity
        host.removeFromSuperview()
        hideSource(false)
        isEditingDetached = false
        onEditingChanged?(false)
    }
}

/// The bar's host: its subviews take their touches; any other touch it
/// takes itself and reports, once, as it begins.
private final class PassThroughView: UIView {
    var onLayout: (() -> Void)?
    var onTouchOutside: (() -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }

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
