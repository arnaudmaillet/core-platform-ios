import CoreLocation
import Foundation
import Testing
@testable import Maps

// A place title at each seam (#2926, #2927, `-map-mvp`): the reader's words,
// the clock that keeps one title every 5 s and the last only, the places'
// names as the map's provider gives them.

struct MapSeamTests {
    let montmartre = MapArea(neighbourhood: "Montmartre", city: "Paris")
    let pigalle = MapArea(neighbourhood: "Pigalle", city: "Paris")
    let lyon = MapArea(neighbourhood: "Croix-Rousse", city: "Lyon")

    /// The first post from a new neighbourhood says where and how far; from
    /// a new city, the city alone; the same place, nothing. No counts.
    @Test func theReaderTitlesANewNeighbourhoodOrCityOnly() {
        #expect(MapSeam.readerTitle(from: pigalle, to: montmartre, metres: 640) == "→ Montmartre · 600 m")
        #expect(MapSeam.readerTitle(from: montmartre, to: lyon, metres: 392_000) == "→ Lyon")
        #expect(MapSeam.readerTitle(from: montmartre, to: montmartre, metres: 80) == nil)
        #expect(MapSeam.readerTitle(from: nil, to: montmartre, metres: 80) == nil)
    }

    @Test func aDistanceReadsInRoundWords() {
        #expect(MapSeam.distance(40) == "100 m")
        #expect(MapSeam.distance(949) == "900 m")
        #expect(MapSeam.distance(1_240) == "1.2 km")
        #expect(MapSeam.distance(12_400) == "12 km")
    }

    /// At most one title every 5 s; of those due meanwhile, the last only,
    /// once the window opens.
    @Test func oneTitleEveryFiveSecondsTheLastOnly() {
        var clock = MapSeamClock()
        let start = Date(timeIntervalSince1970: 1_000)
        #expect(clock.offer("Pigalle", now: start) == .show)
        let window = start.addingTimeInterval(5)
        #expect(clock.offer("Montmartre", now: start.addingTimeInterval(1)) == .wait(until: window))
        #expect(clock.offer("Abbesses", now: start.addingTimeInterval(2)) == .wait(until: window))
        #expect(clock.due(now: start.addingTimeInterval(4)) == nil)
        #expect(clock.due(now: start.addingTimeInterval(5)) == "Abbesses")
        #expect(clock.due(now: start.addingTimeInterval(11)) == nil)
        #expect(clock.offer("Lyon", now: start.addingTimeInterval(11)) == .show)
    }

    /// A viewer who moved on withdraws the title waiting.
    @Test func aWithdrawnTitleNeverShows() {
        var clock = MapSeamClock()
        let start = Date(timeIntervalSince1970: 1_000)
        _ = clock.offer("Pigalle", now: start)
        _ = clock.offer("Montmartre", now: start.addingTimeInterval(1))
        clock.withdraw()
        #expect(clock.due(now: start.addingTimeInterval(6)) == nil)
    }

    /// VoiceOver hears the place, not the arrow.
    @Test func voiceOverAnnouncesThePlace() {
        #expect(MapSeamTitleView.spoken("→ Montmartre · 600 m") == "Montmartre · 600 m")
        #expect(MapSeamTitleView.spoken("Lyon") == "Lyon")
    }
}

struct MapboxAreaNamerTests {
    /// The neighbourhood (else the locality) and the place, from the first
    /// feature's context.
    @Test func anAnswerNamesTheNeighbourhoodAndTheCity() throws {
        let json = """
        {"features": [{"properties": {"feature_type": "address", "name": "12 Rue Lepic",
          "context": {"neighborhood": {"name": "Montmartre"}, "locality": {"name": "18e Arrondissement"},
                      "place": {"name": "Paris"}}}}]}
        """
        #expect(MapboxAreaNamer.parse(Data(json.utf8)) == MapArea(neighbourhood: "Montmartre", city: "Paris"))
        let locality = """
        {"features": [{"properties": {"feature_type": "street", "name": "Rue X",
          "context": {"locality": {"name": "9e Arrondissement"}, "place": {"name": "Paris"}}}}]}
        """
        let ninth = MapArea(neighbourhood: "9e Arrondissement", city: "Paris")
        #expect(MapboxAreaNamer.parse(Data(locality.utf8)) == ninth)
        #expect(MapboxAreaNamer.parse(Data(#"{"features": []}"#.utf8)) == nil)
    }

    @Test func theRequestAsksTheReverseGeocoderAtThePoint() throws {
        let url = try #require(MapboxAreaNamer.url(
            for: CLLocationCoordinate2D(latitude: 48.88672, longitude: 2.34312), token: "pk.test", language: "fr"
        ))
        #expect(url.absoluteString.hasPrefix("https://api.mapbox.com/search/geocode/v6/reverse?"))
        #expect(url.absoluteString.contains("longitude=2.34312") && url.absoluteString.contains("latitude=48.88672"))
        #expect(url.absoluteString.contains("language=fr"))
        // Two points 100 m apart share an answer.
        #expect(MapboxAreaNamer.key(of: CLLocationCoordinate2D(latitude: 48.8867, longitude: 2.3431))
            == MapboxAreaNamer.key(of: CLLocationCoordinate2D(latitude: 48.8868, longitude: 2.3432)))
    }
}
