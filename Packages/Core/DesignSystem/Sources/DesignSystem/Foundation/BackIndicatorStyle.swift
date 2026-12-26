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
/// owner's chevron is as tall at 16 pt (the system's 17.33 pt image).
@MainActor
public enum BackIndicatorStyle {
    /// The indicator's size: as tall as the system's.
    public static let configuration = UIImage.SymbolConfiguration(pointSize: 16, weight: .regular)

    /// The owner's chevron, pointing back in `direction` (the app's).
    ///
    /// Centred for the eye in its bubble (#3165), by the chevron's line of
    /// the one table (`OpticalCentre`): 0.8 pt before the middle, so a back
    /// button of UIKit's and one that is a plain item (the feed's) draw it in
    /// the same place, and a push from one to the other moves nothing. It
    /// stood where the system lays its own chevron until then, 2 pt before
    /// the middle.
    ///
    /// ⚠️ THE BUTTON READS THE LEADING INSET ONLY (probed, iOS 27): it centres
    /// the image down the bubble whatever the insets say, moves it across by
    /// `left - right` in points, the same way in both directions, and draws
    /// the symbol at its large scale.
    public static func chevron(
        in direction: UIUserInterfaceLayoutDirection = UIView.userInterfaceLayoutDirection(for: .unspecified)
    ) -> UIImage? {
        guard let image = AppSymbol.chevronLeft.image(configuration) else { return nil }
        let drawn = AppSymbol.chevronLeft.image(configuration.applying(UIImage.SymbolConfiguration(scale: .large)))
        let move = OpticalCentre.offset(for: drawn).horizontal
        var insets = image.alignmentRectInsets
        insets.left += direction == .rightToLeft ? -move : move
        return image.withAlignmentRectInsets(insets).imageFlippedForRightToLeftLayoutDirection()
    }

    /// Call once, before any view is built.
    public static func chevronAppWide() {
        let bar = UINavigationBar.appearance()
        bar.backIndicatorImage = chevron()
        bar.backIndicatorTransitionMaskImage = chevron()
    }

    /// A new bar appearance with the owner's back chevron, to configure as a
    /// bare one would be.
    public static func barAppearance() -> UINavigationBarAppearance {
        let appearance = UINavigationBarAppearance()
        appearance.setBackIndicatorImage(chevron(), transitionMaskImage: chevron())
        return appearance
    }
}
