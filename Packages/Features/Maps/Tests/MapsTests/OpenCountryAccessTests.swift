import CoreLocation
import CoreModels
import CoreNetworkingMocks
import CoreStorage
import Foundation
import Testing
@testable import Maps

/// Every country open while the economy is paused (#3097), and the locks as
/// they were with `-economy`, for a member and a guest.
@MainActor
struct OpenCountryAccessTests {
    /// Mexico and South Korea are locked on the mock's account until now.
    private static let codes = ["FR", "ES", "MX", "KR", "TV"]

    private func paid(isMember: Bool) throws -> CountryAccessService {
        let suite = "open-country-access-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let unlocks = CountryUnlockStore(defaults: defaults)
        unlocks.seedUnlocks(["ES"], for: "acct-1")
        let scope = StorageScope(owner: isMember ? .member(account: "acct-1", profile: "prof-1") : .guest)
        return CountryAccessService(
            accountID: "acct-1", homeCountry: "FR",
            wallet: WalletStore(defaults: defaults, scope: scope, launchArguments: []), unlocks: unlocks,
            teen: TeenProtections(defaults: defaults), viewerEvents: ViewerEvents(), activity: [:],
            isMember: { isMember }
        )
    }

    @Test func pausedEveryCountryIsOpenAndNothingIsSold() async {
        let access = OpenCountryAccess(locator: nil)
        #expect(Self.codes.allSatisfy(access.isUnlocked))
        #expect(CountryAtlas.shared.countries.allSatisfy { access.isUnlocked($0.code) })
        #expect(!access.hasNoOpenCountry)
        #expect(access.gems == 0 && access.standings().isEmpty && access.standing(of: "MX") == nil)
        #expect(await access.unlock("MX") == .alreadyUnlocked)
        #expect(MapboxCountrySpec.lockedStates(for: Self.codes, access: access).values.allSatisfy { !$0 })
    }

    @Test func withTheEconomyTheLocksAreBack() throws {
        let member = try paid(isMember: true)
        #expect(Self.codes.filter(member.isUnlocked) == ["FR", "ES"])
        #expect(!member.opensEveryCountry && !member.hasNoOpenCountry)
        let guest = try paid(isMember: false)
        #expect(Self.codes.filter(guest.isUnlocked).isEmpty && guest.hasNoOpenCountry)
        #expect(MapsViewController.guestLocationLocked(
            isMember: false, permission: .denied, opensEveryCountry: guest.opensEveryCountry
        ))
    }

    /// A marker in a country that was locked opens its post; with the
    /// economy, it offers the country.
    @Test func aPostInALockedCountryOpensWhilePaused() throws {
        let seoul = CountryAtlas.shared.territory(of: CLLocationCoordinate2D(latitude: 37.56, longitude: 126.98))
        #expect(seoul.countryCode == "KR")
        let open = OpenCountryAccess(locator: nil), member = try paid(isMember: true)
        let paused = MapMarkerDress(isLocked: !seoul.isOpen(open.isUnlocked))
        #expect(MapsViewController.markerTap(for: paused, countryCode: "KR") == .open)
        let sold = MapMarkerDress(isLocked: !seoul.isOpen(member.isUnlocked))
        #expect(MapsViewController.markerTap(for: sold, countryCode: "KR") == .offer(countryCode: "KR"))
    }

    /// The mock serves the posts of every seeded country, the locked ones
    /// included: what is open has something to open (about a hundred).
    @Test func theMockHasPostsInTheCountriesThatWereLocked() {
        let backend = MockBackend(seedsMapHierarchy: true)
        var countries: Set<String> = []
        for placement in backend.geoDiscovery.placements() {
            let point = CLLocationCoordinate2D(latitude: placement.latitude, longitude: placement.longitude)
            if let code = CountryAtlas.shared.country(owning: point)?.code { countries.insert(code) }
        }
        #expect(countries.isSuperset(of: ["MX", "KR"]))
        #expect(countries.count > 28, "only \(countries.count) countries hold a post")
    }
}
