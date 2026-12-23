import Foundation
import Testing
@testable import CoreModels

/// What may be sent for a post's place (#3100): the five levels, the ceilings
/// above the author's choice, what the server can hold, and the only point
/// each level ever gives.
struct PostPlaceRulesTests {
    private static let paris = PostPlaceArea(
        id: "city:paris", kind: .city, name: "Paris", countryCode: "FR", latitude: 48.8566, longitude: 2.3522
    )
    private static let versailles = PostPlaceArea(
        id: "city:versailles", kind: .city, name: "Versailles", countryCode: "FR", latitude: 48.8049, longitude: 2.1204
    )
    private static let france = PostPlaceArea(
        id: "country:fr", kind: .country, name: "France", countryCode: "FR", latitude: 46.70, longitude: 2.55
    )
    /// France north of the 42nd parallel, and nothing else.
    private static let areas = PostPlaceAreas(cities: [paris, versailles]) { latitude, _ in
        (42...51).contains(latitude) ? france : nil
    }
    private static let gate = PostPlace(name: "Skatepark de Bercy", latitude: 48.8349, longitude: 2.3814)

    private func rules(
        isMinor: Bool = false, isCityLevel: Bool = false, isGhost: Bool = false, keepsLevels: Bool = true
    ) -> PostPlaceRules {
        PostPlaceRules(
            isMinor: isMinor, isCityLevel: isCityLevel, isGhost: isGhost, serverKeepsLevels: keepsLevels
        )
    }

    /// Metres between two points (haversine).
    private func metres(
        _ from: (latitude: Double, longitude: Double), _ to: (latitude: Double, longitude: Double)
    ) -> Double {
        let dLat = (to.latitude - from.latitude) * .pi / 180
        let dLng = (to.longitude - from.longitude) * .pi / 180
        let latitudes = cos(from.latitude * .pi / 180) * cos(to.latitude * .pi / 180)
        let haversine = sin(dLat / 2) * sin(dLat / 2) + latitudes * sin(dLng / 2) * sin(dLng / 2)
        return 2 * 6_371_000.0 * asin(min(1, haversine.squareRoot()))
    }

    // MARK: - The levels

    @Test func theLevelsRunFromTheFinestToNone() {
        let levels = PostPlacePrecision.allCases
        #expect(levels == [.precise, .neighbourhood, .city, .country, .offMap])
        for (index, level) in levels.enumerated() {
            for (other, against) in levels.enumerated() {
                #expect(level.isFiner(than: against) == (index < other), "\(level) against \(against)")
            }
        }
        #expect(PostPlacePrecision.standard == .neighbourhood)
        #expect(PostPlaceChoice().level == .neighbourhood && PostPlaceChoice().place == nil)
    }

    @Test func aCityOrACountryShowsOnlyAtItsScale() {
        for level in [PostPlacePrecision.precise, .neighbourhood] {
            #expect(level.isShown(latitudeSpan: 0.001) && level.isShown(latitudeSpan: 170))
        }
        #expect(!PostPlacePrecision.city.isShown(latitudeSpan: 0.1), "a city's post in a street")
        #expect(PostPlacePrecision.city.isShown(latitudeSpan: 0.3) && PostPlacePrecision.city.isShown(latitudeSpan: 170))
        #expect(!PostPlacePrecision.country.isShown(latitudeSpan: 0.5), "a country's post in a city")
        #expect(PostPlacePrecision.country.isShown(latitudeSpan: 9))
        #expect(!PostPlacePrecision.offMap.isShown(latitudeSpan: 170))
    }

    // MARK: - The ceilings

    @Test func withNoCeilingTheAuthorGetsWhatTheyChose() {
        for level in PostPlacePrecision.allCases {
            #expect(rules().published(level) == level)
            #expect(rules().cap(on: level) == nil)
        }
    }

