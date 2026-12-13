import DesignSystem
import Testing
import UIKit
@testable import Feed

/// The reader on the app's ground contract (#2901): a text page is
/// `.content`, a media page `.media`, through the same rule as every content
/// screen (`ScreenGroundRule`), so the two resolve the same grey.
@MainActor
struct SnapReaderGroundTests {
    /// A dark reader's text page stands on the elevated level as since #2879,
    /// now as `.content`; a media page on the base level, as `.media`.
    @Test func aDarkReadersTextPageIsContentAndItsMediaPageMedia() {
        let page = UIView()
        SnapChromeTheme.dress(page, hasMedia: false, device: .light, reader: .dark)
        #expect(page.overrideUserInterfaceStyle == .dark)
        #expect(page.traitOverrides.userInterfaceLevel == .elevated)
        #expect(page.traitOverrides[ScreenGroundTrait.self] == .content)
        SnapChromeTheme.dress(page, hasMedia: true, device: .light, reader: .dark)
        #expect(page.traitOverrides.userInterfaceLevel == .base)
        #expect(page.traitOverrides[ScreenGroundTrait.self] == .media)
    }

    /// The dark reader's rule is the app's rule turned on: its text page and
    /// a content screen with `-dark-elevated-ground` stand on one level.
    @Test func aDarkReaderAndTheAppRuleResolveOneLevelForContent() {
        let app = ScreenGroundRule(elevatesContent: true)
        #expect(SnapReaderTheme.dark.groundRule == app)
        #expect(SnapReaderTheme.dark.groundRule.level(for: .content) == app.level(for: .content))
    }

    /// Following the page, the reader goes with the app's rule: nothing is
    /// set with the flag off, as before #2901.
    @Test func aReaderThatFollowsThePageTakesTheAppsRule() {
        #expect(SnapReaderTheme.followsPage.groundRule == ScreenGroundRule.current)
        let page = UIView()
        SnapChromeTheme.dress(page, hasMedia: false, device: .dark, reader: .followsPage)
        #expect(page.traitOverrides.contains(UITraitUserInterfaceLevel.self) == ScreenGroundRule.current.elevatesContent)
    }
}
