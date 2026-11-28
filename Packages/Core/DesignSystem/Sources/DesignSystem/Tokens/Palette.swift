import UIKit

/// THE BRAND PALETTE (#1124, accent chosen in #1169): the app's colours as
/// roles, never as hex at a call site — nor here: every role derives from
/// `BrandTheme.current` (#2062), the one place the brand's raw colours live.
/// Changing the theme is writing a new `BrandTheme`; the roles keep their
/// names and their meaning.
///
/// ```
///   role                light      dark       IC light   IC dark    (contrast, WCAG 2.x)
///   tint                FF4A8D     FF4A8D     C4084E     FF5795     3.17 white · 2.84 F2F2F7 · 6.62 black · IC 6.01 · 7.05
///   brandText           E80E5F     FF4A8D     C4084E     FF5795     4.51 white · 6.62 black · IC 6.01 · 7.05
///   primaryFill         FF4A8D     FF4A8D     C4084E     C4084E     white label 3.17 · IC 6.01
///   onPrimary           FFFFFF     FFFFFF
///   primaryFillPressed  D63772     D63772     B20444     D63772     white label 4.52 · IC 7.01 · 4.52
///   primaryContainer    FFE3ED     3D091C     (text B20444 / FF80AF: 5.83 · 7.14)
///   counter             FF4A8D     FF4A8D     C4084E     C4084E     white count 3.17 · IC 6.01
///   likes               FF4A8D     FF4A8D     C4084E     FF5795
///   entityInk           5E5E66     AEAEB4     48484F     C8C8CD
///   gem                 F5C000     FFE600     A87C00     FFE600
///   gemText             8A6400     FFE600     7A5800     FFE600
///   gemGround           FFE600     FFE600     (a wash, at the bubble's alpha)
///   saveGold            FFC53D     FFC53D     (one gold, #1190)
///   loaderPillColors    FF4A8D · FF80AF · FFA3C5   (IC: the tint's IC value on all three)
///   brandGradient       7235FF 0 · 00E5F5 1   (IC: 7235FF · 009BA7, 3.01 on F2F2F7)
///   storyRingGradient   the signature, with its IC stops
///   (theme.accent       009BA7     00E5F5     00838C     00E5F5     3.01 F2F2F7 · 13.53 black; no role but the badge's glyph)
///   friendsBadgeDisc    48484A     3A3A3C     3A3A3C     3A3A3C     cyan glyph 5.88 · 7.31 · IC 7.31 · 7.31 (#2440, #2476)
///   friendsBadgeGlyph   00E5F5     00E5F5     (the cyan as an ink, its one use, #2440)
/// ```
///
/// The rules the owner settled (#1124, #1169, #1178, #1190; #2062 on
/// 2026-11-02; #2282 on 2026-11-11; #2592 on 2026-11-28):
/// - **The primary is `FF4A8D`, almost everywhere** (#2592), the same in
///   both appearances — 3.17:1 on white, 6.62:1 on black: past a glyph's
///   3:1 on white and on black, and a filled button's semibold white label
///   at 3.17 (the owner's choice 1: the exact colour, a 3:1 floor). On the
///   light grouped grey (`F2F2F7`) a glyph reads 2.84:1, under 3:1: the
///   owner keeps it (choice 3), glyphs sit mostly on white or on media.
///   Text in it wears `brandText`, deeper in the light (`E80E5F`, 4.51:1).
///   Increased Contrast deepens both in the light (`C4084E`, 6.0:1) and
///   lifts them in the dark (`FF5795`, 7.05:1). It replaced #2282's coral
///   (history: `FF1358`), and #2062's raspberry before it.
/// - **The UI is NEUTRAL** (#1169): neutrals stay the system's (labels,
///   backgrounds, fills, `Surface`), and so do the selected tab, secondary
///   buttons, chips, the segmented selection and in-text mentions (#1168).
/// - **The primary marks what matters**: a screen's one primary action, the
///   system controls (the app's tint — `AccentColor`, the window's
///   `tintColor` — so the cursor and selection follow without per-site
///   code; switches through one appearance rule, `SwitchStyle`, #2435), the
///   hearts and every unread mark (`counter`). The
///   system red is for errors and destruction only.
/// - **Every pill and badge is the solid primary** (the owner, 2026-11-02):
///   never a gradient, under a white count.
/// - **A filled button wears white** (`onPrimary`) in both appearances.
/// - **The cyan is the brand's second colour, not a UI colour** (#2282
///   § 3; the cyan `00E5F5` since #2592, the mint before): the signature's
///   end. The theme holds it (`accent`, with a deep cyan for light grounds)
///   and one role reads it: the Friends badge's glyph on its dark grey disc
///   (`friendsBadgeGlyph`, #2440), a passive mark, never a control or
///   text. The icon and the launch picture still wear #2282's mint until
///   the logo issue. The violet appears only inside the signature gradient
///   (#2071: the gems wear the crown's yellow — `gem`, `gemText`,
///   `gemGround`). Links, mentions and hashtags are a neutral grey
///   (`entityInk`).
/// - **Dark mode is not an inversion.** Every role has an Increased
///   Contrast value where its contrast is close to the line.
/// - **The signature gradient is kept to a few places** (`brandGradient`,
///   violet `7235FF` → cyan `00E5F5`, through a clear blue `398DFA`): the
///   unseen-story ring (`storyRingGradient`, #2089). The loader left it
///   (#2340): its pills wear the primary in three steps (`loaderPillColors`).
///   White text never sits over its cyan half (1.55:1), so no button wears
///   it.
public enum Palette {
    // MARK: - Primary: FF4A8D

