import CoreNavigation
import CoreStorage
import Foundation
import Testing
import Transitions
import UIKit
@testable import Wallet

/// What a drag does in the wallet's sheet (#2843,
/// `dev/engineering/GESTURES.md` §14): nothing sideways at its root, back on
/// the screens pushed inside it.
@MainActor
struct WalletSwipesTests {
    private func wallet() -> WalletStore {
        let defaults = UserDefaults(suiteName: "wallet-swipes-\(UUID().uuidString)")!
        return WalletStore(defaults: defaults, scope: StorageScope(), launchArguments: [])
    }

    private func pushedScreens() -> [(String, UIViewController)] {
        [
            ("activity", WalletHistoryViewController(wallet: wallet())),
            ("how it works", WalletHowItWorksViewController()),
        ]
    }

    private func pops(_ screen: UIViewController, in stack: UINavigationController) -> Bool {
        let context = NativePopGate.context(isAtRoot: stack.viewControllers.count <= 1, rootPlace: .presented) {
            .available(.native)
        }
        return NativePopGate.contentPopBegins(on: screen, at: CGPoint(x: 200, y: 400), context: context)
    }

    /// The sheet's stack takes the app's one back policy (the owner's decision
    /// 3), once it is on screen.
    @Test func theSheetsStackAdoptsTheBackPolicy() {
        let root = WalletSheetViewController(wallet: wallet(), owner: { .unscoped })
        let stack = root.wrappedInSheet()
        stack.loadViewIfNeeded()
        root.viewDidAppear(false)
        #expect(stack.interactivePopGestureRecognizer?.delegate is NativePopGestureEnabler)
    }

    @Test func theSheetsRootGoesNowhereAndAPushedScreenGoesBack() {
        let root = WalletSheetViewController(wallet: wallet(), owner: { .unscoped })
        let stack = root.wrappedInSheet()
        #expect(!pops(root, in: stack))
        for (name, screen) in pushedScreens() {
            stack.pushViewController(screen, animated: false)
            #expect(pops(screen, in: stack), "\(name)")
            stack.popToRootViewController(animated: false)
        }
    }
}
