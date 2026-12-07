import CoreLocation
import Foundation
@preconcurrency import MapboxMaps
import Testing
@testable import Maps

/// The countries on the Mapbox engine (#2613): what a tap names, the
/// borders' features and their `locked` state, the lift's slots and steps,
/// and the flags' order and features. Encoded and stepped by hand: no map
/// view, no token. Mapbox's own placement is shown in the PR's captures.
private enum Encoded {
    static func json(_ value: some Encodable) throws -> [String: Any] {
        let data = try JSONEncoder().encode(value)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    /// Any JSON value as text, to look for the names an expression uses.
    static func text(_ value: Any?) -> String {
        String(describing: value ?? "")
    }
}

/// A fleet-like access: France open, every other country locked.
private final class FakeAccess: CountryAccess {
    let homeCountry: String? = "FR"
    let gems = 0
    func isUnlocked(_ code: String) -> Bool { code == "FR" }
    func standing(of code: String) -> CountryStanding? { nil }
    func standings() -> [CountryStanding] { [] }
    func unlock(_ code: String) async -> CountryUnlockOutcome { .unknownCountry }
}

struct MapboxCountryTapTests {
    private let atlas = CountryAtlas.shared

    @Test func theFillLayersFeatureNamesTheCountry() {
        // The feature wins over the point (an outline Mapbox simplified).
        let country = MapboxCountryTap.country(
            tappedCode: "FR", at: CLLocationCoordinate2D(latitude: 41.30, longitude: 2.25), atlas: atlas
        )
        #expect(country?.code == "FR")
    }

    @Test func withoutAFeatureTheCountryThePointIsInIsTheOne() {
        let paris = MapboxCountryTap.country(
            tappedCode: nil, at: CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522), atlas: atlas
        )
        #expect(paris?.code == "FR")
        // An island is its country's.
        let corsica = MapboxCountryTap.country(
            tappedCode: nil, at: CLLocationCoordinate2D(latitude: 42.15, longitude: 9.1), atlas: atlas
        )
        #expect(corsica?.code == "FR")
        // An enclave is its own country, not the one round it (a hole in it).
        let maseru = MapboxCountryTap.country(
            tappedCode: nil, at: CLLocationCoordinate2D(latitude: -29.31, longitude: 27.48), atlas: atlas
        )
        #expect(maseru?.code == "LS")
    }

    /// A tap on the water off a coast is the sea — never the offshore rule
    /// that gives a POST there to Spain.
    @Test func aTapOffshoreIsTheSeaEvenWhereAPostWouldBeSpains() {
        let offBarcelona = CLLocationCoordinate2D(latitude: 41.30, longitude: 2.25)
        #expect(MapboxCountryTap.country(tappedCode: nil, at: offBarcelona, atlas: atlas) == nil)
        #expect(atlas.country(owning: offBarcelona)?.code == "ES", "a post there is Spain's")
        let atlantic = CLLocationCoordinate2D(latitude: 30, longitude: -40)
        #expect(MapboxCountryTap.country(tappedCode: nil, at: atlantic, atlas: atlas) == nil)
    }

    @Test func anUnknownCodeFallsBackToThePoint() {
        let country = MapboxCountryTap.country(
            tappedCode: "ZZ", at: CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522), atlas: atlas
        )
        #expect(country?.code == "FR")
    }
}

@MainActor
struct MapboxCountrySpecTests {
    /// The shapes are Mapbox Countries v1 (#2772): its vector tileset, the
    /// features keyed by their ISO code in its one source layer.
    @Test func theSourceIsMapboxCountriesKeyedByISOCode() throws {
        let source = try Encoded.json(MapboxCountrySpec.source())
        #expect(source["type"] as? String == "vector")
        #expect(source["url"] as? String == "mapbox://mapbox.country-boundaries-v1")
        let promote = try #require(source["promoteId"] as? [String: Any])
        #expect(promote["country_boundaries"] as? String == "iso_3166_1")
    }

