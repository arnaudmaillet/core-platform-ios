import UIKit

/// The composer's two looks (#2783).
///
/// - **Glass**, every host's: the field a glass capsule, the own bubble a
///   glass circle — the composer stands on a sheet or a bar that gives it a
///   ground.
/// - **Tray**, the quick composer's (`QuickComposer`): it floats over a moving
///   picture, on a dark tray that runs behind the keys. Glass there is a
///   second layer on the keyboard's own material and takes the clip's
///   colour — "Add a comment…" vanished over a light frame (the owner, on
///   the device, 2026-12-07). So: the field a plain rounded rectangle, a
///   slightly lighter fill on the tray (white ~10 %), no border; the own
///   bubble a plain glyph (↑ keeps the brand's colour); dark keys.
///
/// One composer either way: the look is a property of `CommentsInputBar`
/// (#2308's one-composer rule), not a second bar.
extension CommentsInputBar {
    public enum Material: Equatable {
        case glass
        case tray
    }

    /// The field's fill on the tray: light enough to stand off the dark,
    /// blurred tray (the owner, 2026-12-08: at 10 % it vanished).
    static let trayFieldFill = UIColor(white: 1, alpha: 0.16)

    /// The field's and the avatar bubble's ground, and the keys' look, for
    /// `material`. Glass is applied once the bar is in a window, as every
    /// glass surface.
    func applyFieldMaterial() {
        switch material {
        case .glass:
            overrideUserInterfaceStyle = .unspecified
            textView.keyboardAppearance = .default
            field.backgroundColor = nil
            guard window != nil else { return }
            if field.effect == nil {
                // Interactive (#730): the field answers a touch the way the
                // avatar bubble beside it does — the native stretch and lensing.
                let glass = UIGlassEffect()
                glass.isInteractive = true
                field.effect = glass
            }
            if avatarBubble.effect == nil {
                let glass = UIGlassEffect(style: .regular)
                // INTERACTIVE, unlike the caption card's glass: this one is a
                // control, and the system's press response (the lensing dip
                // under a finger) is the affordance that says so.
                glass.isInteractive = true
                avatarBubble.effect = glass
            }
        case .tray:
            // ⚠️ DARK INK ON A DARK TRAY (the owner, 2026-12-08): the
            // placeholder (`.placeholderText`), the resting ☺
            // (`restingTint`, `.secondaryLabel`) and the typed words follow
            // the bar's appearance; the tray is dark whatever the system's,
            // so the bar is too — every one takes its light variant.
            overrideUserInterfaceStyle = .dark
            field.effect = nil
            field.backgroundColor = Self.trayFieldFill
            avatarBubble.effect = nil
            // The tray and the keys one dark block, continuous with the
            // page's black bar (#2748).
            textView.keyboardAppearance = .dark
        }
    }
}
