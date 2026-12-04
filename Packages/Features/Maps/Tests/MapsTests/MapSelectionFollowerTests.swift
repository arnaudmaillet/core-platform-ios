import CoreLocation
import CoreModels
import Foundation
import Testing
import UIKit
@testable import Maps

/// What the map does with the row's selection (#2703): the filter sent to
/// the mock, the flight, and — a person with no post on the map — the toast,
/// with no selection applied. And the camera given back on deselection
/// (#2712 §4): the one from before the selection, kept across a switch,
/// dropped once the viewer moved the map themselves.
@MainActor
struct MapSelectionFollowerTests {
    private struct Posts: MapAuthorPostLocating {
        var byAuthor: [ProfileID: [MapAuthorPost]] = [:]
        func posts(by author: ProfileID) async -> [MapAuthorPost] { byAuthor[author] ?? [] }
        func latestPosts(by authors: [ProfileID]) async -> [ProfileID: Date] { [:] }
    }

    @MainActor
    private final class Record {
        var filters: [MapFilter?] = []
        var moves: [MapRect] = []
        var places: [String] = []
        var reverts: [MapRowSelection?] = []
        var toasts: [String] = []
        var restores: [MapCamera] = []
        /// The camera the map shows now: moved by the test as a flight or
        /// a gesture would.
        var camera = MapSelectionFollowerTests.home
    }

    static let home = MapCamera(
        centerCoordinate: .init(latitude: 48.85, longitude: 2.35), centerCoordinateDistance: 12_000, pitch: 30, heading: 15
    )
    static let elsewhere = MapCamera(
        centerCoordinate: .init(latitude: 40.7, longitude: -74), centerCoordinateDistance: 3_000, pitch: 0, heading: 0
    )

    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let ada = ProfileID("ada")
    private static let ghost = ProfileID("ghost")
    private static let bea = ProfileID("bea")
    private static let paris = MapAuthorPost(latitude: 48.8566, longitude: 2.3522, publishedAt: now)

    private func makeFollower(_ record: Record) -> MapSelectionFollower {
        MapSelectionFollower(
            authorPosts: Posts(byAuthor: [Self.ada: [Self.paris], Self.bea: [Self.paris]]),
            actions: .init(
                // Looking at the Pacific: nothing of Ada's in view.
                viewport: {
                    .init(visible: MapRect(x: 0, y: 100_000_000, width: 10_000, height: 20_000),
                          size: CGSize(width: 402, height: 874), insets: .zero)
                },
                camera: { record.camera },
                applyFilter: { filter, _ in record.filters.append(filter) },
                move: { rect, _ in
                    record.moves.append(rect)
                    record.camera = Self.elsewhere
                },
                restore: { camera, _ in
                    record.restores.append(camera)
                    record.camera = camera
                },
                flyToPlace: {
                    record.places.append($0)
                    record.camera = Self.elsewhere
                },
                revert: { record.reverts.append($0) },
                toast: { record.toasts.append($0) }
            ),
            now: { Self.now }
        )
    }

    /// A person with posts: their filter goes to the query, and one flight.
    @Test func aPersonFiltersAndFlies() async {
        let record = Record()
        let follower = makeFollower(record)
        await follower.follow(.person(Self.ada))?.value
        #expect(record.filters == [.profile(Self.ada)])
        #expect(record.moves.count == 1)
        #expect(record.toasts.isEmpty)
        #expect(follower.applied == .person(Self.ada))
    }

    /// NO POST ON THE MAP: the toast, the row back to what was selected, and
    /// no filter, no flight.
    @Test func aPersonWithNoPostIsRefused() async {
        let record = Record()
        let follower = makeFollower(record)
        await follower.follow(.person(Self.ada))?.value
        await follower.follow(.person(Self.ghost))?.value
        #expect(record.toasts == [MapSelectionFollower.noPostsMessage])
        #expect(record.toasts.first == "No posts on the map yet")
        #expect(record.reverts == [.person(Self.ada)], "the row went back to Ada")
        #expect(record.filters == [.profile(Self.ada)], "the ghost's filter applied")
        #expect(record.moves.count == 1)
        #expect(follower.applied == .person(Self.ada))
    }

    /// Deselecting is everyone again, and the camera flies back to the one
    /// from before the selection — centre, distance, pitch and heading.
    @Test func deselectingRestoresTheCameraFromBefore() async {
        let record = Record()
        let follower = makeFollower(record)
        await follower.follow(.person(Self.ada))?.value
        #expect(record.camera == Self.elsewhere, "the flight moved it")
        #expect(follower.follow(nil) == nil)
        #expect(record.filters == [.profile(Self.ada), nil])
        #expect(record.moves.count == 1)
        #expect(record.restores == [Self.home])
        #expect(record.camera == Self.home)
    }

    /// A SWITCH keeps the first camera: Ada, then a place, then Bea, then
    /// nothing — back to where the map was before Ada.
    @Test func aSwitchKeepsTheFirstCamera() async {
        let record = Record()
        let follower = makeFollower(record)
        await follower.follow(.person(Self.ada))?.value
        follower.follow(.place("https://example.test/place/city:paris"))
        await follower.follow(.person(Self.bea))?.value
        follower.follow(nil)
        #expect(record.restores == [Self.home])
    }

    /// A MAP THE VIEWER MOVED stays where they took it (the owner's choice);
    /// a switch after that keeps the camera they left.
    @Test func aMapTheViewerMovedStaysPut() async {
        let record = Record()
        let follower = makeFollower(record)
        await follower.follow(.person(Self.ada))?.value
        follower.viewerMovedMap()
        follower.follow(nil)
        #expect(record.restores.isEmpty, "deselecting left the map where the viewer took it")

        let mine = MapCamera(
            centerCoordinate: .init(latitude: 35.7, longitude: 139.7), centerCoordinateDistance: 8_000, pitch: 10, heading: 90
        )
        await follower.follow(.person(Self.ada))?.value
        follower.viewerMovedMap()
        record.camera = mine
        await follower.follow(.person(Self.bea))?.value
        follower.follow(nil)
        #expect(record.restores == [mine])
    }

    /// A gesture with nothing selected changes nothing: the next selection
    /// keeps the camera of its own tap.
    @Test func aGestureWithNothingSelectedIsNothing() async {
        let record = Record()
        let follower = makeFollower(record)
        follower.viewerMovedMap()
        await follower.follow(.person(Self.ada))?.value
        follower.follow(nil)
        #expect(record.restores == [Self.home])
    }

    /// A first selection refused (no post on the map) holds nothing: the
    /// camera never moved, and the next deselection has nothing to restore.
    @Test func aRefusedFirstSelectionHoldsNoCamera() async {
        let record = Record()
        let follower = makeFollower(record)
        await follower.follow(.person(Self.ghost))?.value
        #expect(record.reverts == [nil])
        follower.follow(nil)
        #expect(record.restores.isEmpty)
        #expect(!follower.camera.isHolding)
    }

    /// A place: everyone's posts, and the flight there.
    @Test func aPlaceFliesWithoutAFilter() {
        let record = Record()
        let follower = makeFollower(record)
        follower.follow(.place("https://example.test/place/city:paris"))
        #expect(record.filters == [nil])
        #expect(record.places == ["https://example.test/place/city:paris"])
    }

    /// A newer selection supersedes a person still being asked about.
    @Test func aNewerSelectionWins() async {
        let record = Record()
        let follower = makeFollower(record)
        let first = follower.follow(.person(Self.ada))
        follower.follow(nil)
        await first?.value
        #expect(record.filters == [nil])
        #expect(record.moves.isEmpty)
    }
}
