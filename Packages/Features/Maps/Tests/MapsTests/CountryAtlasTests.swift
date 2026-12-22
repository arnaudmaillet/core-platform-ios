import CoreLocation
import Testing
@testable import Maps

/// The borders the map draws and unlocks: which country a point is in.
struct CountryAtlasTests {
    private let atlas = CountryAtlas.shared

    @Test func theAtlasIsBundled() {
        #expect(atlas.countries.count > 200, "only \(atlas.countries.count) countries loaded")
        #expect(atlas.country(code: "fr")?.name == "France")
    }

    @Test func aCityIsInItsCountry() {
        let cases: [(String, Double, Double)] = [
            ("FR", 48.8566, 2.3522),     // Paris
            ("GB", 51.5074, -0.1278),    // London
            ("US", 41.8781, -87.6298),   // Chicago (1:50m does not carve Manhattan)
            ("JP", 35.6762, 139.6503),   // Tokyo
            ("BR", -23.5505, -46.6333),  // São Paulo
            ("AU", -33.8688, 151.2093),  // Sydney
        ]
        for (code, lat, lon) in cases {
            let found = atlas.country(containing: CLLocationCoordinate2D(latitude: lat, longitude: lon))
            #expect(found?.code == code, "(\(lat), \(lon)) is \(found?.code ?? "nowhere"), not \(code)")
        }
    }

    @Test func theOpenSeaIsNoCountry() {
        #expect(atlas.country(containing: CLLocationCoordinate2D(latitude: 35, longitude: -40)) == nil)
    }

    /// A post just off a coast is that coast's country; the open sea is no
    /// country's.
    @Test func anOffshorePostBelongsToTheNearestCoast() {
        let offBarcelona = CLLocationCoordinate2D(latitude: 41.30, longitude: 2.30)
        #expect(atlas.country(containing: offBarcelona) == nil, "the fixture should be at sea")
        #expect(atlas.country(owning: offBarcelona)?.code == "ES")
        #expect(atlas.country(owning: CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522))?.code == "FR")
        #expect(atlas.country(owning: CLLocationCoordinate2D(latitude: 35, longitude: -40)) == nil)
    }

    // MARK: Disputed areas (#2772)

    @Test func theDisputedAreasAreBundled() {
        #expect(atlas.disputedAreas.count >= 20, "only \(atlas.disputedAreas.count) disputed areas loaded")
        #expect(atlas.disputedAreas.contains { $0.name == "Crimea" })
    }

    /// A post inside a disputed area is nobody's, whichever country's outline
    /// the atlas also draws around it.
    @Test func aPostInADisputedAreaBelongsToNoCountry() {
        let cases: [(String, Double, Double)] = [
            ("Crimea", 44.95, 34.10),             // Simferopol
            ("W. Sahara", 27.15, -13.20),         // Laayoune
            ("Jammu and Kashmir", 34.08, 74.80),  // Srinagar
            ("Abkhazia", 43.00, 41.02),           // Sukhumi
            ("N. Cyprus", 35.34, 33.32),          // Kyrenia
        ]
        for (name, lat, lon) in cases {
            let point = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            #expect(atlas.isDisputed(point), "\(name) should be disputed")
            #expect(atlas.country(owning: point) == nil, "a post in \(name) belongs to \(atlas.country(owning: point)?.code ?? "")")
        }
    }

    /// Just off a disputed coast is the area's, so nobody's; a harbour off an
    /// undisputed coast keeps its country.
    @Test func aPostOffADisputedCoastBelongsToNoCountry() {
        let offSevastopol = CLLocationCoordinate2D(latitude: 44.50, longitude: 33.35)
        #expect(atlas.country(containing: offSevastopol) == nil, "the fixture should be at sea")
        #expect(atlas.country(owning: offSevastopol) == nil)
        let offBarcelona = CLLocationCoordinate2D(latitude: 41.30, longitude: 2.30)
        #expect(atlas.country(owning: offBarcelona)?.code == "ES")
    }

    /// Outside the disputed areas nothing changes.
    @Test func theUndisputedNeighboursKeepTheirPosts() {
        let cases: [(String, Double, Double)] = [
            ("UA", 50.45, 30.52),   // Kyiv
            ("MA", 33.57, -7.59),   // Casablanca
            ("IN", 28.61, 77.21),   // Delhi
            ("GE", 41.72, 44.79),   // Tbilisi
            ("CY", 34.68, 33.04),   // Limassol
        ]
        for (code, lat, lon) in cases {
            let point = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            #expect(!atlas.isDisputed(point))
            #expect(atlas.country(owning: point)?.code == code, "(\(lat), \(lon)) is \(atlas.country(owning: point)?.code ?? "nobody's")")
        }
    }

