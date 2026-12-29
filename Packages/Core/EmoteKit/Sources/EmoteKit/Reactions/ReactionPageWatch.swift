import DesignSystem
import UIKit

/// Says when the page a rail was opened from stops being the one on show
/// (#3215): it is popped, covered by a push, left for another tab; something
/// is presented over it, or its sheet goes; the app is hidden. The rail is in
/// the window, over all of them, so it would outlive its page.
///
/// A child of the page's screen, as `LeavingScreenLock`'s net is: UIKit tells
/// it of its parent's disappearance, at the start of an interactive pop too.
/// Its view says it as well, by leaving the window with the page: a container
/// that swaps its pages without that word leaves no rail behind. What is
/// presented is read off the window, on `AppWindow`'s word.
@MainActor
final class ReactionPageWatch: UIViewController {
    private var onLeave: (() -> Void)?
    private weak var window: UIWindow?
    private weak var topmost: UIViewController?
    private var listeners: [any NSObjectProtocol] = []

    override func loadView() {
        let view = WatchView(frame: .zero)
        view.onLeaveWindow = { [weak self] in self?.left() }
        view.isHidden = true
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        self.view = view
    }

    /// Watches the screen `source` stands on until it leaves, told once, or
    /// `stop()`.
    func watch(_ source: UIView, in window: UIWindow, onLeave: @escaping () -> Void) {
        stop()
        self.window = window
        topmost = Self.topmost(in: window)
        if let screen = Self.screen(of: source) {
            screen.addChild(self)
            screen.view.addSubview(view)
            didMove(toParent: screen)
        }
        self.onLeave = onLeave
        let center = NotificationCenter.default
        listeners = [
            center.addObserver(forName: AppWindow.subviewsDidChange, object: window, queue: .main) { [weak self] _ in
                // The presentation chain is whole on the next turn.
                Task { @MainActor in self?.readPresentation() }
            },
            center.addObserver(
                forName: UIScene.didEnterBackgroundNotification, object: window.windowScene, queue: .main
            ) { [weak self] _ in MainActor.assumeIsolated { self?.left() } }
        ]
    }

    func stop() {
        onLeave = nil
        listeners.forEach { NotificationCenter.default.removeObserver($0) }
        listeners = []
        guard parent != nil else { return }
        willMove(toParent: nil)
        view.removeFromSuperview()
        removeFromParent()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        left()
    }

    /// Something was presented over the page, or its sheet is gone.
    private func readPresentation() {
        guard let window, Self.topmost(in: window) !== topmost else { return }
        left()
    }

    private func left() {
        let told = onLeave
        onLeave = nil
        told?()
    }

    /// Gone from the window: the page it stands on went.
    private final class WatchView: UIView {
        var onLeaveWindow: (() -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { onLeaveWindow?() }
        }
    }

    #if DEBUG
    /// The app hidden, as its scene says. Tests, which post no notification.
    func debugAppHidden() { left() }
    #endif

    private static func topmost(in window: UIWindow) -> UIViewController? {
        var top = window.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }

    /// The nearest screen that is no container: a container's children are its
    /// screens.
    private static func screen(of view: UIView) -> UIViewController? {
        let responders = sequence(first: view as UIResponder, next: \.next)
        let screen = responders.lazy.compactMap { $0 as? UIViewController }.first
        return screen is UINavigationController || screen is UITabBarController || screen is UIPageViewController
            ? nil : screen
    }
}
