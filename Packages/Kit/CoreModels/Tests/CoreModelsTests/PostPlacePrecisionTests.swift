import Foundation
import Testing
@testable import CoreModels

/// Posts placed at neighbourhood precision (#2930): a 13–17 member's always,
/// everyone's by default; a place snaps to its neighbourhood's centre, never
/// more than a cell's half-diagonal away, and a centre is its own.
struct PostPlacePrecisionTests {
    /// Metres between two points (haversine).
    private static func metres(
        _ from: (latitude: Double, longitude: Double), _ to: (latitude: Double, longitude: Double)
    ) -> Double {
        let radius = 6_371_000.0
        let dLat = (to.latitude - from.latitude) * .pi / 180
        let dLng = (to.longitude - from.longitude) * .pi / 180
        let latitudes = cos(from.latitude * .pi / 180) * cos(to.latitude * .pi / 180)
        let haversine = sin(dLat / 2) * sin(dLat / 2) + latitudes * sin(dLng / 2) * sin(dLng / 2)
        return 2 * radius * asin(min(1, haversine.squareRoot()))
    }

    private static func expect(
        _ point: (latitude: Double, longitude: Double), snapsTo centre: (latitude: Double, longitude: Double)
    ) {
        let snapped = NeighbourhoodCell.centre(latitude: point.latitude, longitude: point.longitude)
        #expect(abs(snapped.latitude - centre.latitude) < 1e-9, "\(point) latitude \(snapped.latitude)")
        #expect(abs(snapped.longitude - centre.longitude) < 1e-9, "\(point) longitude \(snapped.longitude)")
    }

    // MARK: - The rule

    @Test func aTeenAlwaysGetsNeighbourhoodPrecision() {
        #expect(PostPlacePrecision.published(requested: .neighbourhood, isMinor: true) == .neighbourhood)
        #expect(PostPlacePrecision.published(requested: .precise, isMinor: true) == .neighbourhood)
    }

    @Test func anAdultGetsNeighbourhoodByDefaultAndWhatTheyAskedOtherwise() {
        #expect(PostPlacePrecision.published(requested: .neighbourhood, isMinor: false) == .neighbourhood)
        #expect(PostPlacePrecision.published(requested: .precise, isMinor: false) == .precise)
    }

    @Test func precisePassesThePointAndNeighbourhoodSnapsIt() {
        let eiffel = PostPlacePrecision.precise.point(latitude: 48.8584, longitude: 2.2945)
        #expect(eiffel.latitude == 48.8584 && eiffel.longitude == 2.2945)
        let snapped = PostPlacePrecision.neighbourhood.point(latitude: 48.8584, longitude: 2.2945)
        #expect(abs(snapped.latitude - 48.85) < 1e-9 && abs(snapped.longitude - 2.285800671534) < 1e-9)
    }

    // MARK: - The cell, at known places

    @Test func knownPlacesSnapToTheirCellsCentre() {
        Self.expect((48.8584, 2.2945), snapsTo: (48.85, 2.285800671534)) // the Eiffel Tower
        Self.expect((48.8349, 2.3814), snapsTo: (48.83, 2.395318040012)) // Bercy
        Self.expect((40.6892, -74.0445), snapsTo: (40.69, -74.032050923376)) // the Statue of Liberty
        Self.expect((-33.8568, 151.2153), snapsTo: (-33.85, 151.210635466288)) // the Sydney Opera House
        Self.expect((35.6586, 139.7454), snapsTo: (35.65, 139.754384770246)) // the Tokyo Tower
        Self.expect((51.5007, -0.1246), snapsTo: (51.51, -0.125400517575)) // Big Ben
    }

    @Test func aCentreIsItsOwnCell() {
        for point in [(48.8584, 2.2945), (-33.8568, 151.2153), (0.0, 0.0), (89.999, 179.999), (-90.0, -180.0)] {
            let once = NeighbourhoodCell.centre(latitude: point.0, longitude: point.1)
            let twice = NeighbourhoodCell.centre(latitude: once.latitude, longitude: once.longitude)
            #expect(once == twice, "\(point)")
        }
    }

    /// A place never moves more than about 1.6 km, and two spots a street
    /// apart in one neighbourhood show at the same point.
    @Test func aPlaceMovesLessThanACellsHalfDiagonalAndNeighboursMeet() {
        for point in [(48.8584, 2.2945), (64.1466, -21.9426), (-54.8019, -68.3030), (1.2903, 103.8519)] {
            let snapped = NeighbourhoodCell.centre(latitude: point.0, longitude: point.1)
            #expect(Self.metres((point.0, point.1), snapped) < 1_600, "\(point)")
        }
        let here = NeighbourhoodCell.centre(latitude: 48.8550, longitude: 2.2860)
        let street = NeighbourhoodCell.centre(latitude: 48.8553, longitude: 2.2866)
        #expect(here == street)
    }

    @Test func theEdgesOfTheWorldStayOnIt() {
        let pole = NeighbourhoodCell.centre(latitude: 90, longitude: 0)
        #expect(pole.latitude < 90 && pole.latitude > 89.9)
        let east = NeighbourhoodCell.centre(latitude: 10, longitude: 179.9999)
        #expect(east.longitude < 180 && east.longitude > 179.9)
        let wrapped = NeighbourhoodCell.centre(latitude: 10, longitude: 540.0005)
        let plain = NeighbourhoodCell.centre(latitude: 10, longitude: 180.0005)
        #expect(wrapped == plain && plain.longitude < -179.9)
    }
}
