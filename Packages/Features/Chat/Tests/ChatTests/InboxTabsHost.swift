import Testing
import UIKit

/// The shell's tabs, as far as the inbox's bar can tell: selecting one takes
/// the other's stack out of the window and puts its own in, laid out between
/// `viewWillAppear` and `viewDidAppear`, which comes a turn later.
///
/// ⚠️ NOT A `UITabBarController`. A package test's window has no scene, and
/// there the system's own controller may not change tabs: on iOS 26.2 the tab
/// chosen never came into the window, and tests of the return passed without
/// any return (#3204). Here a change happens at once, and `visit` checks it.
@MainActor
final class InboxTabsHost: UIViewController {
    let tabBar = UITabBar()
    private let roots: [UIViewController]

    override var shouldAutomaticallyForwardAppearanceMethods: Bool { false }

    var selectedIndex = 0 {
        didSet {
            guard selectedIndex != oldValue else { return }
            show(roots[selectedIndex], insteadOf: roots[oldValue])
        }
    }

    var selectedRoot: UIViewController { roots[selectedIndex] }

    init(_ roots: [UIViewController]) {
        self.roots = roots
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        tabBar.frame = CGRect(x: 0, y: view.bounds.height - 83, width: view.bounds.width, height: 83)
        tabBar.autoresizingMask = [.flexibleWidth, .flexibleTopMargin]
        view.addSubview(tabBar)
        for root in roots {
            addChild(root)
            root.didMove(toParent: self)
        }
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        guard selectedRoot.viewIfLoaded?.superview == nil else { return }
        show(selectedRoot, insteadOf: nil)
    }

    private func show(_ incoming: UIViewController, insteadOf outgoing: UIViewController?) {
        outgoing?.beginAppearanceTransition(false, animated: false)
        incoming.beginAppearanceTransition(true, animated: false)
        outgoing?.view.removeFromSuperview()
        incoming.view.frame = view.bounds
        view.insertSubview(incoming.view, belowSubview: tabBar)
        view.layoutIfNeeded()
        DispatchQueue.main.async {
            outgoing?.endAppearanceTransition()
            incoming.endAppearanceTransition()
        }
    }

    /// Selects a tab, and says so if the screens did not change places.
    func visit(_ index: Int, sourceLocation: SourceLocation = #_sourceLocation) {
        let left = selectedRoot
        selectedIndex = index
        #expect(left.viewIfLoaded?.window == nil,
                "the tab left is still in the window", sourceLocation: sourceLocation)
        #expect(selectedRoot.viewIfLoaded?.window != nil,
                "the tab chosen is not in the window", sourceLocation: sourceLocation)
    }
}
