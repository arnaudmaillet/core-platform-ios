import CoreNavigation
import MapsInterface
import Testing
import UIKit
@testable import Maps

/// What a drag does on the Shop's two screens (#2843,
/// `dev/engineering/GESTURES.md` §13): pushed, a rightward one goes back from
/// anywhere a shelf does not keep it (`ShopStorefrontTests` has the shelves').
@MainActor
struct ShopSwipesTests {
    private final class Access: CountryAccess {
        let homeCountry: String? = "FR"
        var currentCountry: String?
        var gems = 40
        var purchasesRestricted = false
        func isUnlocked(_ code: String) -> Bool { code == "FR" }
        func standing(of code: String) -> CountryStanding? { standings().first { $0.code == code } }
        func standings() -> [CountryStanding] {
            ["FR", "ES"].enumerated().map { index, code in
                CountryStanding(code: code, rank: index + 1, likes: 1_000, posts: 10, price: index * 10)
            }
        }
        func unlock(_ code: String) async -> CountryUnlockOutcome { .unlocked(remainingGems: gems) }
    }

    private func screens() -> [(String, UIViewController)] {
        [
            ("storefront", ShopStorefrontViewController(access: Access(), stakePacks: nil)),
            ("countries", CountryShopViewController(access: Access())),
        ]
    }

    /// Whether UIKit's full-surface pop begins from `x`, asked as the shell
    /// asks it: the screen's claims, its table, the stack's back.
    private func pops(_ screen: UIViewController, from x: CGFloat, y: CGFloat = 400) -> Bool {
        let depth = screen.navigationController?.viewControllers.count ?? 0
        let context = NativePopGate.context(isAtRoot: depth <= 1, rootPlace: .tabRoot) { .available(.native) }
        return NativePopGate.contentPopBegins(on: screen, at: CGPoint(x: x, y: y), context: context)
    }

    @Test func aRightwardDragGoesBackFromAnywhere() {
        for (name, shop) in screens() {
            let stack = UINavigationController(rootViewController: UIViewController())
            stack.pushViewController(shop, animated: false)
            shop.loadViewIfNeeded()
            for x in [4, 29, 200, 390] as [CGFloat] { #expect(pops(shop, from: x), "\(name), from \(x)") }
        }
    }
}
