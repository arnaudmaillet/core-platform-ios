import CoreContracts
import CoreModels
import Foundation
import Testing
@testable import CoreNetworking

/// A post's map level on the wire (#3100): one undeclared field beside the
/// message's own point, and nothing at all from a server that keeps none.
struct PostPlaceWireTests {
    private let paris = PostPlaceArea(
        id: "city:paris", kind: .city, name: "Paris & co + more", countryCode: "FR", latitude: 48.8566, longitude: 2.3522
    )

    @Test func everyLevelRidesACreateRequest() throws {
        for level in PostPlacePrecision.allCases {
            var request = Post_V1_CreatePostRequest()
            request.caption = "Here"
            PostPlaceWire.write(level, to: &request)
            let decoded = try Post_V1_CreatePostRequest(serializedBytes: try request.serializedData())
            #expect(PostPlaceWire.level(in: decoded) == level)
            #expect(decoded.caption == "Here" && !decoded.hasLocation)
        }
    }

    @Test func aRequestAsksForItsExactPlaceToWait() {
        var request = Post_V1_CreatePostRequest()
        #expect(!PostPlaceWire.waitsForDeparture(in: request))
        PostPlaceWire.write(.precise, waitsForDeparture: true, to: &request)
        #expect(PostPlaceWire.waitsForDeparture(in: request) && PostPlaceWire.level(in: request) == .precise)
    }

    @Test func aPinSaysWhichCityItStandsFor() throws {
        var pin = GeoDiscovery_V1_RadarPin()
        pin.postID = "p"
        PostPlaceWire.write(.city, area: paris, to: &pin)
        let decoded = try GeoDiscovery_V1_RadarPin(serializedBytes: try pin.serializedData())
        #expect(PostPlaceWire.level(in: decoded) == .city)
        #expect(PostPlaceWire.area(in: decoded, latitude: 48.8566, longitude: 2.3522) == paris)
    }

    @Test func aPostAtAPointStandsForNoArea() {
        var pin = GeoDiscovery_V1_RadarPin()
        #expect(PostPlaceWire.level(in: pin) == nil, "a server with no levels")
        PostPlaceWire.write(.neighbourhood, to: &pin)
        #expect(PostPlaceWire.level(in: pin) == .neighbourhood)
        #expect(PostPlaceWire.area(in: pin, latitude: 1, longitude: 2) == nil)
    }
}
