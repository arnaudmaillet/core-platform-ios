import UIKit

/// A window over the app's that takes a touch only on what it draws, and is
/// never the key window: the toasts' (`ToastOverlay`), and the debug button's.
///
/// ⚠️ NEVER KEY. A window that takes a touch becomes key by default: a tap on
/// a toast's Retry made the overlay key, the app's window stopped being it,
/// and the toast that Retry fired went to `Feedback`'s in-screen fallback
/// (`ToastOverlay.overlay(for:)` serves the key window only) — and the
/// keyboard's first responder lives in the key window too.
open class PassThroughWindow: AppWindow {
    override open var canBecomeKey: Bool { false }

    override open func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        guard let hit, hit !== self, hit !== rootViewController?.view else { return nil }
        return hit
    }
}

/// A pass-through window's root: it never votes on what the app's own window
/// decides — the interface orientations and the status bar — and hands every
/// question back to the app window's root.
open class PassThroughRootController: UIViewController {
    private weak var appWindow: UIWindow?

    public init(appWindow: UIWindow) {
        self.appWindow = appWindow
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private var appRoot: UIViewController? { appWindow?.rootViewController }

    override open var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        appRoot?.supportedInterfaceOrientations ?? super.supportedInterfaceOrientations
    }

    override open var preferredStatusBarStyle: UIStatusBarStyle {
        appRoot?.preferredStatusBarStyle ?? super.preferredStatusBarStyle
    }

    override open var prefersStatusBarHidden: Bool {
        appRoot?.prefersStatusBarHidden ?? super.prefersStatusBarHidden
    }
}
