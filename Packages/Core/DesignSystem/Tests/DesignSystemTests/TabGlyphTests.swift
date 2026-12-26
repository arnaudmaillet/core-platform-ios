import Testing
import UIKit
@testable import DesignSystem

/// The tab bar's own glyphs (#1191): a fill for the selected tab, a badge
/// variant for unread, every one in the catalog.
@MainActor
struct TabGlyphTests {
    @Test(arguments: TabGlyph.allCases)
    func everyStateHasItsGlyph(_ glyph: TabGlyph) {
        let states = [(false, false), (true, false), (false, true), (true, true)]
        let symbols = states.map { glyph.symbol(selected: $0.0, badged: $0.1) }
        #expect(Set(symbols.map(\.rawValue)).count == 4, "a state shares another's glyph")
        for symbol in symbols {
            #expect(symbol.image() != nil, "\(symbol.rawValue) is not in the catalog")
        }
        #expect(glyph.symbol(selected: true, badged: false).rawValue.hasSuffix(".fill"), "the selected tab is filled")
        #expect(glyph.symbol(selected: false, badged: true).rawValue.hasSuffix(".badge"))
        #expect(glyph.symbol(selected: true, badged: true).rawValue.hasSuffix(".badge.fill"))
    }

    /// The badge is the accent pink, not the system red (#1191).
    @Test func theBadgeIsThePink() {
        #expect(TabGlyph.badgeTint == Palette.tint)
    }

    /// The owner's glyphs, by tab, in all four states: Home's is their house
    /// (#2617), Messages' their speech bubble (#2643).
    @Test func eachTabWearsTheOwnersGlyph() {
        #expect(TabGlyph.home.symbol(selected: false, badged: false) == .home)
        #expect(TabGlyph.home.symbol(selected: true, badged: false) == .homeFill)
        #expect(TabGlyph.home.symbol(selected: false, badged: true) == .homeBadge)
        #expect(TabGlyph.home.symbol(selected: true, badged: true) == .homeBadgeFill)
        #expect(TabGlyph.messages.symbol(selected: false, badged: false) == .tabMessage)
        #expect(TabGlyph.messages.symbol(selected: true, badged: false) == .tabMessageFill)
        #expect(TabGlyph.messages.symbol(selected: false, badged: true) == .tabMessageBadge)
        #expect(TabGlyph.messages.symbol(selected: true, badged: true) == .tabMessageBadgeFill)
    }

    /// VoiceOver reads the tab's name on its glyph alone (#2617, #2643).
    @Test func eachTabsGlyphReadsAsItsTab() {
        for symbol in [AppSymbol.home, .homeFill, .homeBadge, .homeBadgeFill] {
            #expect(symbol.accessibilityLabel == "Home")
        }
        for symbol in [AppSymbol.message, .messageFill, .tabMessage, .tabMessageFill, .tabMessageBadge, .tabMessageBadgeFill] {
            #expect(symbol.accessibilityLabel == "Messages")
        }
    }

