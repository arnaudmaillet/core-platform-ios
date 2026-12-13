import LaunchArguments
import UIKit

/// What a screen stands on (#2901, the owner 2026-12-13): words and
/// controls, or a picture. Beside `ScreenLeaving`, not inside it: how a
/// screen is left and what it stands on are two subjects.
public enum ScreenGround: Sendable, Equatable {
    /// Words, lists, forms, controls: the tabs' roots and what they push,
    /// the reader's text page. In Dark Mode, with `-dark-elevated-ground`,
    /// the elevated greys (ground #1C1C1E, its surfaces #2C2C2E).
    case content
    /// A picture full screen: the reader's media page, the gallery, the
    /// camera, the map. Pure black in Dark Mode, always.
    case media
}

/// A screen stating what it stands on (#2901): every pushed screen, tab root
/// and full-screen presented screen declares one, and
/// `ScreenGroundGuardTests` (RepoGuards) lists the screens that do not. A
/// sheet declares none: it wears `Surface.sheet(_:)`.
///
/// ⚠️ A SCREEN NEVER SETS ITS INTERFACE LEVEL ITSELF. The place that brings it
/// on applies the ground (`ScreenGroundRule.dress(_:)`): the stack it joins
/// (`ChevronBackNavigationController.screenJoins`, the upload flow's stack),
/// or the window it is the root of. A media screen someone forgets turns
/// grey there and nowhere else, and the guard names it.
@MainActor
public protocol GroundedScreen: UIViewController {
    /// What this screen stands on.
    var ground: ScreenGround { get }
}

/// How a ground becomes an interface level (#2901): the one rule every
/// screen's ground and the dark reader's pages go through, so a content
/// screen and the reader's text page resolve the same grey by construction.
///
/// It sets the system's own level, never a picked colour: the ground, its
/// cards, hairlines and every semantic colour move up one step together, as
/// a sheet's do. In Light Mode the system's level-dependent colours are the
/// same at both levels (`ScreenGroundTests`), so nothing changes there.
public struct ScreenGroundRule: Sendable, Equatable {
    /// Whether content stands on the elevated level. Off, no screen's level
    /// is touched: the app as before #2901.
    public var elevatesContent: Bool

    public init(elevatesContent: Bool) {
        self.elevatesContent = elevatesContent
    }

    /// The rule the flags ask for: `-dark-elevated-ground`, read once at
    /// launch.
    public static let current = ScreenGroundRule(elevatesContent: DebugFlags.isOn("-dark-elevated-ground"))

    /// The level `ground` puts its screen on, or nil to leave the level to
    /// the system (the screen inherits it, as before #2901).
    ///
    /// Media is pinned to the base level when the rule is on, so a media
    /// screen inside an elevated one (a page of the reader, a cover) stays
    /// pure black whatever it inherits.
    public func level(for ground: ScreenGround) -> UIUserInterfaceLevel? {
        guard elevatesContent else { return nil }
        switch ground {
        case .content: return .elevated
        case .media: return .base
        }
    }

    /// Puts `screen` on its declared ground's level. A screen that declares
    /// none (a sheet's, a container) is left as it is.
    @MainActor
    public func dress(_ screen: UIViewController) {
        guard let ground = (screen as? any GroundedScreen)?.ground else { return }
        set(ground, in: &screen.traitOverrides)
    }

    /// Puts `view` on `ground`'s level: a page inside one screen whose pages
    /// stand on different grounds (the reader's).
    @MainActor
    public func dress(_ view: UIView, as ground: ScreenGround) {
        set(ground, in: &view.traitOverrides)
    }

    /// The level, and the ground itself (`ScreenGroundTrait`) so a sheet can
    /// tell it stands on no declared screen. Off, both are taken back.
    @MainActor
    private func set(_ ground: ScreenGround, in overrides: inout UITraitOverrides) {
        if let level = level(for: ground) {
            overrides.userInterfaceLevel = level
            overrides[ScreenGroundTrait.self] = ground
            return
        }
        if overrides.contains(UITraitUserInterfaceLevel.self) { overrides.remove(UITraitUserInterfaceLevel.self) }
        if overrides.contains(ScreenGroundTrait.self) { overrides.remove(ScreenGroundTrait.self) }
    }

    /// `color` as it resolves on `ground` in `traits`: for what is drawn
    /// outside the screen's own subtree — a flight's stand-in in the window,
    /// a floor behind the pages — and must match the ground it stands for.
    public func resolved(_ color: UIColor, on ground: ScreenGround, in traits: UITraitCollection) -> UIColor {
        guard let level = level(for: ground) else { return color.resolvedColor(with: traits) }
        return color.resolvedColor(with: traits.modifyingTraits { $0.userInterfaceLevel = level })
    }

