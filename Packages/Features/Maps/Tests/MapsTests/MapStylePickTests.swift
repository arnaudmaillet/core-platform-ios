#if DEBUG
import Foundation
import LaunchArguments
import Testing
@testable import Maps

/// The map's debug style picker (#2932): the shipped look is today's map key
/// by key, the palette's steps keep the diet's rules, Standard's keys change
/// one at a time, and the choice survives a relaunch.
@MainActor
struct MapStylePickTests {
    /// The map's base (twice: the indices the tests read), and monochrome.
    private static let bases: [MapboxBaseStyle] = [
        .launch(arguments: ["app"]),
        .launch(arguments: ["app"]),
        .launch(arguments: ["app", "-mapbox-theme", "monochrome"]),
    ]

    @Test func theShippedLookIsTheMapsOwnConfigurationKeyByKey() {
        for base in Self.bases {
            for dark in [false, true] {
                let pick = MapStylePick.shipped(for: base)
                #expect(pick.configuration(base: base, dark: dark) == base.configuration(dark: dark),
                        "theme=\(base.theme) dark=\(dark)")
            }
        }
    }

    @Test func aTokenNamesEveryChoiceAndComesBackTheSame() {
        let shipped = MapStylePick.shipped(for: Self.bases[1])
        let pick = MapStylePick(style: .standard, theme: .default, light: .dusk, palette: .contrast)
        #expect(pick.token == "standard,default,dusk,contrast")
        #expect(MapStylePick.parse(pick.token, shipped: shipped) == pick)
        let studio = MapStylePick(style: .url("mapbox://styles/me/abc123"), theme: .faded, light: .night,
                                  palette: .strong)
        #expect(MapStylePick.parse(studio.token, shipped: shipped) == studio)
        for style in MapStylePick.Style.listed {
            #expect(MapStylePick.Style(token: style.token) == style)
        }
    }

    @Test func aMissingOrUnknownWordKeepsTheShippedOne() {
        let shipped = MapStylePick.shipped(for: Self.bases[1])
        #expect(MapStylePick.parse("streets", shipped: shipped)
            == MapStylePick(style: .streets, theme: .faded, light: .automatic, palette: .diet))
        #expect(MapStylePick.parse("nope,glossy,noon,loud", shipped: shipped) == shipped)
        #expect(MapStylePick.parse(",,dusk", shipped: shipped).light == .dusk)
    }

    @Test func theLabelNamesTheChoice() {
        #expect(MapStylePick(style: .standard, theme: .default, light: .dusk, palette: .contrast).label
            == "Standard · default · dusk · diet +")
        #expect(MapStylePick(style: .navigationNight, theme: .faded, light: .day, palette: .diet).label
            == "Navigation Night")
        // A pasted URL shows its user and style, never its query.
        let pasted = MapStylePick.Style.url("https://api.mapbox.com/styles/v1/me/abc?access_token=pk.secret")
        #expect(!pasted.title.contains("secret"))
        #expect(MapStylePick.Style.url("mapbox://styles/me/abc123").title == "Studio me/abc123")
    }

    @Test func aClassicStyleTakesNoneOfOurConfiguration() {
        let base = Self.bases[1]
        for style in [MapStylePick.Style.streets, .outdoors, .light, .dark, .satellite, .satelliteStreets,
                      .navigationDay, .navigationNight] {
            let pick = MapStylePick(style: style, theme: .default, light: .dusk, palette: .strong)
            #expect(pick.configuration(base: base, dark: false).isEmpty, "\(style.title)")
        }
    }

    @Test func standardSatelliteTakesOnlyItsOwnKeys() {
        let pick = MapStylePick(style: .standardSatellite, theme: .default, light: .dusk, palette: .strong)
        let configs = pick.configuration(base: Self.bases[1], dark: false)
        #expect(configs["lightPreset"] == .string("dusk"))
        #expect(configs["theme"] == nil && configs["colorLand"] == nil)
        #expect(Set(configs.keys).isSubset(of: MapStylePick.satelliteKeys))
    }

    @Test func theThemeTheLightAndThePaletteReachStandard() {
        let base = Self.bases[0]
        let pick = MapStylePick(style: .standard, theme: .default, light: .dusk, palette: .contrast)
        let configs = pick.configuration(base: base, dark: true)
        #expect(configs["theme"] == .string("default"))
        #expect(configs["lightPreset"] == .string("dusk"))
        let land = MapboxCalmBase.tones(dark: true, palette: .contrast)?.land
        #expect(configs["colorLand"] == land.map { .string($0.css) })
        // Mapbox's own palette sets no colour of ours.
        let own = MapStylePick(style: .standard, theme: .faded, light: .automatic, palette: .mapbox)
        #expect(own.configuration(base: Self.bases[1], dark: false)["colorLand"] == nil)
    }

    @Test func everyStepOfThePaletteStaysClearOfTheHalo() {
        for palette in MapStylePick.Palette.allCases {
            for dark in [false, true] {
                guard let tones = MapboxCalmBase.tones(dark: dark, palette: palette) else { continue }
                for (key, colour) in MapboxCalmBase.palette(tones) {
                    #expect(MapboxCalmBase.isClearOfHalo(colour), "\(palette) \(key) dark=\(dark): \(colour.css)")
                }
                // Neutral land, one warm-grey road weight.
                #expect(tones.land.saturation <= MapboxCalmBase.neutralSaturation)
                #expect(tones.road.hue < 60 && tones.road.saturation <= MapboxCalmBase.neutralSaturation)
            }
        }
    }

    /// Each step darkens the land and sets the roads, the water and the
    /// parks further apart from it.
    @Test func eachStepDarkensTheLandAndSeparatesMore() throws {
        for dark in [false, true] {
            let steps = try [MapStylePick.Palette.diet, .contrast, .strong].map {
                try #require(MapboxCalmBase.tones(dark: dark, palette: $0))
            }
            for (lighter, darker) in zip(steps, steps.dropFirst()) {
                #expect(darker.land.lightness < lighter.land.lightness, "dark=\(dark)")
                for tone in [\MapboxCalmBase.Tones.road, \.water, \.green] {
                    let before = abs(lighter[keyPath: tone].lightness - lighter.land.lightness)
                    let after = abs(darker[keyPath: tone].lightness - darker.land.lightness)
                    #expect(after > before, "dark=\(dark) \(tone)")
                }
            }
        }
    }

    @Test func theDietStepIsTheShippedDiet() {
        for dark in [false, true] {
            #expect(MapboxCalmBase.tones(dark: dark, palette: .diet) == MapboxCalmBase.tones(dark: dark))
        }
    }

    /// ⚠️ The batch setter resets the rest of the import: a light changes
    /// one key; only Mapbox's own palette again sets the whole.
    @Test func standardsKeysChangeOneAtATimeUnlessOneMustGo() {
        let base = Self.bases[1]
        let diet = MapStylePick.shipped(for: base)
        let applied = diet.configuration(base: base, dark: false)
        var dusk = diet
        dusk.light = .dusk
        #expect(MapStylePick.plan(from: applied, to: dusk.configuration(base: base, dark: false))
            == .keys(["lightPreset": .string("dusk")]))
        #expect(MapStylePick.plan(from: applied, to: applied) == .keys([:]))
        var own = diet
        own.palette = .mapbox
        #expect(MapStylePick.plan(from: applied, to: own.configuration(base: base, dark: false)) == .whole)
        // A freshly loaded style: every key, one by one.
        #expect(MapStylePick.plan(from: [:], to: applied) == .keys(applied))
    }

    @Test func theChoiceSurvivesARelaunchAndTheLaunchArgumentWins() throws {
        let defaults = try #require(UserDefaults(suiteName: "MapStylePickTests-\(UUID().uuidString)"))
        let base = Self.bases[1]
        let shipped = MapStylePick.shipped(for: base)
        #expect(MapStylePicker.launchPick(shipped: shipped, arguments: ["app"], defaults: defaults) == shipped)
        defaults.set("dark", forKey: MapStylePicker.savedKey)
        #expect(MapStylePicker.launchPick(shipped: shipped, arguments: ["app"], defaults: defaults).style == .dark)
        let asked = MapStylePicker.launchPick(
            shipped: shipped, arguments: ["app", "-map-style", "standard,default,dusk,strong"], defaults: defaults
        )
        #expect(asked == MapStylePick(style: .standard, theme: .default, light: .dusk, palette: .strong))
        // A look asked for at launch shows the picker, its label with it.
        #expect(MapStylePicker.isOn(switchOn: false, arguments: ["app", "-map-style", "dark"]))
        #expect(!MapStylePicker.isOn(switchOn: false, arguments: ["app"]))
    }

    /// ⚠️ The defaults post their change on the writer's thread: the picker
    /// must never make it wait for the main thread. `TeenProtections` writes
    /// under a lock the main thread may be waiting for — the app froze at
    /// launch when the picker observed on the main queue.
    @Test func aDefaultsWriteOffTheMainThreadNeverWaitsForIt() throws {
        let defaults = try #require(UserDefaults(suiteName: "MapStylePickTests-\(UUID().uuidString)"))
        let picker = MapStylePicker(base: Self.bases[1], arguments: ["app"], defaults: defaults, switchIsOn: { false })
        let center = NotificationCenter()
        picker.observeSwitch(in: center)
        let posted = DispatchSemaphore(value: 0)
        Thread {
            center.post(name: UserDefaults.didChangeNotification, object: nil)
            posted.signal()
        }.start()
        // The main thread is held here: a main-queue observer would hold the
        // writer too, and this would time out.
        #expect(posted.wait(timeout: .now() + 5) == .success)
        withExtendedLifetime(picker) {}
    }

    @Test func thePickerIsOffUnlessSwitchedOnAndShowsTheShippedLook() throws {
        let defaults = try #require(UserDefaults(suiteName: "MapStylePickTests-\(UUID().uuidString)"))
        defaults.set("streets", forKey: MapStylePicker.savedKey)
        let base = Self.bases[1]
        let off = MapStylePicker(base: base, arguments: ["app"], defaults: defaults, switchIsOn: { false })
        #expect(!off.isOn)
        #expect(off.shown == .shipped(for: base))
        #expect(off.launchStyleURI.rawValue == "mapbox://styles/mapbox/standard")
        let on = MapStylePicker(base: base, arguments: ["app"], defaults: defaults, switchIsOn: { true })
        #expect(on.shown.style == .streets)
        #expect(DebugFlags.all.contains { $0.argument == "-map-style-picker" && !$0.appliesAtLaunch })
    }
}
#endif
