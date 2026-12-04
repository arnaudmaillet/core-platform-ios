import CoreNavigation
import CoreStorage
import Foundation
import Testing
@testable import Maps

/// The places added to the map's favourites from their page (#1598, #2703):
/// the page's button toggles them in the one favourites list
/// (`MapFavoritesStoreTests` pins the list), and each is a pill after the
/// people that flies the map to its place.
@MainActor
struct MapDockedPlacesTests {
    private func makeSuite() -> UserDefaults {
        // A suite per test: the runner is parallel.
        let suite = "maps-docked-places-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    private static let parisLink = PlaceLink.city(latitude: 48.8566, longitude: 2.3522, name: "Paris", countryCode: "FR")
    private static let paris = MapFavoritePlace(url: parisLink.url!.absoluteString, name: "Paris")
    private static let spain = MapFavoritePlace(
        url: PlaceLink.country(code: "ES").url!.absoluteString, name: "Spain"
    )

    /// The page's button is the favourites' toggle, keyed by the place's
    /// public link.
    @Test func thePagesButtonTogglesTheFavourite() {
        let defaults = makeSuite()
        let pin = MapsFeatureBuilder.dockPin(
            for: Self.spain, store: MapFavoritesStore(defaults: defaults, scope: StorageScope())
        )
        #expect(!pin.isFollowing())
        #expect(pin.toggle())
        // The map's own store reads the page's write.
        #expect(MapFavoritesStore(defaults: defaults, scope: StorageScope()).items == [.place(Self.spain)])
        #expect(pin.isFollowing())
        #expect(!pin.toggle())
        #expect(MapFavoritesStore(defaults: defaults, scope: StorageScope()).items.isEmpty)
    }

    /// Each docked place is a pill after the people, in pin order, one per
    /// place; a tap hands its place back to fly to.
    @Test func theDockShowsEachPlaceOnceAndATapFlies() {
        let bar = MapFilterBarView()
        bar.setDockedPlaces([Self.paris, Self.spain, Self.paris])
        #expect(bar.debugDockedPlaceURLs == [Self.paris.url, Self.spain.url])
        var flown: [MapFavoritePlace] = []
        bar.onPlaceTapped = { flown.append($0) }
        bar.debugTapPlace(Self.spain.url)
        #expect(flown == [Self.spain])
        bar.setDockedPlaces([])
        #expect(bar.debugDockedPlaceURLs.isEmpty)
    }

    /// Both link shapes the page's QR code carries read back as a place.
    @Test func aDockedLinkReadsBackAsItsPlace() throws {
        let countryURL = try #require(URL(string: Self.spain.url))
        #expect(PlaceLink(url: countryURL) == .country(code: "ES"))
        let cityURL = try #require(URL(string: Self.paris.url))
        #expect(PlaceLink(url: cityURL) == Self.parisLink)
    }
}
