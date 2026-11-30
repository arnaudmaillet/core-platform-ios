import CoreLocation
import Foundation
import MapKit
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

/// A fleet-like access: France open, every other country locked; Spain and
/// Brazil have posts.
private final class FakeAccess: CountryAccess {
    let homeCountry: String? = "FR"
    let gems = 0
    func isUnlocked(_ code: String) -> Bool { code == "FR" }
    func standing(of code: String) -> CountryStanding? { nil }
    func standings() -> [CountryStanding] { [] }
    func unlock(_ code: String) async -> CountryUnlockOutcome { .unknownCountry }
    func hasPosts(in code: String) -> Bool { code == "ES" || code == "BR" }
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
    @Test func aCountrysFeatureIsItsOutlineUnderItsCode() throws {
        let france = try #require(CountryAtlas.shared.country(code: "FR"))
        let encoded = try Encoded.json(MapboxCountrySpec.feature(for: france))
        #expect(encoded["id"] as? String == "FR")
        let properties = try #require(encoded["properties"] as? [String: Any])
        #expect(properties["code"] as? String == "FR")
        let geometry = try #require(encoded["geometry"] as? [String: Any])
        #expect(geometry["type"] as? String == "MultiPolygon")
        let polygons = try #require(geometry["coordinates"] as? [Any])
        #expect(polygons.count == france.polygons.count, "mainland, Corsica, the overseas pieces")
    }

    @Test func everyCountryIsOneFeature() {
        let countries = CountryAtlas.shared.countries
        let collection = MapboxCountrySpec.features(for: countries)
        #expect(collection.features.count == countries.count)
        let ids = Set(collection.features.compactMap { feature -> String? in
            guard case .string(let id)? = feature.identifier else { return nil }
            return id
        })
        #expect(ids.count == countries.count)
    }

    /// Over the roads, under the labels (MapKit's `.aboveRoads`), the shade
    /// and the border read `locked` from the feature state, unlit by night.
    @Test func theBordersReadLockedFromTheFeatureStateInTheMiddleSlot() throws {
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
        let lineColor = Encoded.text(linePaint["line-color"])
        #expect(lineColor.contains("feature-state") && lineColor.contains("locked"))
        #expect(linePaint["line-width"] as? Double == 1 * MapboxCountrySpec.mapKitStrokeScale, "MapKit's 1, as drawn")
        #expect(linePaint["line-emissive-strength"] as? Double == 1)
    }

    @Test func theSourceKeysItsFeaturesByTheirCode() throws {
        let source = try Encoded.json(MapboxCountrySpec.source())
        #expect(source["promoteId"] as? String == "code")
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
    /// screen, under the fill and the white rim; MapKit's rim as it reads.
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
        #expect(rimWidth == 1.5 * MapboxCountrySpec.mapKitStrokeScale, "MapKit's 1.5, as drawn")
        for layer in [shadow, fill, rim] {
            #expect(layer["slot"] == nil, "above the labels")
        }
    }

    /// The filter a layer is made with and the one set at run time say the
    /// same thing.
    @Test func theFilterIsTheSameMadeOrSet() throws {
        let encoded = try JSONEncoder().encode(MapboxCountryLiftSpec.filter(code: "IT"))
        let made = try #require(try JSONSerialization.jsonObject(with: encoded) as? NSArray)
        #expect(made.isEqual(to: MapboxCountryLiftSpec.filterJSON(code: "IT")))
    }
}

@MainActor
struct MapboxCountryFlagSpecTests {
    private let rules = CountryFlagRules(countries: CountryAtlas.shared.countries)

    private func key(_ code: String) throws -> Double {
        let country = try #require(CountryAtlas.shared.country(code: code))
        let choice = try #require(rules.flag(for: country, access: nil, countriesWithMarkers: []))
        return MapboxCountryFlagSpec.sortKey(rank: choice.rank, populationRank: rules.populationRanks[code] ?? 0)
    }