    /// Every disputed area lists the countries around it, so a post there
    /// opens once any of them is unlocked — never for free.
    @Test func everyDisputedAreaHasItsNeighbours() {
        let byName = Dictionary(uniqueKeysWithValues: atlas.disputedAreas.map { ($0.name, Set($0.neighbours)) })
        #expect(byName["Crimea"] == ["RU", "UA"])
        #expect(byName["Jammu and Kashmir"]?.isSuperset(of: ["IN", "PK"]) == true)
        #expect(byName["Abkhazia"]?.isSuperset(of: ["GE", "RU"]) == true)
        #expect(byName["Kuril Is."] == ["JP", "RU"], "Japan added by hand, across the sea")
        let lonely = atlas.disputedAreas.filter(\.neighbours.isEmpty).map(\.name)
        #expect(lonely.isEmpty, "areas no unlock could ever open: \(lonely)")
        let codes = Set(atlas.countries.map(\.code))
        #expect(atlas.disputedAreas.allSatisfy { Set($0.neighbours).isSubset(of: codes) })
    }

    /// A post's territory: its country, a disputed area with its neighbours,
    /// or nowhere; a disputed area's post opens once ANY neighbour is unlocked.
    @Test func aDisputedPostOpensWithAnyNeighbour() {
        let simferopol = CLLocationCoordinate2D(latitude: 44.95, longitude: 34.10)
        let territory = atlas.territory(of: simferopol)
        guard case .disputed(let neighbours) = territory else {
            Issue.record("Simferopol is \(territory)")
            return
        }
        #expect(Set(neighbours) == ["RU", "UA"])
        #expect(territory.countryCode == "", "it offers no country")
        #expect(!territory.isOpen { _ in false }, "locked while every neighbour is")
        #expect(territory.isOpen { $0 == "UA" })
        #expect(territory.isOpen { $0 == "RU" })
        #expect(atlas.territory(of: CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)) == .country("FR"))
        #expect(atlas.territory(of: CLLocationCoordinate2D(latitude: 35, longitude: -40)) == .nowhere)
        #expect(PostTerritory.nowhere.isOpen { _ in false })
        #expect(PostTerritory.disputed(neighbours: []).isOpen { _ in false }, "no neighbour: nothing could open it")
    }

    /// The label point is where the rank annotation stands: it must be inside.
    @Test func everyLabelPointIsInsideItsCountry() {
        let outside = atlas.countries.filter { !$0.contains($0.label) }.map(\.code)
        #expect(outside.isEmpty, "label points outside their country: \(outside)")
    }

    /// "Show on map" frames the mainland: France's overseas pieces (Guiana,
    /// Réunion) would frame half the planet.
    @Test func theMainlandLeavesTheOverseasPiecesOut() throws {
        let france = try #require(atlas.country(code: "FR"))
        #expect(france.bounds.minLon < -50, "the atlas's France should carry Guiana")
        let mainland = france.mainlandBounds
        #expect(mainland.minLon > -6 && mainland.maxLon < 10, "\(mainland)")
        #expect(mainland.minLat > 41 && mainland.maxLat < 52, "\(mainland)")
    }

    @Test func aFlagIsTheRegionalIndicatorPair() {
        #expect(atlas.country(code: "FR")?.flag == "🇫🇷")
    }

    /// A post at Country level stands at its country's label (#3100): a point
    /// that is its own country's again, or the server would file it next door.
    @Test func aCountrysPostAreaIsInThatCountry() throws {
        for country in atlas.countries {
            // Two countries never own a place: the Vatican is Italy's outline
            // too, and Western Sahara is a disputed area. No post is theirs.
            guard let area = atlas.postArea(latitude: country.label.latitude, longitude: country.label.longitude),
                  area.countryCode == country.code else {
                #expect(["VA", "EH"].contains(country.code), "\(country.name) stands outside itself")
                continue
            }
            #expect(area.name == country.name)
        }
        let france = try #require(atlas.postArea(latitude: 48.8349, longitude: 2.3814))
        #expect(france.id == "country:fr" && france.name == "France" && france.kind == .country)
        #expect(france.latitude == atlas.country(code: "FR")?.label.latitude)
        #expect(atlas.postArea(latitude: 35, longitude: -40) == nil, "the open sea")
        #expect(atlas.postArea(latitude: 44.9521, longitude: 34.1024) == nil, "a disputed area")
    }
}
