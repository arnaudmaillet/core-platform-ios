import LaunchArguments
import UIKit

/// ONE LOOK, EVERY HOST (#2913, the owner 2026-12-13): the conversation's.
/// The field a glass capsule between two glass bubbles, the leading one and
/// the own bubble (#3160), and while writing one block that holds all three
/// (`CommentsInputBar+Block`) — in a conversation, in the comments sheet, on a post's screens and
/// in the quick composer over a post (`QuickComposer`). #2783's second look
/// (`Material.tray`: a plain field on a dark blurred tray) is gone: three
/// screens read as three different inputs. Over a moving picture the quick
/// composer keeps the glass and dark keys alone: no veil darkens the page
/// under it (#3040).
///
/// There is no look to choose: a host declares what differs
/// (`ComposerConfiguration`), never how the row is drawn — its GROUND
/// included (`ComposerConfiguration.Ground`).
///
/// ⚠️ UIKIT'S OWN GLASS, NEVER TINTED (#3170, the owner 2026-12-25: « la
/// couleur … par défaut, comme celle du chevron »): the field in the bar and
/// everything on the keys are the glass of the screen's back chevron. It wore
/// a black tint of 0.38 over media until then (#2760, #3040), for the draft
/// to keep 4.5:1 over a white frame. Untinted, it measured 1.97:1 there
/// (the simulator, `-quick-composer-white-frame`, 2026-12-19): the owner's
/// choice, over a picture that is rarely white.
///
/// ⚠️ OVER MEDIA, THE DARK LOOK WHATEVER THE DEVICE'S THEME (#3008, the
/// owner 2026-12-17, an iPhone in Light Mode: light bubbles between a dark
/// photo and dark keys). The ground decides the look (`appearance(for:)`),
/// and the keys and the glass both follow it — the glass is never slaved to
/// the keys: the bubbles show with the keys down too, at rest over the
/// photo. On a page the composer follows the device, as before.
extension CommentsInputBar {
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

    /// The ground changed: the look and the keys follow it, the glass is
    /// made again in it, and the faces and the placeholder follow.
    func applyGround() {
        overrideUserInterfaceStyle = Self.appearance(for: configuration.ground)
        textView.keyboardAppearance = Self.keyboardAppearance(for: configuration.ground)
        field.effect = nil
        leadingBubble.effect = nil
        ownBubbleGlass.effect = nil
        applyFieldGlass()
        applyVoiceHoldFace()
        applyPlaceholder()
    }

    /// The field's and the leading bubble's glass. Applied once the bar is in
    /// a window, as every glass surface: materialising one in `init`
    /// contacts the render server and stalls headless CI simulators.
    func applyFieldGlass() {
        guard window != nil else { return }
        if field.effect == nil { field.effect = fieldGlass() }
        // Docked in the bar's capsule, the field stands alone (#3170).
        if docking.shown.contains(.leading), !writesInBlock, leadingBubble.effect == nil {
            let glass = UIGlassEffect(style: .regular)
            // INTERACTIVE, unlike the caption card's glass: this one is a
            // control, and the system's press response (the lensing dip
            // under a finger) is the affordance that says so.
            glass.isInteractive = true
            leadingBubble.effect = glass
        }
        applyOwnBubbleGlass()
    }

    /// Interactive (#730): the field answers a touch the way the leading
    /// bubble beside it does — the native stretch and lensing. The same in the
    /// bar's capsule, whose own glass is UIKit's too (#3170).
    func fieldGlass() -> UIGlassEffect {
        let glass = UIGlassEffect()
        glass.isInteractive = true
        return glass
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
        /// The glass is UIKit's own (#3170).
        let isUntinted: Bool
    }

    var debugLook: DebugLook {
        DebugLook(
            fieldIsInteractiveGlass: (field.effect as? UIGlassEffect)?.isInteractive == true,
            avatarIsGlass: leadingBubble.effect is UIGlassEffect,
            fieldHasFill: field.backgroundColor != nil,
            appearance: overrideUserInterfaceStyle,
            keyboard: textView.keyboardAppearance,
            isUntinted: [field, leadingBubble].allSatisfy { ($0.effect as? UIGlassEffect)?.tintColor == nil }
        )
    }

    /// The one look every host wears, on the ground it declares: the dark
    /// one over media, the device's on a page (#3008).
    static func debugOneLook(on ground: ComposerConfiguration.Ground) -> DebugLook {
        DebugLook(
            fieldIsInteractiveGlass: true, avatarIsGlass: true, fieldHasFill: false,
            appearance: appearance(for: ground), keyboard: keyboardAppearance(for: ground), isUntinted: true
        )
    }

    /// The same, written in: one glass, no bubble of its own beside it (#3160).
    static func debugBlockLook(on ground: ComposerConfiguration.Ground) -> DebugLook {
        DebugLook(
            fieldIsInteractiveGlass: true, avatarIsGlass: false, fieldHasFill: false,
            appearance: appearance(for: ground), keyboard: keyboardAppearance(for: ground), isUntinted: true
        )
    }
    #endif
}
