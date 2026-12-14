import Testing
import UIKit
@testable import DesignSystem

/// A screen's ground (#2901, the app's default since the owner kept it): content stands on the
/// elevated dark greys, media on pure black, a sheet one step above the page —
/// and with the rule off, or in Light Mode, nothing changes.
@MainActor
struct ScreenGroundTests {
    private let on = ScreenGroundRule(elevatesContent: true)
    private let off = ScreenGroundRule(elevatesContent: false)

    private final class Screen: UIViewController, GroundedScreen {
        let ground: ScreenGround
        init(_ ground: ScreenGround) {
            self.ground = ground
            super.init(nibName: nil, bundle: nil)
            overrideUserInterfaceStyle = .dark
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    }

    private func traits(_ style: UIUserInterfaceStyle, _ level: UIUserInterfaceLevel, ground: ScreenGround? = nil) -> UITraitCollection {
        UITraitCollection { traits in
            traits.userInterfaceStyle = style
            traits.userInterfaceLevel = level
            traits[ScreenGroundTrait.self] = ground
        }
    }

    private func hex(_ color: UIColor, _ traits: UITraitCollection) -> UInt32 {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        color.resolvedColor(with: traits).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        let channel = { (value: CGFloat) in UInt32((min(max(value, 0), 1) * 255).rounded()) }
        return channel(red) << 16 | channel(green) << 8 | channel(blue)
    }

    // MARK: - The level

    @Test func contentIsElevatedAndMediaBaseWithTheRuleOnAndNothingIsSetWithItOff() {
        #expect(on.level(for: .content) == .elevated)
        #expect(on.level(for: .media) == .base)
        #expect(off.level(for: .content) == nil)
        #expect(off.level(for: .media) == nil)
    }

    /// The ground a dressed screen resolves, in the dark: #1C1C1E for content
    /// and its cards #2C2C2E, pure black for media — and black for both with
    /// the rule off, as before.
    @Test func aDressedContentScreenStandsOnTheGreyAndAMediaScreenOnBlack() {
        let content = Screen(.content)
        let media = Screen(.media)
        on.dress(content)
        on.dress(media)
        content.updateTraitsIfNeeded()
        media.updateTraitsIfNeeded()
        #expect(content.traitCollection.userInterfaceLevel == .elevated)
        #expect(content.traitCollection[ScreenGroundTrait.self] == .content)
        #expect(hex(.systemBackground, content.traitCollection) == 0x1C1C1E)
        #expect(hex(.secondarySystemBackground, content.traitCollection) == 0x2C2C2E)
        #expect(media.traitCollection.userInterfaceLevel == .base)
        #expect(hex(.systemBackground, media.traitCollection) == 0x000000)

        let plain = Screen(.content)
        off.dress(plain)
        plain.updateTraitsIfNeeded()
        #expect(!plain.traitOverrides.contains(UITraitUserInterfaceLevel.self))
        #expect(!plain.traitOverrides.contains(ScreenGroundTrait.self))
        #expect(hex(.systemBackground, plain.traitCollection) == 0x000000)
    }

    /// The rule turned off takes back what it set: a page reused by the
    /// reader goes from a text post to a media post.
    @Test func dressingAViewAgainReplacesItsGround() {
        let page = UIView()
        on.dress(page, as: .content)
        #expect(page.traitOverrides.userInterfaceLevel == .elevated)
        on.dress(page, as: .media)
        #expect(page.traitOverrides.userInterfaceLevel == .base)
        #expect(page.traitOverrides[ScreenGroundTrait.self] == .media)
        off.dress(page, as: .content)
        #expect(!page.traitOverrides.contains(UITraitUserInterfaceLevel.self))
    }

    /// A screen that declares nothing (a sheet's) is left to the system.
    @Test func anUndeclaredScreenIsLeftAlone() {
        let sheet = UIViewController()
        on.dress(sheet)
        #expect(!sheet.traitOverrides.contains(UITraitUserInterfaceLevel.self))
    }

    /// LIGHT MODE IS UNCHANGED: every colour the level moves resolves the
    /// same at both levels in the light, so the elevated override costs
    /// nothing there.
    @Test func everyLevelDependentColourIsTheSameAtBothLevelsInTheLight() {
        let colours: [UIColor] = [
            .systemBackground, .secondarySystemBackground, .tertiarySystemBackground,
            .systemGroupedBackground, .secondarySystemGroupedBackground, .tertiarySystemGroupedBackground,
            .label, .secondaryLabel, .separator, .systemGray5, .systemFill,
        ]
        for colour in colours {
            #expect(hex(colour, traits(.light, .base)) == hex(colour, traits(.light, .elevated)))
        }
    }

