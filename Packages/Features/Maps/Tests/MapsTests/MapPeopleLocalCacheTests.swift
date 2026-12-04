import CoreModels
import Foundation
import LocalStore
import MapsInterface
import Testing
@testable import Maps

/// The map's people on the device (#1776): the row (#2703) opens on its
/// last people at the next launch.
struct MapPeopleLocalCacheTests {
    private final class Folder: Sendable {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "MapPeopleLocalCacheTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        deinit { try? FileManager.default.removeItem(at: url) }
    }

    private let folder = Folder()

    private func launch(as viewer: LocalStoreViewer = .member(account: "acct-1", profile: "me")) throws -> MapPeopleLocalCache {
        MapPeopleLocalCache(store: try LocalStore(directory: folder.url, viewer: { viewer }))
    }

    private let people = [
        MapRowPerson(
            person: MapFavorite(
                profileID: ProfileID("ava"), title: "Ava", avatarURL: URL(string: "https://cdn.example/ava.jpg"), handle: "ava"
            ),
            isFriend: true, isFollowing: true,
            followedAt: Date(timeIntervalSince1970: 1_800_000_000), lastActive: Date(timeIntervalSince1970: 1_799_000_000)
        ),
        MapRowPerson(person: MapFavorite(profileID: ProfileID("leo"), title: "@leo"), isFriend: false, isFollowing: false),
    ]

    /// Each slot comes back in its order, with each person's relation — a
    /// friend, a follow, its date, their last post (#2712).
    @Test func eachSlotComesBackInItsOrderAtTheNextLaunch() throws {
        let cache = try launch()
        #expect(cache.people(.favorites) == nil, "a cold device has people")
        cache.store(people, in: .favorites, as: cache.viewer)
        cache.store(Array(people.reversed()), in: .following, as: cache.viewer)
        cache.waitForPendingWrites()

        let relaunched = try launch()
        #expect(relaunched.people(.favorites) == people)
        #expect(relaunched.people(.following) == Array(people.reversed()), "a slot took another's order")
    }

    /// A record written before #2712 carried no relation: it reads as a
    /// follow, not a friend.
    @Test func anOlderRecordReadsAsAFollow() throws {
        let data = Data(#"{"profileID":"ava","title":"Ava"}"#.utf8)
        let record = try JSONDecoder().decode(MapPeopleLocalCache.Record.self, from: data)
        #expect(record.person.isFollowing)
        #expect(!record.person.isFriend)
        #expect(record.person.followedAt == nil)
    }

    @Test func aListIsCapped() throws {
        let cache = try launch()
        let many = (0..<(MapPeopleLocalCache.maxStoredPeople + 20)).map {
            MapRowPerson(person: MapFavorite(profileID: ProfileID("p\($0)"), title: "P\($0)"), isFriend: false)
        }
        cache.store(many, in: .following, as: cache.viewer)
        cache.waitForPendingWrites()
        #expect(try launch().people(.following)?.count == MapPeopleLocalCache.maxStoredPeople)
    }

    @Test func anotherAccountReadsNoneOfThem() throws {
        let cache = try launch()
        cache.store(people, in: .favorites, as: cache.viewer)
        cache.waitForPendingWrites()
        #expect(try launch(as: .member(account: "acct-2", profile: "them")).people(.favorites) == nil)
    }
}