    /// The old ties trap: Mapbox places the lowest key first, so the big
    /// countries win their place over the micro-states next to them.
    @Test func germanySpainAndItalyArePlacedBeforeMonacoAndTheVatican() throws {
        let big = try ["DE", "ES", "IT"].map(key)
        let micro = try ["MC", "VA", "SM"].map(key)
        #expect(try #require(big.max()) < (try #require(micro.min())))
        // MapKit's priority tied every rank past 239 at its floor; the sort
        // key never ties.
        let priority = CountryFlagAnnotationView.priority(forRank:)
        #expect(priority(240) == priority(300))
        #expect(MapboxCountryFlagSpec.sortKey(rank: 240, populationRank: 1)
                != MapboxCountryFlagSpec.sortKey(rank: 300, populationRank: 1))
    }

    @Test func theSortKeyIsTheRankAndPopulationBreaksATie() {
        let key = MapboxCountryFlagSpec.sortKey(rank:populationRank:)
        #expect(key(4, 200) < key(5, 1), "the rank first")
        #expect(key(237, 3) < key(237, 90), "then the population")
        #expect(key(7, 9_999).rounded(.down) == 7, "never past the next rank")
    }

    @Test func aDiscsFeatureCarriesItsCodePictureAndOrder() throws {
        let japan = try #require(CountryAtlas.shared.country(code: "JP"))
        let feature = MapboxCountryFlagSpec.feature(
            code: "JP", coordinate: japan.label,
            choice: CountryFlagChoice(isLocked: true, rank: 12), populationRank: 11
        )
        let encoded = try Encoded.json(feature)
        #expect(encoded["id"] as? String == "JP")
        let properties = try #require(encoded["properties"] as? [String: Any])
        #expect(properties["code"] as? String == "JP")
        #expect(properties["icon"] as? String == "country-flag-JP-locked")
        #expect(properties["rank"] as? Double == MapboxCountryFlagSpec.sortKey(rank: 12, populationRank: 11))
        let geometry = try #require(encoded["geometry"] as? [String: Any])
        #expect(geometry["coordinates"] as? [Double] == [japan.label.longitude, japan.label.latitude])
    }

    @Test func eachLockHasItsOwnPicture() {
        #expect(MapboxCountryFlagSpec.imageID(code: "JP", isLocked: false) == "country-flag-JP")
        #expect(MapboxCountryFlagSpec.imageID(code: "JP", isLocked: true) == "country-flag-JP-locked")
    }

    /// Mapbox's placement thins them by the key, with MapKit's room round each.
    @Test func theFlagsCollideAndArePlacedByTheirKey() throws {
        let layer = try Encoded.json(MapboxCountryFlagSpec.layer())
        let layout = try #require(layer["layout"] as? [String: Any])
        #expect(layout["icon-allow-overlap"] as? Bool == false)
        #expect(layout["icon-ignore-placement"] as? Bool == false)
        #expect(Encoded.text(layout["symbol-sort-key"]).contains("rank"))
        #expect(layout["icon-padding"] as? Double == MapboxCountryFlagSpec.collisionPadding)
        #expect(MapboxCountryFlagSpec.collisionPadding > 0)
        #expect(layer["slot"] == nil)
    }

    /// No disc for a country a post marker stands for, nor one with posts;
    /// locked or open as the account has it.
    @Test func onlyAnEmptyCountryWithoutAMarkerWearsADisc() throws {
        let atlas = CountryAtlas.shared
        let access = FakeAccess()
        let france = try #require(atlas.country(code: "FR"))
        let japan = try #require(atlas.country(code: "JP"))
        let spain = try #require(atlas.country(code: "ES"))
        #expect(rules.flag(for: france, access: access, countriesWithMarkers: ["FR"]) == nil)
        #expect(rules.flag(for: france, access: access, countriesWithMarkers: [])?.isLocked == false)
        #expect(rules.flag(for: japan, access: access, countriesWithMarkers: ["FR"])?.isLocked == true)
        #expect(rules.flag(for: spain, access: access, countriesWithMarkers: []) == nil, "it has posts")
    }
}
