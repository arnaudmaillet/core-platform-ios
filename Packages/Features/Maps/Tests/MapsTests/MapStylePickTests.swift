#if DEBUG
import DebugDashboard
import Foundation
import LaunchArguments
import Testing
@testable import Maps

/// The map's debug style picker (#2932): the shipped look is today's map key
/// by key, Standard's keys change one at a time, and the choice survives a
/// relaunch.
@MainActor
struct MapStylePickTests {
    private static let base = MapboxBaseStyle()

    @Test func theShippedLookIsTheMapsOwnConfigurationKeyByKey() {
        let base = Self.base
        for dark in [false, true] {
            let pick = MapStylePick.shipped(for: base)
            #expect(pick.configuration(base: base, dark: dark) == base.configuration(dark: dark), "dark=\(dark)")
        }
    }

    @Test func aTokenNamesEveryChoiceAndComesBackTheSame() {
        let shipped = MapStylePick.shipped(for: Self.base)
        let pick = MapStylePick(style: .standard, theme: .default, light: .dusk)
        #expect(pick.token == "standard,default,dusk")
        #expect(MapStylePick.parse(pick.token, shipped: shipped) == pick)
        let studio = MapStylePick(style: .url("mapbox://styles/me/abc123"), theme: .faded, light: .night)
        #expect(MapStylePick.parse(studio.token, shipped: shipped) == studio)
        for style in MapStylePick.Style.listed {
            #expect(MapStylePick.Style(token: style.token) == style)
        }
    }

    @Test func aMissingOrUnknownWordKeepsTheShippedOne() {
        let shipped = MapStylePick.shipped(for: Self.base)
        #expect(MapStylePick.parse("streets", shipped: shipped)
            == MapStylePick(style: .streets, theme: .faded, light: .automatic))
        #expect(MapStylePick.parse("nope,glossy,noon,loud", shipped: shipped) == shipped)
        #expect(MapStylePick.parse(",,dusk", shipped: shipped).light == .dusk)
        // A look kept with the palettes' word, gone since (#3269).
        #expect(MapStylePick.parse("standard,default,dusk,contrast", shipped: shipped).token == "standard,default,dusk")
    }

    @Test func theLabelNamesTheChoice() {
        #expect(MapStylePick(style: .standard, theme: .default, light: .dusk).label
            == "Standard · default · dusk")
        #expect(MapStylePick(style: .navigationNight, theme: .faded, light: .day).label
            == "Navigation Night")
        // A pasted URL shows its user and style, never its query.
        let pasted = MapStylePick.Style.url("https://api.mapbox.com/styles/v1/me/abc?access_token=pk.secret")
        #expect(!pasted.title.contains("secret"))
        #expect(MapStylePick.Style.url("mapbox://styles/me/abc123").title == "Studio me/abc123")
    }

    @Test func aClassicStyleTakesNoneOfOurConfiguration() {
        let base = Self.base
        for style in [MapStylePick.Style.streets, .outdoors, .light, .dark, .satellite, .satelliteStreets,
                      .navigationDay, .navigationNight] {
            let pick = MapStylePick(style: style, theme: .default, light: .dusk)
            #expect(pick.configuration(base: base, dark: false).isEmpty, "\(style.title)")
        }
    }

    @Test func standardSatelliteTakesOnlyItsOwnKeys() {
        let pick = MapStylePick(style: .standardSatellite, theme: .default, light: .dusk)
        let configs = pick.configuration(base: Self.base, dark: false)
        #expect(configs["lightPreset"] == .string("dusk"))
        #expect(configs["theme"] == nil && configs["colorLand"] == nil)
        #expect(Set(configs.keys).isSubset(of: MapStylePick.satelliteKeys))
    }

    @Test func theThemeAndTheLightReachStandard() {
        let base = Self.base
        let pick = MapStylePick(style: .standard, theme: .default, light: .dusk)
        let configs = pick.configuration(base: base, dark: true)
        #expect(configs["theme"] == .string("default"))
        #expect(configs["lightPreset"] == .string("dusk"))
    }

    /// ⚠️ The batch setter resets the rest of the import: a light changes
    /// one key.
    @Test func standardsKeysChangeOneAtATime() {
        let base = Self.base
        let shipped = MapStylePick.shipped(for: base)
        let applied = shipped.configuration(base: base, dark: false)
        var dusk = shipped
        dusk.light = .dusk
        #expect(MapStylePick.changes(from: applied, to: dusk.configuration(base: base, dark: false))
            == ["lightPreset": .string("dusk")])
        #expect(MapStylePick.changes(from: applied, to: applied).isEmpty)
        // A freshly loaded style: every key.
        #expect(MapStylePick.changes(from: [:], to: applied) == applied)
    }

    @Test func theChoiceSurvivesARelaunchAndTheLaunchArgumentWins() throws {
        let defaults = try Self.defaults()
        let choice = MapStyleChoice(arguments: ["app"], defaults: defaults)
        #expect(choice.pick == choice.shipped)
        choice.choose { $0.style = .dark }
        #expect(MapStyleChoice(arguments: ["app"], defaults: defaults).pick.style == .dark)
        let asked = MapStyleChoice(arguments: ["app", "-map-style", "standard,default,dusk"], defaults: defaults)
        #expect(asked.pick == MapStylePick(style: .standard, theme: .default, light: .dusk))
        // Back to the shipped look: nothing kept.
        choice.choose { $0 = choice.shipped }
        #expect(defaults.string(forKey: MapStyleChoice.savedKey) == nil)
    }

    /// The map shows the shipped look unless another is chosen, and one saved
    /// with the picker that stood on the map (#3267) does not come back.
    @Test func theMapStartsOnTheShippedLook() throws {
        let defaults = try Self.defaults()
        defaults.set("streets", forKey: "debugMapStylePick")
        let choice = MapStyleChoice(arguments: ["app"], defaults: defaults)
        let picker = MapStylePicker(choice: choice)
        #expect(!picker.isCustom)
        #expect(picker.launchStyleURI.rawValue == "mapbox://styles/mapbox/standard")
        choice.choose { $0.style = .streets }
        #expect(picker.isCustom)
        #expect(picker.launchStyleURI.rawValue != "mapbox://styles/mapbox/standard")
        #expect(!DebugFlags.all.contains { $0.argument == "-map-style-picker" })
    }

    /// The dashboard's panel: what does not apply to the style is said, not
    /// offered; the bug report names a look that is not the shipped one.
    @Test func thePanelOffersWhatTheStyleTakes() throws {
        let choice = MapStyleChoice(arguments: ["app"], defaults: try Self.defaults())
        var changes = 0
        let sections = { MapStylePanel.sections(choice: choice, changed: { changes += 1 }, askForURL: {}) }
        #expect(MapStylePanel.customLook(of: choice) == nil)
        guard case .action(_, _, let run)? = sections().flatMap(\.rows).first(where: { Self.title($0) == "default" })
        else {
            Issue.record("no row for the theme `default`")
            return
        }
        run()
        #expect(changes == 1 && choice.pick.theme == .default)
        #expect(MapStylePanel.customLook(of: choice) == "Standard · default · auto")
        choice.choose { $0.style = .streets }
        let theme = sections().first { $0.title == "Theme" }?.rows ?? []
        let isOffered = theme.contains { if case .action = $0 { true } else { false } }
        #expect(!theme.isEmpty && !isOffered)
    }

    private static func title(_ row: DebugRow) -> String? {
        if case .action(let title, _, _) = row { title } else { nil }
    }

    private static func defaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "MapStylePickTests-\(UUID().uuidString)"))
    }
}
#endif