    /// Interactive glyphs, text buttons, switches, selection: the app's tint.
    /// ⚠️ A switch does not take it from the window's `tintColor`: its on
    /// track reads `onTintColor` only, which `SwitchStyle.tintAppWide()` sets
    /// to this at launch (#2435).
    /// The same `FF4A8D` in both appearances (3.17:1 on white, 6.62:1 on
    /// black, past a glyph's 3:1; 2.84:1 on the light grouped grey, the
    /// owner's choice, #2592); Increased Contrast takes it past 6:1 on
    /// either.
    public static let tint = dynamic(theme.primary)

    /// Text that carries the primary (#2282): the primary's text shade,
    /// deeper in the light (`E80E5F`, 4.51:1 on white), the primary itself
    /// in the dark (6.62:1 on black). Mentions and hashtags do NOT wear it
    /// (#1168).
    public static let brandText = dynamic(theme.primaryText)

    /// A prominent filled button's ground, an active chip.
    public static let primaryFill = dynamic(theme.primaryFill)

    /// The label on `primaryFill`: white in both appearances (3.17:1, a
    /// semibold label at the button's size, the owner's 3:1 floor, #2592;
    /// 6.01:1 on the Increased Contrast fill).
    public static let onPrimary = dynamic(theme.onPrimary)

    /// `primaryFill` pressed or highlighted.
    public static let primaryFillPressed = dynamic(theme.primaryPressed)

    /// A PROMINENT GLASS button's tint (the wallet's Claim, a country's
    /// Unlock): the primary in both appearances. ⚠️ The glass
    /// draws its label white and vibrant whatever ink is asked for.
    public static let prominentGlassTint = dynamic(theme.primarySolid)

    /// A soft selected background, an info banner, a "New" badge.
    public static let primaryContainer = dynamic(theme.primaryContainer)

    /// The prominent button's fill: the solid primary in both appearances,
    /// under white words (#1178; solid since the owner's 2026-10-23 "no
    /// more white gradient, plain colours").
    public static let prominentFill = dynamic(theme.primarySolid)

    /// Text on `primaryContainer`.
    public static let onPrimaryContainer = dynamic(theme.onPrimaryContainer)

    /// Every unread mark, pill and badge — the tab bar's badges, the Messages
    /// selector's, the bell's dot, the inbox's unread pills, the profile
    /// switcher's counts (#2062: solid, never a gradient): the primary, the
    /// same in both appearances, under a white count (3.17:1, a bold count;
    /// 6.01:1 with Increased Contrast). The `.red` rule compares the system red.
    public static var counter: UIColor {
        switch rules.counters {
        case .accent: counterMark
        case .red: .systemRed
        }
    }

