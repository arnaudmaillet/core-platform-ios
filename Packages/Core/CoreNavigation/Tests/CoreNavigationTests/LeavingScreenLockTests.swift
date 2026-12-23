import TestSupport
import Testing
import UIKit
@testable import CoreNavigation

/// THE SCREEN CONTRACT (#3042): a screen being left takes no gesture and no
/// touch while the screen coming in is driven, and gets both back on EVERY
/// path — committed, cancelled, interrupted, the driver or the host gone
/// mid-drag — with the safety net at `viewDidAppear` behind them all.
///
/// The interactive push is ended by hand (`debugEndTransition`), as
/// `SwipeStageArbiterTests` does: a headless host never runs a percent-driven
/// transition to its end.
@Suite(.serialized)
@MainActor
struct LeavingScreenLockTests {
    /// A screen with a list in it: a tap on the screen's own view, a tap on
    /// the list, the list scrolled down.
    @MainActor
    private final class Screen: UIViewController {
        let list = UIScrollView()
        let screenTap = UITapGestureRecognizer()
        let listTap = UITapGestureRecognizer()

        override func loadView() {
            view = UIView(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
            list.frame = view.bounds
            list.contentInsetAdjustmentBehavior = .never
            list.contentSize = CGSize(width: 402, height: 4000)
            list.contentOffset = CGPoint(x: 0, y: 120)
            list.addGestureRecognizer(listTap)
            view.addSubview(list)
            view.addGestureRecognizer(screenTap)
        }
    }

    /// A window with a stack, a `Screen` at its root and an arbiter on it.
    @MainActor
    private final class Stack {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let root = Screen()
        let nav: UINavigationController
        let host = Host()
        let arbiter: SwipeStageArbiter

        init() {
            nav = UINavigationController(rootViewController: root)
            host.nav = nav
            arbiter = SwipeStageArbiter(host: host)
            root.loadViewIfNeeded()
            arbiter.install(in: root.view)
            window.rootViewController = nav
            window.isHidden = false
            window.layoutIfNeeded()
        }

        deinit { MainActor.assumeIsolated { window.isHidden = true } }

        /// Begins a push of a plain screen, as the arbiter's pan would.
        func beginPush() {
            let destination = UIViewController()
            arbiter.debugPick(.push { destination })
            arbiter.begin(width: 402)
        }

        /// What a touch in the middle of the screen reaches.
        func hit() -> UIView? {
            root.view.hitTest(CGPoint(x: 200, y: 400), with: nil)
        }

        /// Whether the screen takes its gestures and touches.
        var takesTouches: Bool {
            !LeavingScreenLock.isHeld(on: root) && root.screenTap.isEnabled && root.listTap.isEnabled
                && !(hit() is LeavingScreenShield) && hit()?.isDescendant(of: root.list) == true
        }
    }

    @MainActor
    private final class Host: SwipeStageHosting {
        weak var nav: UINavigationController?
        var ends: [Bool] = []
        func swipeStage(for direction: SwipeDirection, at origin: CGPoint) -> SwipeStage? { nil }
        var swipeNavigationController: UINavigationController? { nav }
        func swipePushDidEnd(committed: Bool) { ends.append(committed) }
    }

    // MARK: - The lock

    /// ⚠️ THE OWNER'S TWO RECORDINGS: the screen left kept moving under the
    /// finger that pushed the profile. From the push's start, a touch on it
    /// lands on the shield, its own recognisers are held off, and the pan
    /// driving the push is the one left running.
    @Test func aPushLocksTheScreenItLeaves() {
        let stack = Stack()
        #expect(stack.takesTouches, "guard: the screen takes touches before the push")
        let offset = stack.root.list.contentOffset

        stack.beginPush()

        #expect(stack.arbiter.isPushing)
        #expect(LeavingScreenLock.isHeld(on: stack.root))
        #expect(stack.hit() is LeavingScreenShield, "a touch (a second finger) reached the screen left")
        #expect(!stack.root.screenTap.isEnabled, "the screen's own recogniser still hears the shield's touches")
        #expect(stack.arbiter.pan.isEnabled, "the lock stopped the pan that drives the push")
        #expect(stack.root.list.contentOffset == offset, "the lock moved the list")
    }

