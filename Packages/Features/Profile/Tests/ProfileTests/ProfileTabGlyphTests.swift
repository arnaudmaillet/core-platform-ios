import DesignSystem
import Testing
@testable import Profile

/// Every profile tab wears its glyph from the owner's family in the
/// selector (#2953, the owner 2026-12-15): Posts the stack of posts, History
/// the clock with its arrow, Tagged the tag; the selected tab shows its
/// title beside it, and VoiceOver reads the title on every tab.
@MainActor
struct ProfileTabGlyphTests {
    @Test func everyTabWearsTheOwnersGlyph() {
        let glyphs: [(ProfileTab, String)] = [
            (.format(.activity), "core.posts"),
            (.history, "core.activity"),
            (.tagged, "core.tag"),
            (.format(.media), "core.gallery"),
            (.format(.short), "core.square.play"),
            (.saved, "core.star"),
            (.reactions, "core.heart"),
            (.reposts, "core.repost"),
            (.channels, "core.megaphone"),
        ]
        for (tab, name) in glyphs {
            #expect(tab.symbol.rawValue == name, "\(tab.title) wears \(tab.symbol.rawValue)")
        }
        // The selector asks for the outline at rest and the fill when
        // selected (#2777): the tab names the outline.
        #expect((ProfileTab.ownTabs + ProfileTab.demoTabs(on: true)).allSatisfy { !$0.symbol.isFill })
    }

    @Test func theSelectorsTabCarriesTheTitleAndTheGlyph() {
        for tab in ProfileTab.ownTabs + ProfileTab.demoTabs(on: true) {
            #expect(tab.selectorTab == SelectorTab(title: tab.title, symbol: tab.symbol))
        }
    }
}