    /// The solid unread mark's colour.
    static let counterMark = dynamic(theme.counter)

    /// `@mentions`, `#hashtags` and links in text on a plain surface (#1174;
    /// a grey with no cast since #2062): set apart from the words by the
    /// semibold, never the accent, never the system blue. 6.4:1 on white,
    /// 5.8:1 on the grouped grey; 7.7:1 on the dark card.
    public static let entityInk = dynamic(theme.entityInk)

    // MARK: - Rules (#1169)

    /// How far the accent reaches (#1169, decided 2026-10-14: the UI is
    /// neutral). The defaults are the decision; the DEBUG flags still
    /// compare the two undecided ones on the device.
    public struct Rules: Equatable, Sendable {
        public enum Counters: String, Sendable { case accent, red }
        public enum Ring: String, Sendable { case accent, gradient }

        /// The selected tab in the label's colour, not the accent.
        public var selectedTabIsNeutral = true
        /// The solid unread marks: the primary (decided, #2062), or the
        /// system red to compare.
        public var counters = Counters.accent
        /// The unseen-story ring: the signature gradient, violet → cyan
        /// (decided 2026-10-14; the signature itself since #2282), or the
        /// solid accent to compare.
        public var storyRing = Ring.gradient

        public init() {}
    }

    /// The rules the app runs. ⚠️ Written once at launch (`configure`)
    /// before any UI exists; tests read `resolve`, never this.
    nonisolated(unsafe) public static var rules = Rules()

    /// The rule flags a DEBUG launch asks for: `-theme-tab accent|neutral`,
    /// `-theme-counters accent|red`, `-theme-rings accent|gradient`.
    public static func configure(arguments: [String]) {
        rules = resolve(arguments: arguments)
    }

    /// What `configure` would set, without setting it — what a test reads.
    public static func resolve(arguments: [String]) -> Rules {
        func value(_ flag: String) -> String? {
            guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
            return arguments[index + 1]
        }
        var configured = Rules()
        if let tab = value("-theme-tab") { configured.selectedTabIsNeutral = tab != "accent" }
        if let counters = value("-theme-counters").flatMap(Rules.Counters.init(rawValue:)) {
            configured.counters = counters
        }
        if let ring = value("-theme-rings").flatMap(Rules.Ring.init(rawValue:)) { configured.storyRing = ring }
        return configured
    }

    // MARK: - The loader (#1329)

    /// The loader's pills, left to right (#2340, the owner 2026-11-12): one
    /// colour each, the primary and then two lighter steps of its hue
    /// (`BrandTheme.loaderSteps`), so a pill growing in the wave keeps its
    /// colour. Opaque, the same in both appearances; with Increased Contrast
    /// all three are the primary's IC value (`C4084E` in the light, `FF5795`
    /// in the dark). It replaced the signature masked by the pills (#2147,
    /// #2282): the signature stays for the story ring only.
    public static let loaderPillColors: [UIColor] = theme.loaderSteps.map {
        dynamic(light: $0, dark: $0, lightIC: theme.primary.lightIC, darkIC: theme.primary.darkIC)
    }

    /// Each pill's lead — its pale wake (#1795): its pill's colour, at this
    /// opacity.
    public static let loaderLeadOpacity: Float = 0.45

    // MARK: - Economy

    /// The saved star (#1128): gold, the 收藏 convention — ONE gold, the
    /// full-screen post's, in both appearances and over media (#1188, #1190:
    /// the owner's reference). Read through `SaveStar`, never directly.
    public static let saveGold = rgb(theme.saveGold)

    /// The same gold — kept as a name for the media surfaces that said so.
    public static var saveGoldOnMedia: UIColor { saveGold }

