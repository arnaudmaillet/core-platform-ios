import LaunchArguments
import MapKit
import Testing
@testable import Maps

/// `MapBaseConfiguration`: one map at every zoom — the standard map, flat,
/// muted, its points of interest excluded, no traffic.
@MainActor
struct MapBaseConfigurationTests {
    /// The standard map (never imagery, whose realistic style swaps in a
    /// satellite globe), flat and muted, so what sits on it reads first.
    @Test func theMapIsTheFlatMutedStandardMap() throws {
        let map = try #require(MapBaseConfiguration.make(keepsDefaultEmphasis: false) as? MKStandardMapConfiguration)
        #expect(map.elevationStyle == .flat)
        #expect(map.emphasisStyle == .muted)
    }

    /// The configuration states its POI filter: a configuration carries its
    /// own, so one built without it brings the POIs back.
    @Test func pointsOfInterestAreExcluded() throws {
        let map = try #require(MapBaseConfiguration.make(keepsDefaultEmphasis: false) as? MKStandardMapConfiguration)
        #expect(map.pointOfInterestFilter?.includes(.restaurant) == false)
    }

    /// Traffic is stated off, so no MapKit default can bring it back.
    @Test func trafficIsOff() throws {
        let map = try #require(MapBaseConfiguration.make(keepsDefaultEmphasis: false) as? MKStandardMapConfiguration)
        #expect(map.showsTraffic == false)
    }

    /// The map is muted, always: the comparison flag went with #2675.
    @Test func theScreensMapIsMuted() throws {
        let map = try #require(MapBaseConfiguration.make() as? MKStandardMapConfiguration)
        #expect(!MapBaseConfiguration.keepsDefaultEmphasis)
        #expect(map.emphasisStyle == .muted)
    }
}