    @Test func under18PreciseIsANeighbourhoodAndTheRestIsTheirs() {
        let teen = rules(isMinor: true)
        #expect(teen.published(.precise) == .neighbourhood && teen.cap(on: .precise) == .under18)
        for level in PostPlacePrecision.allCases.dropFirst() {
            #expect(teen.published(level) == level && teen.cap(on: level) == nil, "\(level)")
        }
    }

    @Test func aCityLevelProfileSendsNothingFinerThanACity() {
        let city = rules(isCityLevel: true)
        #expect(city.published(.precise) == .city && city.published(.neighbourhood) == .city)
        #expect(city.cap(on: .neighbourhood) == .cityLevel)
        #expect(city.published(.country) == .country && city.published(.offMap) == .offMap)
        // The strictest ceiling is the one said.
        #expect(rules(isMinor: true, isCityLevel: true).cap(on: .precise) == .cityLevel)
    }

    @Test func ghostModeSendsNoPlaceAtAnyLevel() {
        let ghost = rules(isGhost: true)
        for level in PostPlacePrecision.allCases {
            #expect(ghost.published(level) == .offMap)
            #expect(ghost.sent(PostPlaceChoice(place: Self.gate, level: level), in: Self.areas) == nil)
        }
        #expect(ghost.cap(on: .country) == .ghostMode && ghost.cap(on: .offMap) == nil)
    }

    // MARK: - A server that holds a bare point

    @Test func aServerWithoutLevelsIsOfferedThreeAndNeverSentAFinerOne() {
        let today = rules(keepsLevels: false)
        #expect(today.offered == [.precise, .neighbourhood, .offMap])
        #expect(rules().offered == PostPlacePrecision.allCases)
        // Never as a point: it would show on a street.
        #expect(today.published(.city) == .offMap && today.published(.country) == .offMap)
        #expect(today.published(.precise) == .precise && today.published(.neighbourhood) == .neighbourhood)
        // A City Level profile's post has no level left there.
        #expect(rules(isCityLevel: true, keepsLevels: false).published(.neighbourhood) == .offMap)
    }

    // MARK: - The point sent

    @Test func eachLevelGivesOnlyItsOwnPoint() throws {
        func sent(_ level: PostPlacePrecision) -> PostPlacePoint? {
            rules().sent(PostPlaceChoice(place: Self.gate, level: level), in: Self.areas)
        }
        let precise = try #require(sent(.precise))
        #expect(precise.latitude == Self.gate.latitude && precise.longitude == Self.gate.longitude)
        let around = try #require(sent(.neighbourhood))
        #expect(abs(around.latitude - 48.83) < 1e-9 && abs(around.longitude - 2.395318040012) < 1e-9)
        #expect(precise.area == nil && around.area == nil)
        let city = try #require(sent(.city))
        #expect(city.area == Self.paris)
        #expect(city.latitude == Self.paris.latitude && city.longitude == Self.paris.longitude)
        let country = try #require(sent(.country))
        #expect(country.area == Self.france)
        #expect(country.latitude == Self.france.latitude && country.longitude == Self.france.longitude)
        #expect(sent(.offMap) == nil)
        #expect(rules().sent(PostPlaceChoice(), in: Self.areas) == nil, "a post with no place known")
    }

    /// Where the post was made cannot be told from a level's point: every
    /// place of a city, or of a country, gives the same one.
    @Test func everyPlaceOfACityOrACountryGivesTheSamePoint() {
        for level in [PostPlacePrecision.city, .country] {
            let points = [(48.8349, 2.3814), (48.8867, 2.3431), (48.8584, 2.2945)].map {
                Self.areas.point(latitude: $0.0, longitude: $0.1, at: level)
            }
            #expect(points[0] != nil && points.allSatisfy { $0 == points[0] })
        }
    }

    /// A level asked again of its own answer changes nothing: what the server
    /// makes of the point it was sent.
    @Test func aLevelsPointIsItsOwn() throws {
        for place in [(48.8349, 2.3814), (44.2045, 5.9431)] {
            for level in PostPlacePrecision.allCases where level != .offMap {
                let once = try #require(Self.areas.point(latitude: place.0, longitude: place.1, at: level))
                let twice = Self.areas.point(latitude: once.latitude, longitude: once.longitude, at: level)
                #expect(once == twice, "\(place) at \(level)")
            }
        }
    }