    // MARK: - The sheet token

    /// THE SHEET'S GREY: #2C2C2E in the dark wherever no screen declared a
    /// ground — a sheet, at either level UIKit gives its detent — and its
    /// cards a step above, #3A3A3C. On a dressed page, in the light, or with
    /// the rule off: the ground it stood on before.
    @Test func theSheetTokenIsOneStepAboveTheElevatedPage() {
        let sheet = on.sheet(.systemBackground)
        #expect(hex(sheet, traits(.dark, .elevated)) == 0x2C2C2E)
        #expect(hex(sheet, traits(.dark, .base)) == 0x2C2C2E)
        #expect(hex(on.sheetSurface(Surface.page), traits(.dark, .elevated)) == 0x3A3A3C)
        #expect(hex(sheet, traits(.dark, .elevated, ground: .content)) == 0x1C1C1E)
        #expect(hex(sheet, traits(.light, .elevated)) == 0xFFFFFF)
        #expect(hex(off.sheet(.systemBackground), traits(.dark, .elevated)) == 0x1C1C1E)
        #expect(hex(off.sheet(Surface.page), traits(.dark, .elevated)) == 0x1C1C1E)
    }

    /// The skeleton's bone, #2C2C2E on black, would vanish on an elevated
    /// card of the same grey: lifted off black it is a step lighter; on
    /// media it stays.
    @Test func theBoneStepsUpOffBlackAndStaysOnMedia() {
        let bone = on.offBlack(.systemGray5, raisedTo: .systemGray4)
        #expect(hex(bone, traits(.dark, .elevated, ground: .content)) == hex(.systemGray4, traits(.dark, .elevated)))
        #expect(hex(bone, traits(.dark, .base, ground: .media)) == hex(.systemGray5, traits(.dark, .base)))
        #expect(hex(bone, traits(.light, .elevated, ground: .content)) == hex(.systemGray5, traits(.light, .base)))
    }

    // MARK: - Contrast (WCAG 2.x)

    /// Body and secondary text meet AA (4.5:1) on both greys; the brand pink
    /// as text meets AA on the ground and the large-text/UI bar (3:1) on a
    /// surface. Measured: pink `FF4A8D` reads 5.4:1 on #1C1C1E and 4.4:1 on
    /// #2C2C2E (6.6:1 on black).
    @Test func textAndThePinkReadOnBothGreys() {
        let dark = traits(.dark, .elevated)
        for ground: UInt32 in [0x1C1C1E, 0x2C2C2E] {
            #expect(contrast(of: .label, on: ground, in: dark) >= 7)
            #expect(contrast(of: .secondaryLabel, on: ground, in: dark) >= 4.5)
        }
        let pink = UIColor(rgb: BrandTheme.current.primaryText.dark)
        #expect(contrast(of: pink, on: 0x1C1C1E, in: dark) >= 4.5)
        #expect(contrast(of: pink, on: 0x2C2C2E, in: dark) >= 3)
        let pinkIC = UIColor(rgb: BrandTheme.current.primaryText.darkIC)
        #expect(contrast(of: pinkIC, on: 0x2C2C2E, in: dark) >= 4.5)
    }

    /// `color`, composited over `ground` by its alpha, against `ground`.
    private func contrast(of color: UIColor, on ground: UInt32, in traits: UITraitCollection) -> Double {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        color.resolvedColor(with: traits).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        let under = [Double((ground >> 16) & 0xFF), Double((ground >> 8) & 0xFF), Double(ground & 0xFF)].map { $0 / 255 }
        let over = [Double(red), Double(green), Double(blue)].enumerated().map { index, value in
            value * Double(alpha) + under[index] * (1 - Double(alpha))
        }
        let first = Self.luminance(over), second = Self.luminance(under)
        return (max(first, second) + 0.05) / (min(first, second) + 0.05)
    }

    private static func luminance(_ rgb: [Double]) -> Double {
        let linear = rgb.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    }
}

private extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255, alpha: 1
        )
    }
}