    /// `color` on `ground`, as a colour that follows its context: what a
    /// floor behind a screen's pages paints, so it matches the page standing
    /// on it. `color` itself while the rule leaves the level alone.
    public func color(_ color: UIColor, on ground: ScreenGround) -> UIColor {
        guard level(for: ground) != nil else { return color }
        return UIColor { traits in self.resolved(color, on: ground, in: traits) }
    }

    /// A sheet's ground (#2901): ONE STEP ABOVE THE PAGE IT OPENS OVER.
    ///
    /// UIKit raises a sheet to the elevated level, so on an elevated page a
    /// sheet painted in the page's colours wears the page's own grey and
    /// stops standing out. With the rule on, in Dark Mode, a sheet takes the
    /// next grey — the elevated `secondarySystemBackground`, #2C2C2E —
    /// whatever ground it painted before.
    ///
    /// A sheet is told by its traits: no declared ground
    /// (`ScreenGroundTrait`), since no stack dressed it — whatever level
    /// UIKit gives it at the detent it rests on (elevated at the top, base
    /// below). So a screen that is a sheet in one flow and a page in another
    /// (the media picker) is raised only as the sheet. Anywhere else — Light
    /// Mode, a page, the rule off — `standing`, as it always resolved.
    public func sheet(_ standing: UIColor) -> UIColor {
        raised(standing, to: .secondarySystemBackground) { $0 == nil }
    }

    /// A surface ON a sheet — a card, a well: one step above the sheet's
    /// ground, the elevated `tertiarySystemBackground` (#3A3A3C), so a card
    /// keeps its step over a raised sheet. `standing` anywhere else.
    public func sheetSurface(_ standing: UIColor) -> UIColor {
        raised(standing, to: .tertiarySystemBackground) { $0 == nil }
    }

    /// `standing`, or `raised` on every dark ground the rule lifts off black
    /// — a content screen, a sheet — and never on media: for a tone tuned one
    /// step above black that would vanish on a card of the grey (the
    /// skeleton's bone, `systemGray5`, is the elevated card's own #2C2C2E).
    public func offBlack(_ standing: UIColor, raisedTo raised: UIColor) -> UIColor {
        self.raised(standing, to: raised) { $0 != .media }
    }

    /// `raised`, at the elevated level, in Dark Mode where `applies` accepts
    /// the declared ground; `standing` everywhere else.
    private func raised(
        _ standing: UIColor, to raised: UIColor, where applies: @escaping @Sendable (ScreenGround?) -> Bool
    ) -> UIColor {
        guard elevatesContent else { return standing }
        return UIColor { traits in
            guard traits.userInterfaceStyle == .dark, applies(traits[ScreenGroundTrait.self])
            else { return standing.resolvedColor(with: traits) }
            return raised.resolvedColor(with: traits.modifyingTraits { $0.userInterfaceLevel = .elevated })
        }
    }
}

/// The ground the screen around a view declared (#2901), as its stack set it:
/// nil outside every dressed screen — in a sheet, or with the rule off. What
/// `ScreenGroundRule.sheet(_:)` reads to tell a sheet from an elevated page,
/// whose level is the same.
public struct ScreenGroundTrait: UITraitDefinition {
    public static let defaultValue: ScreenGround? = nil
    public static let affectsColorAppearance = true
}

public extension Surface {
    /// A sheet's or a menu's ground: `standing`, one step above the page with
    /// `-dark-elevated-ground` in Dark Mode (`ScreenGroundRule.sheet(_:)`).
    /// Every sheet that paints a ground paints this one.
    static func sheet(_ standing: UIColor) -> UIColor {
        ScreenGroundRule.current.sheet(standing)
    }
}

public extension UICollectionViewListCell {
    /// A list row on a sheet: no ground of its own at rest, so the sheet's
    /// (`Surface.sheet`) shows under it — a plain list's row paints the page's
    /// `systemBackground`, a step under a raised sheet. Pressed or selected,
    /// the system's own highlight, as before.
    func showsSheetGround() {
        configurationUpdateHandler = { cell, state in
            var background = UIBackgroundConfiguration.listCell().updated(for: state)
            if !state.isHighlighted, !state.isSelected { background.backgroundColor = .clear }
            cell.backgroundConfiguration = background
        }
    }
}