    /// Every layer keeps ONE worldview — the features drawn for all, or for
    /// Mapbox's default `US`, the base map's — so no border is drawn twice.
    @Test func everyLayerKeepsOneWorldview() throws {
        let layers: [any Layer] = MapboxCountrySpec.borderLayers()
            + MapboxCountryLiftSpec.layers(.first) + MapboxCountryLiftSpec.layers(.second)
        #expect(layers.count == 10)
        for layer in layers {
            let encoded = try Encoded.json(layer)
            #expect(encoded["source-layer"] as? String == "country_boundaries", "\(layer.id)")
            let filter = Encoded.text(encoded["filter"])
            #expect(filter.contains("worldview") && filter.contains("all") && filter.contains("US"),
                    "\(layer.id): \(filter)")
        }
        #expect(MapboxCountrySpec.worldview == "US")
    }

    /// Disputed areas belong to nobody: off the countries' layers and the
    /// lift, drawn alone — dashed, unshaded, the same locked or not — and
    /// caught by a transparent layer so a tap selects nothing.
    @Test func disputedAreasAreDashedUnshadedAndApart() throws {
        for layer in [MapboxCountrySpec.fillLayer() as any Layer, MapboxCountrySpec.lineLayer()] {
            let filter = Encoded.text(try Encoded.json(layer)["filter"])
            #expect(filter.contains("disputed") && filter.contains("!="), "\(layer.id) keeps disputed areas")
        }
        let lift = Encoded.text(MapboxCountryLiftSpec.filterJSON(code: "UA"))
        #expect(lift.contains("!="), "a lift takes a disputed area")
        let line = try Encoded.json(MapboxCountrySpec.disputedLineLayer())
        #expect(Encoded.text(line["filter"]).contains("disputed"))
        let paint = try #require(line["paint"] as? [String: Any])
        #expect(paint["line-dasharray"] as? [Double] == MapboxCountrySpec.disputedDash)
        #expect(!Encoded.text(paint["line-color"]).contains("feature-state"), "a disputed area wears a lock")
        let fill = try Encoded.json(MapboxCountrySpec.disputedFillLayer())
        let fillPaint = try #require(fill["paint"] as? [String: Any])
        #expect(!Encoded.text(fillPaint["fill-color"]).contains("feature-state"))
        // Above the countries' fill: a tap there is asked of it first.
        let ids = MapboxCountrySpec.borderLayers().map(\.id)
        let fillIndex = ids.firstIndex(of: MapboxCountrySpec.fillLayerID) ?? .max
        #expect((ids.firstIndex(of: MapboxCountrySpec.disputedFillLayerID) ?? -1) > fillIndex)
    }

    /// The filters a layer is made with decode from the same JSON the lift
    /// writes at run time.
    @Test func theCountriesFilterDecodes() {
        #expect(MapboxCountrySpec.expression(MapboxCountrySpec.countryFilterJSON) != nil)
        #expect(MapboxCountrySpec.expression(MapboxCountrySpec.disputedFilterJSON) != nil)
        #expect(MapboxCountrySpec.fillLayer().filter != nil && MapboxCountrySpec.disputedLineLayer().filter != nil)
    }

    /// The atlas's codes are the tileset's: ISO 3166-1 alpha-2, two capital
    /// letters each, so a lock set by the atlas's code lands on Mapbox's
    /// feature.
    @Test func theAtlasCodesAreISOCodes() {
        let codes = CountryAtlas.shared.countries.map(\.code)
        #expect(!codes.isEmpty)
        #expect(codes.allSatisfy { $0.count == 2 && $0.allSatisfy { $0.isUppercase && $0.isLetter } })
    }

    /// Over the roads, under the labels, the shade reads `locked` from the
    /// feature state, unlit by night; the border is the same faint hairline
    /// locked or not.
    @Test func theShadeReadsLockedAndTheBorderIsOneFaintHairline() throws {
        let fill = try Encoded.json(MapboxCountrySpec.fillLayer())
        let line = try Encoded.json(MapboxCountrySpec.lineLayer())
        for layer in [fill, line] {
            #expect(layer["slot"] as? String == "middle")
            #expect(layer["source"] as? String == MapboxCountrySpec.sourceID)
        }
        let fillPaint = try #require(fill["paint"] as? [String: Any])
        let fillColor = Encoded.text(fillPaint["fill-color"])
        #expect(fillColor.contains("feature-state") && fillColor.contains("locked"))
        #expect(fillPaint["fill-emissive-strength"] as? Double == 1)
        let linePaint = try #require(line["paint"] as? [String: Any])
        #expect(!Encoded.text(linePaint["line-color"]).contains("feature-state"), "a locked country wears no rim")
        #expect(MapboxCountrySpec.line.cgColor.alpha <= 0.25, "faint, so the doubled border doesn't knot")
        #expect(linePaint["line-emissive-strength"] as? Double == 1)
        #expect(MapboxBaseStyle().configuration(dark: false)["showAdminBoundaries"] == .bool(false),
                "ours are the only borders")
    }

    /// The border thins with the zoom, the dashes of a disputed area too.
    @Test func theBordersThinWithTheZoom() throws {
        for layer in [MapboxCountrySpec.lineLayer(), MapboxCountrySpec.disputedLineLayer()] {
            let paint = try #require(try Encoded.json(layer)["paint"] as? [String: Any])
            let width = Encoded.text(paint["line-width"])
            #expect(width.contains("interpolate") && width.contains("zoom"), "\(layer.id): \(width)")
        }
        #expect(MapboxCountrySpec.globeWidth < MapboxCountrySpec.fullWidth / 3, "a hairline on the globe")
    }

    /// The shade and the borders show past a threshold, with two thresholds
    /// so a pinch hovering at one doesn't flicker.
    @Test func theCountriesShowPastAThresholdWithHysteresis() {
        let spec = MapboxCountrySpec.self
        #expect(!spec.isRevealed(atZoom: 0.5, wasRevealed: false), "nothing on the widest globe")
        #expect(spec.isRevealed(atZoom: spec.revealZoom, wasRevealed: false))
        let between = (spec.concealZoom + spec.revealZoom) / 2
        #expect(!spec.isRevealed(atZoom: between, wasRevealed: false), "not yet shown: stays hidden")
        #expect(spec.isRevealed(atZoom: between, wasRevealed: true), "shown: stays shown")
        #expect(!spec.isRevealed(atZoom: spec.concealZoom, wasRevealed: true))
        #expect(spec.concealZoom > 1, "never on the coarse zoom-0 tile")
        let settings = spec.revealSettings(true)
        #expect(Set(settings.map(\.layerID)) == [spec.fillLayerID, spec.lineLayerID, spec.disputedLineLayerID])
        #expect(settings.allSatisfy { $0.value == 1 } && spec.revealSettings(false).allSatisfy { $0.value == 0 })
    }

    /// Hidden until revealed, fading over `fadeSeconds`; no antialiasing
    /// outline on the shade (two neighbours' outlines drew a dark seam).
    @Test func theCountriesFadeAndTheShadeDrawsNoOutline() throws {
        let fill = try #require(try Encoded.json(MapboxCountrySpec.fillLayer())["paint"] as? [String: Any])
        #expect(fill["fill-opacity"] as? Double == 0)
        #expect(fill["fill-antialias"] as? Bool == false)
        #expect(Encoded.text(fill["fill-opacity-transition"]).contains("duration"))
        let line = try #require(try Encoded.json(MapboxCountrySpec.lineLayer())["paint"] as? [String: Any])
        #expect(line["line-opacity"] as? Double == 0)
        #expect(MapboxCountrySpec.fadeSeconds > 0.2 && MapboxCountrySpec.fadeSeconds < 1)
    }

    @Test func lockedIsTheAccountsLockPerCountry() {
        let states = MapboxCountrySpec.lockedStates(for: ["FR", "JP", "ES"], access: FakeAccess())
        #expect(states == ["FR": false, "JP": true, "ES": true])
        let fleet = MapboxCountrySpec.lockedStates(for: ["FR", "JP"], access: nil)
        #expect(fleet == ["FR": false, "JP": false], "no access: every country open")
    }

    /// An unlock sets one state, not 237.
    @Test func onlyAChangedLockIsSetAgain() {
        let applied = ["FR": false, "JP": true, "ES": true]
        let wanted = ["FR": false, "JP": false, "ES": true]
        #expect(MapboxCountrySpec.stateChanges(from: applied, to: wanted) == ["JP": false])
        #expect(MapboxCountrySpec.stateChanges(from: [:], to: wanted) == wanted, "the first pass sets them all")
        #expect(MapboxCountrySpec.stateChanges(from: wanted, to: wanted).isEmpty)
    }
}

