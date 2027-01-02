import CoreNavigation
import DesignSystem
import Testing
import Transitions
import UIKit
@testable import Upload

/// The upload flow's swipes (#2843, `dev/engineering/GESTURES.md` §15): one
/// back policy, as every stack. Whether a screen pops is proven by a real
/// drag; these fix what the gates are told.
@MainActor
struct UploadNavigationControllerTests {
    private func shown(_ root: UIViewController) -> UploadNavigationController {
        let stack = UploadNavigationController(rootViewController: root)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = stack
        window.isHidden = false
        window.layoutIfNeeded()
        stack.viewDidAppear(false)
        return stack
    }

    @Test func theStackAdoptsTheAppsBackPolicy() {
        let stack = shown(UIViewController())
        #expect(stack.interactivePopGestureRecognizer?.delegate is NativePopGestureEnabler)
    }

    private func pops(_ screen: UIViewController, in stack: UINavigationController, at point: CGPoint) -> Bool {
        let context = NativePopGate.context(isAtRoot: stack.viewControllers.count <= 1, rootPlace: .presented) {
            .available(.native)
        }
        return NativePopGate.contentPopBegins(on: screen, at: point, context: context)
    }

    @Test func aStepGoesBackFromItsMiddleAndTheRootNowhere() {
        let root = UIViewController(), step = UIViewController()
        let stack = shown(root), middle = CGPoint(x: 200, y: 400)
        #expect(!pops(root, in: stack, at: middle))
        stack.pushViewController(step, animated: false)
        #expect(pops(step, in: stack, at: middle))
    }
}