    /// Committed or cancelled: the screen is given back, at the offset it had
    /// (a cancelled push leaves the screen exactly as it was).
    @Test(arguments: [true, false])
    func theScreenIsGivenBackWhenThePushEnds(committed: Bool) {
        let stack = Stack()
        let offset = stack.root.list.contentOffset
        stack.beginPush()
        stack.arbiter.debugPushDriver.debugEndTransition(completed: committed)

        #expect(stack.takesTouches, "the screen left stayed locked after the push ended")
        #expect(stack.root.list.contentOffset == offset, "the screen left is not as it was")
        #expect(stack.host.ends == [committed])
    }

    /// An interruption: the push ends without our animator ever running
    /// (UIKit ran it unanimated, or answered elsewhere) — its `didShow` ends
    /// it, and the screen is given back there too.
    @Test func anInterruptedPushGivesTheScreenBack() {
        let stack = Stack()
        stack.beginPush()
        let driver = stack.arbiter.debugPushDriver
        driver.debugForgetAnimatorVended()
        driver.navigationController(stack.nav, didShow: stack.root, animated: false)

        #expect(!driver.isPushing)
        #expect(stack.takesTouches, "the interrupted push left the screen locked")
    }

    /// ⚠️ THE DRIVER GONE MID-DRAG: the lock is a token, and it ends with the
    /// driver that held it — no path is needed to give the screen back.
    @Test func aDriverGoneMidDragGivesTheScreenBack() {
        let stack = Stack()
        var driver: InteractivePushDriver? = InteractivePushDriver()
        driver?.begin(pushing: UIViewController(), on: stack.nav, leaving: stack.root)
        #expect(LeavingScreenLock.isHeld(on: stack.root))

        driver = nil

        #expect(stack.takesTouches, "a dead driver left the screen locked")
    }

    /// The host gone mid-drag: the push still ends, and the screen left is
    /// still given back — the lock never depended on the host.
    @Test func aHostGoneMidDragStillGivesTheScreenBack() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let root = Screen()
        let nav = UINavigationController(rootViewController: root)
        window.rootViewController = nav
        window.isHidden = false
        defer { window.isHidden = true }
        var host: Host? = Host()
        host?.nav = nav
        let arbiter = SwipeStageArbiter(host: try #require(host))
        root.loadViewIfNeeded()
        arbiter.install(in: root.view)
        arbiter.debugPick(.push { UIViewController() })
        arbiter.begin(width: 402)
        #expect(LeavingScreenLock.isHeld(on: root))

        host = nil
        arbiter.debugPushDriver.debugEndTransition(completed: false)

        #expect(!LeavingScreenLock.isHeld(on: root))
        #expect(root.screenTap.isEnabled && root.listTap.isEnabled)
    }

    /// The screen gone mid-drag: the token holds it weakly, outlives it
    /// safely, and releasing it then does nothing.
    @Test func aScreenGoneMidDragLeavesAnInertToken() {
        weak var gone: Screen?
        // UIKit may autorelease the screen it is handed (`addChild`): the pool
        // drains here, so what is still alive after it is held by the lock.
        let token = autoreleasepool {
            let screen = Screen()
            screen.loadViewIfNeeded()
            gone = screen
            return LeavingScreenLock.hold(screen)
        }
        #expect(token.isHeld)

        #expect(gone == nil, "the lock kept the screen it holds alive")
        token.release()
        #expect(!token.isHeld)
    }

