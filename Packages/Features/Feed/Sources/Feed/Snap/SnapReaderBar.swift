import DesignSystem
import ThreadKit
import UIKit

/// The full-screen page's bottom bar, drawn at the composer's height (#3160).
///
/// ⚠️ A REAL UITOOLBAR, OWNED BY THE SCREEN. UIKit draws a bar's item 48 pt high
/// whatever its bar's height, and the navigation controller's bar is UIKit's to
/// place: this one is laid out larger and drawn at `fit`, as the composer's last
/// bubble is (`TrailingBubbleBar`), and keeps UIKit's change between two items.
/// The bar as a whole comes and goes by its own alpha: nothing UIKit animates
/// is animated here (`dev/BAR_CONTRACT.md`, R3).
final class SnapReaderBar: UIToolbar {
    static let itemSide: CGFloat = 48
    static let fit: CGFloat = ComposerPlace.height / itemSide

    /// What UIKit leaves on each side of a bar's items, laid out.
    static let ownMargin: CGFloat = 20

    override init(frame: CGRect) {
        super.init(frame: frame)
        let appearance = UIToolbarAppearance()
        appearance.configureWithTransparentBackground()
        standardAppearance = appearance
        compactAppearance = appearance
        scrollEdgeAppearance = appearance
        tintColor = .label
        // Its own margins: the screen's, kept past a bar that starts inside them,
        // would move the items as the bar does.
        preservesSuperviewLayoutMargins = false
        insetsLayoutMarginsFromSafeArea = false
        directionalLayoutMargins = NSDirectionalEdgeInsets(
            top: 0, leading: Self.ownMargin, bottom: 0, trailing: Self.ownMargin
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Over the stack's screens, where UIKit draws its own toolbar: a bar in the
    /// page would stay hidden under a post's flight until it lands (filmed).
    func stand(in view: UIView) {
        let indicator = view.window.map { $0.safeAreaInsets.bottom > 0 } ?? true
        if superview !== view {
            view.addSubview(self)
            translatesAutoresizingMaskIntoConstraints = false
            let width = widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: 1 / Self.fit)
            let foot = centerYAnchor.constraint(equalTo: view.bottomAnchor)
            NSLayoutConstraint.activate([
                width, foot, heightAnchor.constraint(equalToConstant: Self.itemSide),
                centerXAnchor.constraint(equalTo: view.centerXAnchor),
            ])
            seat = (width, foot)
            transform = CGAffineTransform(scaleX: Self.fit, y: Self.fit)
        }
        seat?.width.constant = 2 * (Self.ownMargin - ComposerPlace.restingSide(hasIndicator: indicator) / Self.fit)
        seat?.foot.constant = -ComposerPlace.restingBottom(hasIndicator: indicator) - ComposerPlace.height / 2
    }

    /// The one over `stack`'s screens, for what must stop short of it.
    static func standing(in stack: UINavigationController) -> SnapReaderBar? {
        stack.view.subviews.lazy.compactMap { $0 as? SnapReaderBar }.first
    }

    private var seat: (width: NSLayoutConstraint, foot: NSLayoutConstraint)?

    /// Comes or goes with `coordinator`'s transition, at once without one. A
    /// transition given up puts it back.
    func show(_ shown: Bool, with coordinator: (any UIViewControllerTransitionCoordinator)?) {
        guard let coordinator else { return alpha = shown ? 1 : 0 }
        // Asked out of a way given up, a close's or a return's: that way is over,
        // and its end would undo what is asked now (filmed).
        if coordinator.isCancelled { return fade(to: shown ? 1 : 0) }
        // Held by a finger: it leaves as the grab begins, as UIKit's does, and
        // comes back once the grab is given up. Left to the way itself, it stayed
        // for the whole grab, then over the tab bar coming back (filmed).
        if !shown, coordinator.isInteractive {
            fade(to: 0)
            coordinator.animate(alongsideTransition: nil) { context in
                if context.isCancelled { self.fade(to: 1) }
            }
            return
        }
        if shown { UIView.performWithoutAnimation { alpha = 0; superview?.layoutIfNeeded() } }
        coordinator.animate(alongsideTransition: { _ in
            guard shown else { return self.alpha = 0 }
            // Over the way's last half, as UIKit's comes: sooner, it stands on the
            // tab bar that is leaving.
            UIView.animateKeyframes(withDuration: 0, delay: 0) {
                UIView.addKeyframe(withRelativeStartTime: 0.5, relativeDuration: 0.5) { self.alpha = 1 }
            }
        }, completion: { context in
            if context.isCancelled { self.alpha = shown ? 0 : 1 }
        })
    }

    private func fade(to alpha: CGFloat) {
        let way: MotionPace.Way = alpha > 0 ? .arriving : .leaving
        UIView.animate(
            withDuration: MotionPace.duration(of: .element, way), delay: 0,
            options: [.beginFromCurrentState, .allowUserInteraction]
        ) { self.alpha = alpha }
    }

    /// Its items' touches, never its own: beside them, the page's.
    ///
    /// ⚠️ BY WHERE THE ITEMS STAND, not by who answers: on iOS 26 one hosting view
    /// of UIKit's covers the bar and answers everywhere, items or not (CI, 26.2).
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard (items ?? []).contains(where: { stands($0, at: point.x) }) else { return nil }
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }

    /// The glass goes this far past what an item holds, on each side.
    static let glassSpill: CGFloat = 6

    private func stands(_ item: UIBarButtonItem, at x: CGFloat) -> Bool {
        // A space takes nothing.
        guard item.customView != nil || item.image != nil || item.title != nil else { return false }
        let frame = item.customView.map { convert($0.bounds, from: $0) } ?? item.frame(in: self) ?? .null
        return !frame.isEmpty && frame.minX - Self.glassSpill <= x && x <= frame.maxX + Self.glassSpill
    }
}