    /// The owner's house (#2617) and speech bubble (#2643) stand as tall as
    /// each other in the bar, outlined and filled, badged or not.
    @Test(arguments: [(false, false), (true, false), (false, true), (true, true)])
    func theHouseIsAsTallAsTheMessagesGlyph(_ state: (Bool, Bool)) throws {
        let configuration = TabGlyph.symbolConfiguration
        let home = try #require(TabGlyph.home.symbol(selected: state.0, badged: state.1).image(configuration))
        let bubble = try #require(TabGlyph.messages.symbol(selected: state.0, badged: state.1).image(configuration))
        print("[tab-glyph-size] \(state) home \(home.size) messages \(bubble.size)")
        #expect(abs(home.size.height - bubble.size.height) <= bubble.size.height * 0.08,
                "the house is \(home.size.height) tall, Messages' glyph \(bubble.size.height)")
    }

    /// A tab's badge is cut into its glyph, inside the plain glyph's box (the
    /// bubble, #2643; the house, the owner, #3165): the badged image is the
    /// plain one's size, so the glyph stands in the middle, badged or not.
    /// Pushed out of that box, the house's badge held even the plain house
    /// 2.5 pt left of its label.
    @Test(arguments: TabGlyph.allCases, [false, true])
    func aTabsBadgeStaysInItsGlyphsBox(_ glyph: TabGlyph, _ selected: Bool) throws {
        let configuration = TabGlyph.symbolConfiguration
        let plain = try #require(glyph.symbol(selected: selected, badged: false).image(configuration))
        let badged = try #require(glyph.symbol(selected: selected, badged: true).image(configuration))
        #expect(abs(plain.size.width - badged.size.width) <= 0.5 && abs(plain.size.height - badged.size.height) <= 0.5,
                "\(glyph): plain \(plain.size), badged \(badged.size)")
    }

    /// ⚠️ ONE BOX FOR BOTH STATES (the owner, 2026-10-15): the shell draws a
    /// tab's plain glyph into its badge variant's box, on the box's leading
    /// edge and baseline (`TabFaces.template`), so the glyph never moves as
    /// its badge comes and goes. That holds only while each badge variant
    /// keeps the plain glyph where it is and grows up and to the right.
    @Test(arguments: TabGlyph.allCases, [false, true])
    func thePlainAndBadgedFacesShareABoxAndABaseline(_ glyph: TabGlyph, _ selected: Bool) throws {
        let configuration = TabGlyph.symbolConfiguration
        let plain = try #require(glyph.symbol(selected: selected, badged: false).image(configuration))
        let badged = try #require(glyph.symbol(selected: selected, badged: true).image(configuration))
        let baseline = badged.baselineOffsetFromBottom ?? 0
        #expect(plain.size.width <= badged.size.width + 0.01 && plain.size.height <= badged.size.height + 0.01,
                "\(glyph) plain \(plain.size) outgrows its badge variant \(badged.size)")
        #expect(abs((plain.baselineOffsetFromBottom ?? 0) - baseline) <= 0.5)
        let face = TabFaces.template(plain, inBox: badged.size, baseline: baseline)
        #expect(face.size == badged.size)
        #expect(face.baselineOffsetFromBottom == badged.baselineOffsetFromBottom)
        // The glyph's ink stands on the same leading edge and floor in both.
        let faceInk = SymbolInk(face), badgedInk = SymbolInk(badged)
        #expect(abs(faceInk.box.minX - badgedInk.box.minX) <= 0.34 && abs(faceInk.box.maxY - badgedInk.box.maxY) <= 0.34,
                "\(glyph) moves when its badge comes: \(faceInk.box) vs \(badgedInk.box)")
    }

    /// Two weights for one bubble (the owner, 2026-12-07, #2777): the main tab
    /// bar's keeps 7.5 beside the house, every other site draws the set's
    /// 6.4. Same outer edge, so the same size; the tab bar's ring is heavier.
    @Test func theTabBarsBubbleIsHeavierThanTheAppsAtTheSameSize() throws {
        let configuration = TabGlyph.symbolConfiguration
        let tab = SymbolInk(try #require(TabGlyph.messages.symbol(selected: false, badged: false).image(configuration)))
        let app = SymbolInk(try #require(AppSymbol.message.image(configuration)))
        #expect(abs(tab.box.width - app.box.width) <= 0.5 && abs(tab.box.height - app.box.height) <= 0.5,
                "tab \(tab.box.size), app \(app.box.size)")
        // The ring is most of the ink: 7.5 against 6.4 is about a sixth more.
        #expect(tab.area > app.area * 1.08, "tab \(tab.area), app \(app.area)")
        #expect(tab.area < app.area * 1.3)
    }

    /// ⚠️ #1692: a tab's glyph keeps the system's size at every text size, as
    /// a stock tab item does — at XXXL it drew oversized over its label.
    @Test(arguments: TabGlyph.allCases)
    func aGlyphKeepsItsSizeAtEveryTextSize(_ glyph: TabGlyph) throws {
        func size(_ category: UIContentSizeCategory, selected: Bool) throws -> CGSize {
            let traits = UITraitCollection(preferredContentSizeCategory: category)
            let configuration = TabGlyph.symbolConfiguration.withTraitCollection(traits)
            return try #require(glyph.symbol(selected: selected, badged: false).image(configuration)).size
        }
        for selected in [false, true] {
            let standard = try size(.large, selected: selected)
            #expect(try size(.accessibilityExtraExtraExtraLarge, selected: selected) == standard,
                    "the glyph grew with the text size")
            #expect(try size(.extraSmall, selected: selected) == standard)
        }
    }
}
