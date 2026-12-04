import CacheKit
import CoreModels
import Foundation
import LocalStore
import MapsInterface

/// The map's people on the device (#1776), in the LocalStore: the row
/// (#2703) opens on its last people at the next launch, offline included,
/// then revalidates in place — they were fetched at every load and kept for
/// the session only.
///
/// One list per slot (`map.people.<slot>`), each a versioned
/// `map.person` record per pill, in the slot's order. The viewer's own graph,
/// so `retained`; the store's viewer scope keeps it the viewer's, and a
/// sign-out or a switch wipes it with the other device caches.
///
/// Reads are synchronous (the screen's first frame); writes go to a serial
/// queue, each as the viewer captured BEFORE its network call.
final class MapPeopleLocalCache: Sendable {
    static let entityType = "map.person"
    static let format = 1
    /// A catalogue is the whole graph behind a rail; past this many, the
    /// rest is the network's.
    static let maxStoredPeople = 200

    /// What a stored list stands for: the favourite people's faces, and the
    /// row's first page of everyone followed, friends flagged (#2712). The
    /// friends' own slot went with the paged row: a person says whether they
    /// are one.
    enum Slot: String, CaseIterable, Sendable {
        case favorites
        case following
    }

    private let list: LocalRecordList<Record>

    init(store: LocalStore) {
        list = LocalRecordList(store: store, entityType: Self.entityType, format: Self.format, name: "map-people")
    }

    /// Who a list is being fetched for, captured before the fetch.
    var viewer: LocalStoreViewer? { list.viewer }

    /// The slot's people as last read, in order; nil when none are stored.
    func people(_ slot: Slot) -> [MapRowPerson]? {
        list.read(Self.listKey(slot))?.records.map(\.person)
    }

    func store(_ people: [MapRowPerson], in slot: Slot, as viewer: LocalStoreViewer?) {
        list.write(
            people.prefix(Self.maxStoredPeople).map { (id: $0.id.rawValue, record: Record($0)) },
            to: Self.listKey(slot), as: viewer, lifetime: LocalStorePolicy.profileLifetime
        )
    }

    static func listKey(_ slot: Slot) -> String { "map.people.\(slot.rawValue)" }

    /// Waits for every write queued so far. Tests only.
    func waitForPendingWrites() {
        list.waitForPendingWrites()
    }

    /// A person as stored. The relation fields came with #2712, optional so
    /// a record written before them still reads (a follow, not a friend).
    struct Record: Codable, Equatable {
        var profileID: String
        var title: String
        var avatarURL: URL?
        var handle: String?
        var isFriend: Bool?
        var isFollowing: Bool?
        var followedAt: Date?
        var lastActive: Date?

        init(_ person: MapRowPerson) {
            profileID = person.id.rawValue
            title = person.person.title
            avatarURL = person.person.avatarURL
            handle = person.person.handle
            isFriend = person.isFriend
            isFollowing = person.isFollowing
            followedAt = person.followedAt
            lastActive = person.lastActive
        }

        var person: MapRowPerson {
            MapRowPerson(
                person: MapFavorite(profileID: ProfileID(profileID), title: title, avatarURL: avatarURL, handle: handle),
                isFriend: isFriend ?? false, isFollowing: isFollowing ?? true,
                followedAt: followedAt, lastActive: lastActive
            )
        }
    }
}
