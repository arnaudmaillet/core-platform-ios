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

    /// `-map-emphasis-default` (DEBUG) keeps MapKit's default emphasis, to
    /// compare; everything else stays: flat, no POIs, no traffic.
    @Test func theComparisonFlagKeepsTheDefaultEmphasisAndNothingElse() throws {
        let map = try #require(MapBaseConfiguration.make(keepsDefaultEmphasis: true) as? MKStandardMapConfiguration)
        #expect(map.emphasisStyle == .default)
        #expect(map.elevationStyle == .flat)
        #expect(map.pointOfInterestFilter?.includes(.restaurant) == false)
        #expect(map.showsTraffic == false)
    }

    /// The map the screen builds follows the launch-time switch: muted
    /// unless `-map-emphasis-default` is on.
    @Test func theScreensMapFollowsTheLaunchSwitch() throws {
        let map = try #require(MapBaseConfiguration.make() as? MKStandardMapConfiguration)
        #expect(map.emphasisStyle == (MapBaseConfiguration.keepsDefaultEmphasis ? .default : .muted))
    }

    /// The comparison switch is a listed DEBUG flag, so the debug dashboard
    /// can turn it on for good.
    @Test func theComparisonFlagIsListed() {
        #expect(DebugFlags.all.contains { $0.argument == "-map-emphasis-default" && $0.appliesAtLaunch })
    }
}
