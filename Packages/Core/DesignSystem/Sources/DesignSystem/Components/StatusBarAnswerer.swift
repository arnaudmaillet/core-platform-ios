import UIKit

/// Answers for the status bar's ink in a look of its own, and leaves the ink
/// to UIKit (#3154, `ChevronBackNavigationController.statusBarStartingLook`).
///
/// ⚠️ NOBODY'S CHILD. Added to a navigation stack it would be a screen of it,
/// asked for the home indicator, the screen's edges and the orientation.
/// Its view is in the stack's only to have traits: hidden, sizeless, and out
/// of VoiceOver's way.
final class StatusBarAnswerer: UIViewController {
    init(look: UIUserInterfaceStyle) {
        super.init(nibName: nil, bundle: nil)
        overrideUserInterfaceStyle = look
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func loadView() {
        view = UIView(frame: .zero)
        view.isHidden = true
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .default }
}
