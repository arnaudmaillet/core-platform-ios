import LaunchArguments
import UIKit

/// ONE LOOK, EVERY HOST (#2913, the owner 2026-12-13): the conversation's.
/// The field a glass capsule, the avatar in a glass bubble, the own bubble
/// glass — in a conversation, in the comments sheet, on a post's screens and
/// in the quick composer over a post (`QuickComposer`). #2783's second look
/// (`Material.tray`: a plain field on a dark blurred tray) is gone: three
/// screens read as three different inputs. Over a moving picture the quick
/// composer keeps the glass legible with the media tint and dark keys
/// alone: no veil darkens the page under it (#3040).
///
/// There is no look to choose: a host declares what differs
/// (`ComposerConfiguration`), never how the row is drawn — its GROUND
/// included (`ComposerConfiguration.Ground`): over media the same glass
/// takes a tint, dark in the dark look and light in the light one, so the
/// field reads over a white frame (#2760's measure, `glassTint(for:)`).
extension CommentsInputBar {
    /// The tint's strength over media: the lightest that keeps the draft at
    /// 4.5:1 over a white frame, in both looks, with the placeholder's
    /// stronger ink (`placeholderInk(for:)`) at 3:1 — the tint ALONE, no veil
    /// under the composer since #3040 (it was 0.3 over #2913's 0.40 dim).
    ///
    /// Measured in the simulator, 2026-12-19, `-quick-composer-white-frame`
    /// with `-quick-composer-tint-alpha` (WCAG ratio, draft / placeholder):
    ///
    /// | tint | dark look   | light look  |
    /// |------|-------------|-------------|
    /// | 0    | 1.97 / 1.63 | 20.5 / 8.50 |
    /// | 0.2  | 3.07 / 2.28 | 21.0 / 8.59 |
    /// | 0.3  | 3.95 / 2.76 | 21.0 / 8.59 |
    /// | 0.35 | 4.42 / 3.07 | 21.0 / 8.59 |
    /// | 0.38 | 4.81 / 3.23 | 21.0 / 8.59 |
    /// | 0.4  | 5.10 / 3.39 | 21.0 / 8.59 |
    /// | 0.5  | 6.69 / 4.25 | 21.0 / 8.59 |
    ///
    /// The dark look decides: its glass reads grey over white (184 untinted,
    /// 114 at 0.38), still glass, not an opaque block.
    static let mediaGlassTintAlpha: CGFloat = 0.38

    /// The glass's tint on `ground`: none on a page; over media, black in
    /// the dark look and white in the light one, at `mediaGlassTintAlpha`.
    public static func glassTint(for ground: ComposerConfiguration.Ground) -> UIColor? {
        guard ground == .media else { return nil }
        var alpha = mediaGlassTintAlpha
        #if DEBUG
        // `-quick-composer-tint-alpha <a>`: the measure's candidates.
        if let trial = LaunchArgument.quickComposerTintAlpha.doubleValue() { alpha = CGFloat(trial) }
        #endif
        return UIColor { traits in
            UIColor(white: traits.userInterfaceStyle == .dark ? 0 : 1, alpha: alpha)
        }
    }

    /// The ground changed: the glass is made again with its tint, and the
    /// faces and the placeholder follow.
    func applyGround() {
        field.effect = nil
        avatarBubble.effect = nil
        ownBubbleGlass.effect = nil
        applyFieldGlass()
        applyVoiceHoldFace(replaces: false)
        applyFieldSendFace()
        applyPlaceholder()
    }

    /// The field's and the avatar bubble's glass. Applied once the bar is in
    /// a window, as every glass surface: materialising one in `init`
    /// contacts the render server and stalls headless CI simulators.
    func applyFieldGlass() {
        guard window != nil else { return }
        let tint = Self.glassTint(for: configuration.ground)
        if field.effect == nil {
            // Interactive (#730): the field answers a touch the way the
            // avatar bubble beside it does — the native stretch and lensing.
            let glass = UIGlassEffect()
            glass.isInteractive = true
            glass.tintColor = tint
            field.effect = glass
        }
        if avatarBubble.effect == nil {
            let glass = UIGlassEffect(style: .regular)
            glass.tintColor = tint
            // INTERACTIVE, unlike the caption card's glass: this one is a
            // control, and the system's press response (the lensing dip
            // under a finger) is the affordance that says so.
            glass.isInteractive = true
            avatarBubble.effect = glass
        }
        applyOwnBubbleGlass()
    }

    #if DEBUG
    /// The row's look as drawn, for the test that holds every host to the
    /// one look: the field's and the avatar's glass, a fill under the field
    /// (the tray's), and an appearance the bar forces on itself (the tray's
    /// dark) — a host's appearance is its surface's, never the bar's.
    struct DebugLook: Equatable {
        let fieldIsInteractiveGlass: Bool
        let avatarIsGlass: Bool
        let fieldHasFill: Bool
        let forcesAppearance: Bool
        /// The glass wears its declared ground's tint, and only that.
        let tintIsTheGrounds: Bool
    }

    var debugLook: DebugLook {
        let tint = Self.glassTint(for: configuration.ground)
        let traits = traitCollection
        func wears(_ effect: UIVisualEffect?) -> Bool {
            let drawn = (effect as? UIGlassEffect)?.tintColor?.resolvedColor(with: traits)
            return drawn == tint?.resolvedColor(with: traits)
        }
        return DebugLook(
            fieldIsInteractiveGlass: (field.effect as? UIGlassEffect)?.isInteractive == true,
            avatarIsGlass: avatarBubble.effect is UIGlassEffect,
            fieldHasFill: field.backgroundColor != nil,
            forcesAppearance: overrideUserInterfaceStyle != .unspecified,
            tintIsTheGrounds: wears(field.effect) && wears(avatarBubble.effect)
        )
    }

    /// The one look every host wears, on whatever ground it declares.
    static let debugOneLook = DebugLook(
        fieldIsInteractiveGlass: true, avatarIsGlass: true, fieldHasFill: false, forcesAppearance: false,
        tintIsTheGrounds: true
    )
    #endif
}