    /// The Points heart's gradient stops (#1124, decision 7), bottom-left to
    /// top-right: yellow → orange → pink. In the light the yellow start is
    /// the deeper tangerine instead — yellow is 1.51:1 on white, under the
    /// 3:1 a meaningful glyph needs, and it keeps yellow and gold for the
    /// saved star alone. Drawn by the custom heart (#1128), as a mask over a
    /// gradient layer: SF Symbols do not draw a three-stop gradient.
    public static func likesGradient(for traits: UITraitCollection) -> [UIColor] {
        // ⚠️ SOLID: the primary (#1178, the owner 2026-10-15, after a
        // gradient pass). Two equal stops, so the heart's mask and layer —
        // built for a gradient — are untouched. The likes' own role.
        let ink = likesPink.resolvedColor(with: traits)
        return [ink, ink]
    }

    /// The likes' colour: the heart, the likes glyph and coin.
    public static let likesPink = dynamic(theme.likes)

    /// The gems' glyph, the crown (`GemSymbol.tint`, #2071): a bright gold on
    /// light grounds, the owner's pick (2026-11-03) over a deep gold that
    /// read khaki. It is 1.69:1 on white, under a glyph's 3:1, because the
    /// crown always stands beside its amount in `gemText`; Increased
    /// Contrast brings 3:1 back (3.79:1). The brand's yellow on dark
    /// grounds, 13.4:1.
    public static let gem = dynamic(theme.gem)

    /// The gems as TEXT (`GemSymbol.textColor`): a price, a balance, "+N
    /// gems", in the bright gold's hue. 5.38:1 on white, 4.82:1 on the
    /// grouped grey; the yellow in the dark.
    public static let gemText = dynamic(theme.gemText)

    /// The gems' wash (`GemSymbol.ground`): the yellow, at a price bubble's
    /// or a claim's alpha, under `gemText`.
    public static let gemGround = dynamic(theme.gemGround)

    /// THE SIGNATURE GRADIENT (#2282; its end the cyan since #2592): violet
    /// `7235FF` → cyan `00E5F5`, through a clear blue (`398DFA`),
    /// bottom-left to top-right, interpolated in sRGB. The story ring wears
    /// it (the loader left it, #2340). ⚠️ White text never sits over its
    /// cyan half (1.55:1); it holds on the violet end (5.72:1). The violet
    /// is never a UI colour on its own.
    public static let brandGradient: [UIColor] = theme.signatureGradient.map(rgb)
    /// Where each of `brandGradient`'s stops sits. Computed: `NSNumber` is
    /// not `Sendable`, so it cannot be a stored static.
    public static var brandGradientLocations: [NSNumber] { theme.signatureLocations.map { NSNumber(value: $0) } }

    /// The unseen-story ring's gradient (#2089): the signature itself since
    /// #2282, along its diagonal (`brandGradientStart` → `brandGradientEnd`),
    /// the same in both appearances. With Increased Contrast, its cyan end
    /// deepens to 3:1 on the light page (`signatureContrastStops`): each
    /// stop resolves per contrast setting.
    public static let storyRingGradient: [UIColor] = zip(theme.signatureGradient, theme.signatureContrastStops)
        .map { stop, contrastStop in dynamic(light: stop, dark: stop, lightIC: contrastStop, darkIC: contrastStop) }
    /// Where each of `storyRingGradient`'s stops sits: the signature's.
    public static var storyRingGradientLocations: [NSNumber] { brandGradientLocations }

    /// Where `brandGradient` (and the story ring's) runs, in a layer's unit
    /// space.
    public static let brandGradientStart = CGPoint(x: 0, y: 1)
    public static let brandGradientEnd = CGPoint(x: 1, y: 0)

    // MARK: - The Friends badge (#2440)

