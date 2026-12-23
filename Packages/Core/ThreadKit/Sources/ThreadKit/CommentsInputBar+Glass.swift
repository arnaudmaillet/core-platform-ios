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
/// takes a tint, so the field reads over a white frame (#2760's measure,
/// `glassTint(for:)`).
///
/// ⚠️ OVER MEDIA, THE DARK LOOK WHATEVER THE DEVICE'S THEME (#3008, the
/// owner 2026-12-17, an iPhone in Light Mode: light bubbles between a dark
/// photo and dark keys). The ground decides the look (`appearance(for:)`),
/// and the keys and the glass both follow it — the glass is never slaved to
/// the keys: the bubbles show with the keys down too, at rest over the
/// photo. On a page the composer follows the device, as before.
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

    /// The look the composer wears on `ground` (#3008): over media the dark
    /// one, whatever the device's theme — the glass, its words and glyphs,
    /// and the keys; on a page the device's (`.unspecified`).
    public static func appearance(for ground: ComposerConfiguration.Ground) -> UIUserInterfaceStyle {
        ground == .media ? .dark : .unspecified
    }

    /// The keys on `ground`: dark over media, as the glass (`appearance(for:)`).
    static func keyboardAppearance(for ground: ComposerConfiguration.Ground) -> UIKeyboardAppearance {
        ground == .media ? .dark : .default
    }

    /// The glass's tint on `ground`: none on a page; over media, black in
    /// the dark look (the one it wears there, `appearance(for:)`) and white
    /// in the light one, at `mediaGlassTintAlpha`.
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

    /// The ground changed: the look and the keys follow it, the glass is
    /// made again with its tint, and the faces and the placeholder follow.
    func applyGround() {
        overrideUserInterfaceStyle = Self.appearance(for: configuration.ground)
        textView.keyboardAppearance = Self.keyboardAppearance(for: configuration.ground)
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
    /// (the tray's), and the appearance the bar wears — its ground's
    /// (`appearance(for:)`, #3008): dark over media, the device's on a page.
    struct DebugLook: Equatable {
        let fieldIsInteractiveGlass: Bool
        let avatarIsGlass: Bool
        let fieldHasFill: Bool
        let appearance: UIUserInterfaceStyle
        /// The keys wear the same look as the glass.
        let keyboard: UIKeyboardAppearance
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
            appearance: overrideUserInterfaceStyle,
            keyboard: textView.keyboardAppearance,
            tintIsTheGrounds: wears(field.effect) && wears(avatarBubble.effect)
        )
    }

    /// The one look every host wears, on the ground it declares: the dark
    /// one over media, the device's on a page (#3008).
    static func debugOneLook(on ground: ComposerConfiguration.Ground) -> DebugLook {
        DebugLook(
            fieldIsInteractiveGlass: true, avatarIsGlass: true, fieldHasFill: false,
            appearance: appearance(for: ground), keyboard: keyboardAppearance(for: ground), tintIsTheGrounds: true
        )
    }
    #endif
}
