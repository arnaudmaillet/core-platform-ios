import DesignSystem
import Testing
import UIKit
@testable import EmoteKit

/// The rail and its page's gestures (#3215, the owner on their iPhone: the
/// long press's finger, going down to open the library, also pulled the text
/// page back; the page popped and the library stayed alone over the map).
@MainActor
@Suite(.serialized, .sharesMainThread)
struct ReactionPageOwnershipTests {
    typealias Stage = ReactionOverlayStage

    /// Counts its cancellations: UIKit drops the touch a recogniser tracks
    /// when it is turned off, and gives it only the next once it is back on.
    private final class PagePan: UIPanGestureRecognizer {
        var cancellations = 0
        override var isEnabled: Bool { didSet { if !isEnabled { cancellations += 1 } } }
    }

    // MARK: - The press's finger

    /// The rail's opening takes the finger from every recogniser of the page
    /// that holds it, from the ♥ up — the page's pull, the pager, the back
    /// swipe — and leaves them on for the next touch.
    @Test func theRailsOpeningTakesThePressesFingerFromThePage() {
        let stage = Stage(.high)
        defer { stage.close() }
        let screen = UIView(frame: stage.window.bounds)
        let scroller = UIView(frame: stage.window.bounds)
        let aside = UIView(frame: stage.window.bounds)
        [aside, scroller].forEach(screen.addSubview)
        stage.window.addSubview(screen)
        scroller.addSubview(stage.row)
        let pans = [stage.heart, stage.row, scroller, screen].map { view in
            let pan = PagePan()
            view.addGestureRecognizer(pan)
            return pan
        }
        let elsewhere = PagePan(), system = PagePan()
        aside.addGestureRecognizer(elsewhere)
        stage.window.addGestureRecognizer(system)
        let finger = HeldFinger(y: 220)
        stage.heart.addGestureRecognizer(finger)
        stage.open(finger: finger)
        #expect(pans.map(\.cancellations) == [1, 1, 1, 1], "the page still has the finger")
        #expect(pans.allSatisfy(\.isEnabled) && finger.isEnabled)
        #expect(elsewhere.cancellations == 0 && system.cancellations == 0)
        #expect(stage.overlay.followedFinger === finger, "the rail lost its finger")
    }

    /// While the press's finger is down, another one drags nothing and its tap
    /// closes nothing; once it is up, the next touch does.
    @Test func aSecondFingerDoesNothing() {
        let stage = Stage(.high)
        defer { stage.close() }
        let finger = HeldFinger(y: 220)
        stage.open(finger: finger)
        let host = stage.overlay.host
        #expect(host.canDrag?(true, false) == false && host.canDrag?(false, false) == false)
        stage.overlay.debugTapOutside()
        #expect(stage.overlay.isPresented, "the second finger's tap closed it")
        finger.isDown = false
        stage.overlay.fingerChanged(finger)
        #expect(host.canDrag?(true, false) == true && host.canDrag?(false, false) == true)
        #expect(host.pan.maximumNumberOfTouches == 1 && host.cardPan.maximumNumberOfTouches == 1)
        stage.overlay.debugTapOutside()
        #expect(!stage.overlay.isPresented)
    }

    // MARK: - The page gone

    /// How a page leaves with the rail up. `taken`: out of the window, and no
    /// screen is told.
    enum Way: CaseIterable, Sendable { case pop, push, tab, taken, cover, hidden }
    /// What is up when it does.
    enum Shown: CaseIterable, Sendable { case rail, library, closing }

    /// Whatever takes the page away, the rail is gone with it, at once.
    @Test(arguments: Way.allCases, Shown.allCases)
    func theRailNeverOutlivesItsPage(_ way: Way, _ up: Shown) async throws {
        let window = AppWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        let page = UIViewController(), stack = UINavigationController(rootViewController: UIViewController())
        let tabs = PageTabsHost(stack, UIViewController())
        window.rootViewController = tabs
        window.isHidden = false
        defer { window.isHidden = true }
        stack.setViewControllers(stack.viewControllers + [page], animated: false)
        let heart = UIView(frame: CGRect(x: 240, y: 220, width: 44, height: 40))
        page.view.addSubview(heart)
        window.layoutIfNeeded()
        #expect(await settle { heart.window != nil }, "guard: the page is not on show")
        let overlay = ReactionRailOverlay(engine: Stage.engine, recents: Stage.scratchRecents())
        overlay.showsExpandButton = true
        overlay.heights = Stage.scratchHeights()
        var dismissed = 0
        overlay.onDismiss = { dismissed += 1 }
        // Held: only the page's leaving can end anything.
        overlay.debugHoldClock { 100 }
        overlay.present(Stage.reactions(8), from: .init(view: heart), in: window)
        if up != .rail { overlay.expand() }
        overlay.debugSettle()
        if up == .closing { overlay.dismiss() }
        #expect(overlay.debugHost.superview === window && dismissed == 0, "guard: it is up")
        switch way {
        case .pop: stack.setViewControllers([stack.viewControllers[0]], animated: false)
        case .push: stack.pushViewController(UIViewController(), animated: false)
        case .tab, .taken:
            tabs.change(tellingScreens: way == .tab)
            #expect(page.view.window == nil, "guard: the tab left is still in the window")
        case .cover:
            page.present(UIViewController(), animated: false)
            // A package's test host never completes a modal: the container
            // UIKit puts in the window for it is put here by hand.
            window.addSubview(UIView())
        case .hidden: overlay.debugPageWatch.debugAppHidden()
        }
        #expect(await settle { overlay.debugHost.superview == nil }, "\(way): the rail is alone over another page")
        #expect(dismissed == 1 && !overlay.isPresented && !overlay.isExpanded)
        #expect(page.children.isEmpty, "the watch stayed on the page")
    }
}

/// Two tabs, as far as a page can tell: the change takes the first one's
/// screens out of the window and puts the other's in.
///
/// ⚠️ NOT A `UITabBarController`. A package test's window has no scene, and on
/// iOS 26.2 the system's own does not change tabs there (#3204): the page never
/// left, and the rail was right to stay.
@MainActor
private final class PageTabsHost: UIViewController {
    private let first: UIViewController, second: UIViewController

    override var shouldAutomaticallyForwardAppearanceMethods: Bool { false }

    init(_ first: UIViewController, _ second: UIViewController) {
        self.first = first
        self.second = second
        super.init(nibName: nil, bundle: nil)
        for tab in [first, second] {
            addChild(tab)
            tab.didMove(toParent: self)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("built in code") }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        guard first.viewIfLoaded?.superview == nil else { return }
        show(first, insteadOf: nil, tellingScreens: true)
    }

    func change(tellingScreens: Bool) { show(second, insteadOf: first, tellingScreens: tellingScreens) }

    private func show(_ incoming: UIViewController, insteadOf outgoing: UIViewController?, tellingScreens: Bool) {
        if tellingScreens {
            outgoing?.beginAppearanceTransition(false, animated: false)
            incoming.beginAppearanceTransition(true, animated: false)
        }
        outgoing?.view.removeFromSuperview()
        incoming.view.frame = view.bounds
        view.addSubview(incoming.view)
        view.layoutIfNeeded()
        guard tellingScreens else { return }
        outgoing?.endAppearanceTransition()
        incoming.endAppearanceTransition()
    }
}