    // MARK: - A small town

    /// Saint-Geniez, Alpes-de-Haute-Provence, and its neighbour: neither
    /// their point nor their name, one area for both.
    @Test func aVillageAtCityLevelIsAnAreaNeverItsOwnPoint() throws {
        let village = (latitude: 44.2045, longitude: 5.9431)
        let sent = try #require(rules().sent(
            PostPlaceChoice(place: PostPlace(name: "Saint-Geniez", latitude: 44.2045, longitude: 5.9431), level: .city),
            in: Self.areas
        ))
        #expect(sent.area?.name == nil, "a village named")
        #expect(sent.area?.countryCode == "FR")
        #expect(metres(village, (sent.latitude, sent.longitude)) > 1_000)
        let neighbour = Self.areas.city(latitude: 44.2380, longitude: 5.8100)
        #expect(neighbour == sent.area, "two villages of one area told apart")
    }

    @Test func theNearestOfTwoCitiesHoldsAPlace() {
        #expect(Self.areas.city(latitude: 48.8350, longitude: 2.2400) == Self.paris)
        #expect(Self.areas.city(latitude: 48.8010, longitude: 2.1300) == Self.versailles)
    }

    @Test func atSeaThereIsNoCountryToStandFor() {
        let sea = PostPlaceChoice(place: PostPlace(latitude: 35, longitude: -40), level: .country)
        #expect(rules().sent(sea, in: Self.areas) == nil, "off the map, never at its own point")
    }

    // MARK: - After I leave (#3104)

    @Test func anExactPlaceHeldBackIsNeverExactOnAServerThatCannotHoldIt() throws {
        let waiting = PostPlaceChoice(place: Self.gate, level: .precise, waitsForDeparture: true)
        #expect(rules().publishedLevel(of: waiting) == .precise && rules().waits(waiting))
        let today = rules(keepsLevels: false)
        #expect(today.publishedLevel(of: waiting) == .neighbourhood && !today.waits(waiting))
        let sent = try #require(today.sent(waiting, in: Self.areas))
        #expect(sent.level == .neighbourhood && sent.latitude != Self.gate.latitude)
        // Nothing to hold back at another level.
        #expect(!rules(isMinor: true).waits(waiting))
        #expect(!rules().waits(PostPlaceChoice(place: Self.gate, level: .city, waitsForDeparture: true)))
        let now = PostPlaceChoice(place: Self.gate, level: .precise)
        #expect(now.intentContent != waiting.intentContent)
    }

    @Test func aDraftKeptBeforeTheWaitStillOpens() throws {
        let kept = Data(#"{"level":"city"}"#.utf8)
        #expect(try JSONDecoder().decode(PostPlaceChoice.self, from: kept) == PostPlaceChoice(level: .city))
    }

    // MARK: - Drafts and retries

    @Test func aChoiceSurvivesADraft() throws {
        for level in PostPlacePrecision.allCases {
            let choice = PostPlaceChoice(place: Self.gate, level: level)
            let kept = try JSONDecoder().decode(PostPlaceChoice.self, from: JSONEncoder().encode(choice))
            #expect(kept == choice)
        }
    }

    @Test func anotherPlaceOrLevelIsAnotherPost() {
        let around = PostPlaceChoice(place: Self.gate)
        #expect(around.intentContent == PostPlaceChoice(place: Self.gate).intentContent)
        #expect(around.intentContent != PostPlaceChoice(place: Self.gate, level: .city).intentContent)
        #expect(around.intentContent != PostPlaceChoice(place: PostPlace(latitude: 1, longitude: 2)).intentContent)
        #expect(PostPlaceChoice(place: Self.gate, level: .offMap).intentContent.isEmpty)
        #expect(PostPlaceChoice().intentContent.isEmpty)
    }
}