struct MapboxCountryLiftTests {
    typealias Step = MapboxLiftSlots.Step

    private static func firstTransition(in settings: [MapboxCountryLiftSpec.Setting]) -> [String: Double]? {
        settings.first { $0.property.hasSuffix("-transition") }?.value as? [String: Double]
    }

    @Test func aPickRisesAndTheNextOneRisesInTheOtherSlotWhileTheFirstFalls() {
        var slots = MapboxLiftSlots()
        #expect(slots.select("FR") == [Step(slot: .first, code: "FR")])
        #expect(slots.select("JP") == [Step(slot: .first, code: nil), Step(slot: .second, code: "JP")])
        #expect(slots.select("JP").isEmpty, "lifted already")
        #expect(slots.select(nil) == [Step(slot: .second, code: nil)])
        #expect(slots.select(nil).isEmpty)
        #expect(slots.select("ES") == [Step(slot: .first, code: "ES")])
    }

    @Test func aRebuiltStyleLiftsTheSelectedCountryAgain() {
        var slots = MapboxLiftSlots()
        _ = slots.select("FR")
        _ = slots.select("JP")
        #expect(slots.reset() == [Step(slot: .first, code: "JP")])
        var empty = MapboxLiftSlots()
        #expect(empty.reset().isEmpty)
    }