    /// The lock spares only what it was told to, and gives back only what it
    /// took: a recogniser the screen had turned off stays off.
    @Test func theLockGivesBackOnlyWhatItTook() {
        let screen = Screen()
        screen.loadViewIfNeeded()
        let off = UIPanGestureRecognizer()
        off.isEnabled = false
        screen.view.addGestureRecognizer(off)
        let driving = UIPanGestureRecognizer()
        screen.view.addGestureRecognizer(driving)

        let token = LeavingScreenLock.hold(screen, sparing: [driving])
        #expect(driving.isEnabled, "the spared recogniser was stopped")
        #expect(!screen.screenTap.isEnabled)
        token.release()

        #expect(screen.screenTap.isEnabled)
        #expect(!off.isEnabled, "the lock turned on a recogniser the screen had turned off")
        #expect(screen.view.subviews.allSatisfy { !($0 is LeavingScreenShield) }, "the shield stayed")
        token.release()
        #expect(screen.screenTap.isEnabled, "a second release changed something")
    }

    // MARK: - The safety net

    /// ⚠️ A MISSED PATH NEVER LEAVES A SCREEN FROZEN: a lock left held on
    /// purpose is released when the screen appears again.
    @Test func aLockLeftHeldIsReleasedWhenTheScreenAppears() async {
        let stack = Stack()
        let leaked = LeavingScreenLock.hold(stack.root)
        #expect(!stack.takesTouches, "guard: the leaked lock holds")

        stack.root.beginAppearanceTransition(false, animated: false)
        stack.root.endAppearanceTransition()
        #expect(leaked.isHeld, "the screen going away released its lock")
        stack.root.beginAppearanceTransition(true, animated: false)
        stack.root.endAppearanceTransition()

        #expect(await settle { stack.takesTouches }, "the screen appeared and stayed locked")
        #expect(!leaked.isHeld)
    }

    /// The net installed at the lock itself, on a screen already on show,
    /// does not release the lock it was installed for.
    @Test func aNetInstalledByTheLockDoesNotReleaseIt() async throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let screen = Screen()
        window.rootViewController = UINavigationController(rootViewController: screen)
        window.isHidden = false
        window.layoutIfNeeded()
        defer { window.isHidden = true }

        let token = LeavingScreenLock.hold(screen)
        let net = try #require(screen.children.first { $0 is LeavingScreenSafetyNet } as? LeavingScreenSafetyNet)
        // UIKit tells a child added to a screen on show of its appearance,
        // now or a turn later: waited for, then the lock must still hold.
        await settle(looks: 100) { net.debugAppearances > 0 }

        #expect(token.isHeld, "the net's own appearance released the lock")
        #expect(screen.children.count(where: { $0 is LeavingScreenSafetyNet }) == 1)
        token.release()
    }

    // MARK: - Halting scrolls

    /// A scroll stops where it stands, unless it stands past its edge or
    /// between two pages: those settle home on their own.
    @Test func aScrollRestsOnlyInsideItsRangeAndOnAPage() {
        let list = UIScrollView(frame: CGRect(x: 0, y: 0, width: 300, height: 600))
        list.contentSize = CGSize(width: 300, height: 2000)
        list.contentOffset = CGPoint(x: 0, y: 500)
        #expect(LeavingScreenLock.restsInPlace(list))
        list.contentOffset = CGPoint(x: 0, y: -40)
        #expect(!LeavingScreenLock.restsInPlace(list), "a rubber-banded list would freeze past its top")

        let pager = UIScrollView(frame: CGRect(x: 0, y: 0, width: 300, height: 600))
        pager.isPagingEnabled = true
        pager.contentSize = CGSize(width: 600, height: 600)
        pager.contentOffset = CGPoint(x: 300, y: 0)
        #expect(LeavingScreenLock.restsInPlace(pager))
        pager.contentOffset = CGPoint(x: 120, y: 0)
        #expect(!LeavingScreenLock.restsInPlace(pager), "a pager would freeze between two tabs")
    }
}
