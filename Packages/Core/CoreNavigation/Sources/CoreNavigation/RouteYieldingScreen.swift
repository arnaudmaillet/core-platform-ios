import UIKit

/// A presented screen that holds no navigation stack and stands over the one a
/// route pushes on: a media post's comments sheet (#3174).
///
/// A profile opened from it — a commenter's face, the post's author's — has
/// nowhere to land on it, and pushed under it would not be seen. The router
/// asks such a screen to leave, then pushes: the viewer lands on the
/// destination, and its way back returns to the post, as the Shop does over a
/// sheet (`StakeShopLink.push(_:over:)`).
@MainActor
public protocol RouteYieldingScreen: UIViewController {
    /// Closes this screen, and calls `route` once what it covered is back as
    /// it was.
    func yield(to route: @escaping @MainActor () -> Void)
}
