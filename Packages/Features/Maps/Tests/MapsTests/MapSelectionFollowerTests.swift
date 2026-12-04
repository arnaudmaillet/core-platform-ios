import CoreModels
import Foundation
import Testing
import UIKit
@testable import Maps

/// What the map does with the row's selection (#2703): the filter sent to
/// the mock, the flight, and — a person with no post on the map — the toast,
/// with no selection applied.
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
    }

    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let ada = ProfileID("ada")
    private static let ghost = ProfileID("ghost")
    private static let paris = MapAuthorPost(latitude: 48.8566, longitude: 2.3522, publishedAt: now)

    private func makeFollower(_ record: Record) -> MapSelectionFollower {
        MapSelectionFollower(
            authorPosts: Posts(byAuthor: [Self.ada: [Self.paris]]),
            // Looking at the Pacific: nothing of Ada's in view.
            viewport: {
                .init(visible: MapRect(x: 0, y: 100_000_000, width: 10_000, height: 20_000),
                      size: CGSize(width: 402, height: 874), insets: .zero)
            },
            applyFilter: { record.filters.append($0) },
            move: { rect, _ in record.moves.append(rect) },
            flyToPlace: { record.places.append($0) },
            revert: { record.reverts.append($0) },
            toast: { record.toasts.append($0) },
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

    /// Deselecting is everyone again, and the camera stays.
    @Test func nothingSelectedIsEveryoneAndNoMove() async {
        let record = Record()
        let follower = makeFollower(record)
        await follower.follow(.person(Self.ada))?.value
        #expect(follower.follow(nil) == nil)
        #expect(record.filters == [.profile(Self.ada), nil])
        #expect(record.moves.count == 1)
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