    /// The filter first, the transitions before the values they lead to.
    @Test func aRiseKeepsItsCountryThenFadesInTheShadowFillAndRim() throws {
        let settings = MapboxCountryLiftSpec.settings(.second, rising: "JP", animated: true)
        let filters = settings.prefix(3)
        #expect(filters.allSatisfy { $0.property == "filter" })
        #expect(filters.map(\.layerID) == [
            MapboxCountryLiftSpec.shadowLayerID(.second),
            MapboxCountryLiftSpec.fillLayerID(.second),
            MapboxCountryLiftSpec.rimLayerID(.second),
        ])
        let kept = Encoded.text(filters.first?.value)
        #expect(kept.contains("JP"))
        let properties = settings.map(\.property)
        let lastTransition = try #require(properties.lastIndex { $0.hasSuffix("-transition") })
        let firstValue = try #require(properties.firstIndex { $0.hasSuffix("-opacity") || $0 == "line-translate" })
        #expect(lastTransition < firstValue)
        let transition = try #require(Self.firstTransition(in: settings))
        #expect(transition["duration"] == MapboxCountryLift.riseSeconds * 1000)
        let shadow = MapboxCountryLiftSpec.shadowLayerID(.second)
        let opacity = settings.first { $0.layerID == shadow && $0.property == "line-opacity" }?.value as? Double
        #expect(opacity == MapboxCountryLift.shadowOpacity)
        let drop = settings.first { $0.layerID == shadow && $0.property == "line-translate" }?.value as? [Double]
        #expect(drop == [0, MapboxCountryLift.shadowDrop])
        let rim = MapboxCountryLiftSpec.rimLayerID(.second)
        #expect(settings.first { $0.layerID == rim && $0.property == "line-opacity" }?.value as? Double == 1)
    }

    @Test func aFallFadesOutFasterAndKeepsItsFilter() throws {
        let settings = MapboxCountryLiftSpec.settings(.first, rising: nil, animated: true)
        #expect(!settings.contains { $0.property == "filter" })
        let transition = try #require(Self.firstTransition(in: settings))
        #expect(transition["duration"] == MapboxCountryLift.fallSeconds * 1000)
        let values = settings.filter { $0.property.hasSuffix("-opacity") }.compactMap { $0.value as? Double }
        #expect(values.count == 3 && values.allSatisfy { $0 == 0 })
    }

    @Test func anUnanimatedStepIsStamped() {
        let settings = MapboxCountryLiftSpec.settings(.first, rising: "FR", animated: false)
        let durations = settings.compactMap { ($0.value as? [String: Double])?["duration"] }
        #expect(durations.count == 4 && durations.allSatisfy { $0 == 0 })
    }

    /// The approximated shadow: a wide blurred dark line pushed down the
    /// screen, under the fill and the white rim, the rim as it reads.
    @Test func theLiftsLayersAreABlurredShadowAFillAndARim() throws {
        let layers = MapboxCountryLiftSpec.layers(.first)
        #expect(layers.count == 3)
        let shadow = try Encoded.json(try #require(layers[0] as? LineLayer))
        let shadowPaint = try #require(shadow["paint"] as? [String: Any])
        #expect(shadowPaint["line-blur"] as? Double == MapboxCountryLift.shadowBlur)
        #expect(shadowPaint["line-width"] as? Double == MapboxCountryLift.shadowWidth)
        #expect(shadowPaint["line-translate-anchor"] as? String == "viewport")
        #expect(shadowPaint["line-opacity"] as? Double == 0, "faded out until a pick")
        let fill = try Encoded.json(try #require(layers[1] as? FillLayer))
        let fillPaint = try #require(fill["paint"] as? [String: Any])
        #expect(Encoded.text(fillPaint["fill-color"]).contains("locked"))
        let rim = try Encoded.json(try #require(layers[2] as? LineLayer))
        let rimPaint = try #require(rim["paint"] as? [String: Any])
        let rimWidth = rimPaint["line-width"] as? Double
        #expect(rimWidth == 1.5 * MapboxCountrySpec.strokeScale, "the 1.5 pt rim, as drawn")
        for layer in [shadow, fill, rim] {
            #expect(layer["slot"] == nil, "above the labels")
        }
    }

    /// The filter a layer is made with and the one set at run time say the
    /// same thing.
    @Test func theFilterIsTheSameMadeOrSet() throws {
        let encoded = try JSONEncoder().encode(try #require(MapboxCountryLiftSpec.filter(code: "IT")))
        let made = try #require(try JSONSerialization.jsonObject(with: encoded) as? NSArray)
        #expect(made.isEqual(to: MapboxCountryLiftSpec.filterJSON(code: "IT")))
    }
}

/// An empty country wears nothing on the map (#2729): the round flag, its
/// lock, its layer, its source, its pictures and its log are gone from the
/// code, not hidden — so nothing of them can reach the style.
struct NoEmptyCountryDiscTests {
    private static var mapsSources: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // MapsTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // Maps
            .appendingPathComponent("Sources")
    }

    @Test func theDiscsCodeIsGone() throws {
        let gone = [
            "country-flags", "country-flag-", "MapboxCountryFlags", "MapboxCountryFlagSpec", "CountryFlagRules",
            "CountryFlagChoice", "CountryFlagDiscView", "maps-flag-log", "flagTapped", "case flag(",
        ]
        var scanned = 0
        var found: [String] = []
        let enumerator = FileManager.default.enumerator(at: Self.mapsSources, includingPropertiesForKeys: nil)
        while let url = enumerator?.nextObject() as? URL {
            guard url.pathExtension == "swift" else { continue }
            scanned += 1
            let text = try String(contentsOf: url, encoding: .utf8)
            found += gone.filter { text.contains($0) }.map { "\(url.lastPathComponent): \($0)" }
        }
        #expect(scanned > 50, "the scan found no source: \(Self.mapsSources.path)")
        #expect(found.isEmpty, "the empty country's disc is back: \(found)")
    }
}