    /// The Friends badge's disc (the owner, 2026-11-17, #2476): a dark grey,
    /// `48484A`, in the light, reading as grey and well apart from the
    /// Following badge's light grey; `3A3A3C` in the dark, a step lighter
    /// than the black page so the disc keeps its outline there and over dark
    /// photos. Increased Contrast takes the light one step darker
    /// (`3A3A3C`) and leaves the dark alone.
    public static let friendsBadgeDisc = dynamic(BrandNeutrals.friendsBadgeDisc)
    /// The Friends badge's glyph: the cyan itself, `00E5F5`, in both
    /// appearances (5.88:1 on the `48484A` disc, 7.31:1 on `3A3A3C`, #2592).
    /// ⚠️ The cyan's one use as an ink (#2282 § 3 keeps it off the UI): a
    /// passive mark on its own dark disc, never a control, a text or a
    /// ground. It reads the theme's cyan (`accent`'s dark value).
    public static let friendsBadgeGlyph = dynamic(light: theme.accent.dark, dark: theme.accent.dark)

    // MARK: - Avatar frames (#943)

    /// The avatar frames' rings, swept around the face from twelve o'clock
    /// (`AvatarFrame`) — the economy's cosmetics, not the theme: a frame is
    /// the same object for everyone who sees it (`BrandCosmetics`). v1 art,
    /// drawn in code (no designer yet), to tune on device.
    public static let frameGold: [UIColor] = BrandCosmetics.frameGold.map(rgb)
    public static let frameNeon: [UIColor] = BrandCosmetics.frameNeon.map(rgb)
    public static let frameNeonGlow = rgb(BrandCosmetics.frameNeonGlow)
    public static let frameAurora: [UIColor] = BrandCosmetics.frameAurora.map(rgb)

    // MARK: - Building

    /// The theme every role derives from.
    static var theme: BrandTheme { BrandTheme.current }

    /// One role's shade as an appearance- and contrast-dynamic colour.
    static func dynamic(_ shade: BrandTheme.Shade) -> UIColor {
        dynamic(light: shade.light, dark: shade.dark, lightIC: shade.lightIC, darkIC: shade.darkIC)
    }

    /// A colour from its sRGB hex.
    static func rgb(_ hex: UInt32) -> UIColor {
        UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }

    /// A role that resolves per appearance and contrast setting; without an
    /// Increased Contrast value it keeps its ordinary one.
    static func dynamic(light: UInt32, dark: UInt32, lightIC: UInt32? = nil, darkIC: UInt32? = nil) -> UIColor {
        let colours = (
            light: rgb(light), dark: rgb(dark),
            lightIC: rgb(lightIC ?? light), darkIC: rgb(darkIC ?? dark)
        )
        return UIColor { traits in
            let isDark = traits.userInterfaceStyle == .dark
            let isHigh = traits.accessibilityContrast == .high
            switch (isDark, isHigh) {
            case (false, false): return colours.light
            case (true, false): return colours.dark
            case (false, true): return colours.lightIC
            case (true, true): return colours.darkIC
            }
        }
    }
}

/// HOW A WARNING IS DRAWN (#1124, the owner's call 2026-10-14): a yellow
/// glyph, and the words in a neutral ink.
///
/// Orange is the brand's tint, so a warning in orange reads as a button; and
/// `systemYellow` as text is about 1.5:1 on white, unreadable. So the colour
/// rides the GLYPH alone — the triangle says "warning" by its shape too — and
/// the text stays the row's own secondary ink.
public enum Warning {
    /// A warning glyph's colour.
    public static let glyphTint: UIColor = .systemYellow
    /// A warning's words.
    public static let textColor: UIColor = .secondaryLabel
    /// The glyph a warning wears beside its words.
    public static let symbol = "exclamationmark.triangle.fill"

    /// `text` led by the yellow triangle, the words in the neutral ink — for
    /// a label that has room for one line and no image view of its own.
    public static func note(_ text: String, font: UIFont) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let configuration = UIImage.SymbolConfiguration(font: font, scale: .small)
        if let glyph = UIImage(systemName: symbol, withConfiguration: configuration)?
            .withTintColor(glyphTint, renderingMode: .alwaysOriginal) {
            result.append(NSAttributedString(attachment: NSTextAttachment(image: glyph)))
            result.append(NSAttributedString(string: " "))
        }
        result.append(NSAttributedString(string: text))
        result.addAttributes([.font: font, .foregroundColor: textColor], range: NSRange(location: 0, length: result.length))
        return result
    }
}
