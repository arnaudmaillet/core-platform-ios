import UIKit

/// The navigation bar's back button draws the owner's chevron,
/// `core.chevron.left` (#2693), not the system's `chevron.backward`.
///
/// It stays UIKit's button: its hit area, the swipe back, the long-press
/// history menu and the iOS 26 glass are native. Only its indicator image
/// changes, set in two places that between them reach every bar:
/// - **`chevronAppWide()`**, at launch (`SceneDelegate`, beside
///   `SearchFieldStyle.magnifierAppWide()`): the bars' appearance default,
///   for every bar whose screen sets no appearance of its own;
/// - **`barAppearance()`**, the one way to make a bar appearance. A screen
///   that sets its own (`navigationItem.standardAppearance`) replaces the
///   bar's indicator with whatever that appearance holds, and a bare
///   `UINavigationBarAppearance()` holds the system's chevron. Configuring
///   it afterwards (`configureWithTransparentBackground()` and the others)
///   keeps the indicator, and so does a copy. `IconFamilyGuardTests` keeps
///   bare ones out of the app.
///
/// The size: the system draws its indicator at the body size, regular. The
/// owner's chevron is as tall at 16 pt (the system's 17.33 pt image), and
/// sits on the same centre, so nothing beside it moves.
public enum BackIndicatorStyle {
    /// The indicator's size: as tall as the system's.
    public static let configuration = UIImage.SymbolConfiguration(pointSize: 16, weight: .regular)

    /// The owner's chevron sits 2 pt further in from its image's leading
    /// edge than the system's does (the set's 4-unit side margin around a
    /// narrower chevron). Its alignment rect moves by this much, in image
    /// points, so the button lays its ink where it lays the system's (within
    /// 0.5 pt, `BackIndicatorStyleTests`; the button scales the image, so an
    /// image point moves the ink about 1.1 pt).
    static let leadingShift: CGFloat = 1.8

    /// The owner's chevron, pointing back in either layout direction.
    public static var chevron: UIImage? {
        guard let image = AppSymbol.chevronLeft.image(configuration) else { return nil }
        var insets = image.alignmentRectInsets
        insets.left -= leadingShift
        return image.withAlignmentRectInsets(insets).imageFlippedForRightToLeftLayoutDirection()
    }

    /// Call once, before any view is built.
    public static func chevronAppWide() {
        let bar = UINavigationBar.appearance()
        bar.backIndicatorImage = chevron
        bar.backIndicatorTransitionMaskImage = chevron
    }

    /// A new bar appearance with the owner's back chevron, to configure as a
    /// bare one would be.
    public static func barAppearance() -> UINavigationBarAppearance {
        let appearance = UINavigationBarAppearance()
        appearance.setBackIndicatorImage(chevron, transitionMaskImage: chevron)
        return appearance
    }
}
