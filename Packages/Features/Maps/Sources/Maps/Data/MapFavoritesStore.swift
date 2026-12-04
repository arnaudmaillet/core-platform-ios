import CoreModels
import CoreStorage
import Foundation
import LaunchArguments
import MapsInterface

/// The map's favourites (#2703): ONE ordered list of people and places, the
/// row's first items, in the viewer's order. No backend contract for
/// favourites exists, so the device is the source of truth, per profile
/// (`StorageScope`).
///
/// ⚠️ ONE LIST WHERE THERE WERE FOUR. The people were kept per rail — the
/// dock, the Friends row, the Following row (`MapFavoriteCategory`, gone) —
/// and the dock's places in a store of their own (`MapDockedPlacesStore`,
/// #1598, gone). The rows they filled went with #2703, so the lists merged
/// here, once (`migrated(dockPeople:dockPlaces:friends:following:)`).
///
/// ⚠️ NO FALLBACK ANY MORE. A rail never curated (`nil`) used to show the
/// graph behind it, so a fresh install read as having favourites. The row
/// shows everyone the viewer follows after the favourites now, so nothing is
/// lost by starting empty: a fresh install has no favourites, and a list the
/// viewer never curated adds nobody when it is migrated.
///
/// It is also what another feature reaches through `MapProfileFavoriting`
/// (the profile's "Add to Map Favourites"): one list, one opinion.
public final class MapFavoritesStore: MapProfileFavoriting, @unchecked Sendable {
    /// The list's key, before the scope's suffix.
    static let baseKey = "maps.favorites"

    /// The keys the four old lists lived under (#2703's migration reads them
    /// once per profile, and never again): the dock's people under the
    /// original unversioned key, the two rows' people beside it, the dock's
    /// places as JSON.
    enum LegacyKey {
        static let dockPeople = "maps.pinnedFavoriteProfileIDs"
        static let friends = "maps.pinnedFavoriteProfileIDs.friends"
        static let following = "maps.pinnedFavoriteProfileIDs.following"
        static let dockPlaces = "maps.dockedPlaces"
        static let all = [dockPeople, friends, following, dockPlaces]
    }

    private let defaults: UserDefaults
    private let lock = NSLock()
    /// Whose list: the active profile's (`StorageScope`). The unscoped keys an
    /// install wrote are adopted by the first member profile that reads them.
    private let scope: StorageScope
    private var scopeObservation: StoreObservation?

    private var key: String { scope.profileKey(Self.baseKey, adoptingLegacyIn: defaults) }

    public init(defaults: UserDefaults = .standard, scope: StorageScope) {
        self.defaults = defaults
        self.scope = scope
        // ⚠️ THE LIST IS THE PROFILE'S, AND THE PROFILE ARRIVES LATE: the map
        // reads its row as it loads, before the active profile is known. A
        // new owner is a new list — announced as one (`MapDockedPlacesStore`'s
        // rule, #1598).
        scopeObservation = scope.ownerChanges.observe { [weak self] in
            guard let self else { return }
            NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
        }
    }

    #if DEBUG
    /// `-maps-reset-favorites`: deterministic QA — no favourites, and no old
    /// list left to migrate into them. Run once, by the builder: a place page
    /// opened from a link builds a store of its own and must not wipe again.
    func resetIfAsked() {
        guard LaunchArgument.mapsResetFavorites.isPassed() else { return }
        lock.withLock {
            for base in [Self.baseKey] + LegacyKey.all {
                defaults.removeObject(forKey: scope.profileKey(base, adoptingLegacyIn: defaults))
            }
        }
    }
    #endif

    /// Posted after every write, whatever screen made it (the map's row, its
    /// sheet, a profile's menu, a place page), and when the owner changes:
    /// the map re-reads its row. `object` is the store — the app has one and
    /// observes with `nil`; tests run suites in parallel against their own
    /// stores, and an unscoped post would make each count the others' writes.
    public static let didChangeNotification = Notification.Name("maps.favorites.didChange")

    // MARK: - Reading

    /// The favourites, in the viewer's order.
    public var items: [MapFavoriteItem] {
        lock.withLock { read() }
    }

    /// The favourite people, in the list's order.
    public var profileIDs: [ProfileID] { items.compactMap(\.profileID) }

    /// The favourite places, in the list's order.
    public var places: [MapFavoritePlace] { items.compactMap(\.place) }

    public func contains(_ item: MapFavoriteItem) -> Bool {
        lock.withLock { read().contains { $0.key == item.key } }
    }

    // MARK: - Writing

    /// Puts `item` in the list (at the end) or takes it out. Writes nothing
    /// when the list is already that way.
    public func setFavorite(_ favorite: Bool, _ item: MapFavoriteItem) {
        let changed: Bool = lock.withLock {
            var list = read()
            let index = list.firstIndex { $0.key == item.key }
            switch (favorite, index) {
            case (true, nil): list.append(item)
            case (false, .some(let index)): list.remove(at: index)
            default: return false
            }
            write(list)
            return true
        }
        if changed { postChange() }
    }

    /// Adds `item` when it is not a favourite, removes it when it is.
    /// - Returns: the NEW state — what a toggling button renders.
    @discardableResult
    public func toggle(_ item: MapFavoriteItem) -> Bool {
        let isFavorite = !contains(item)
        setFavorite(isFavorite, item)
        return isFavorite
    }

    /// Replaces the whole list — the sheet's reorder. Repeats are dropped.
    public func setItems(_ items: [MapFavoriteItem]) {
        let changed: Bool = lock.withLock {
            let unique = MapFavoriteItem.unique(items)
            guard unique != read() else { return false }
            write(unique)
            return true
        }
        if changed { postChange() }
    }

    // MARK: - MapProfileFavoriting

    public func isFavorite(_ id: ProfileID) async -> Bool {
        contains(.person(id))
    }

    public func setFavorite(_ favorite: Bool, for id: ProfileID) async {
        setFavorite(favorite, .person(id))
    }

    // MARK: - Storage

    /// Outside the lock: an observer re-entering the store must not deadlock
    /// on a non-recursive lock, and posting is not part of the write.
    private func postChange() {
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
    }

    /// The stored list, or — the first time this profile reads it — the old
    /// lists merged and written (`migrated`). Called with the lock held.
    private func read() -> [MapFavoriteItem] {
        let key = key
        if let data = defaults.data(forKey: key) {
            let records = (try? JSONDecoder().decode([MapFavoriteItem.Record].self, from: data)) ?? []
            return MapFavoriteItem.unique(records.compactMap(\.item))
        }
        let merged = Self.migrated(
            dockPeople: legacyIDs(LegacyKey.dockPeople),
            dockPlaces: legacyPlaces(),
            friends: legacyIDs(LegacyKey.friends),
            following: legacyIDs(LegacyKey.following)
        )
        // Written even when empty: the migration is done for this profile,
        // and the old keys are never read again. They are left in place,
        // untouched, so a build from before #2703 still finds its lists.
        write(merged)
        return merged
    }

    private func write(_ list: [MapFavoriteItem]) {
        defaults.set(try? JSONEncoder().encode(list.map(MapFavoriteItem.Record.init)), forKey: key)
    }

    private func legacyIDs(_ base: String) -> [ProfileID]? {
        (defaults.array(forKey: scope.profileKey(base, adoptingLegacyIn: defaults)) as? [String])
            .map { $0.map { ProfileID($0) } }
    }

    private func legacyPlaces() -> [MapFavoritePlace] {
        guard let data = defaults.data(forKey: scope.profileKey(LegacyKey.dockPlaces, adoptingLegacyIn: defaults))
        else { return [] }
        // `MapDockedPlacesStore.Entry` was `{url, name}`, the same shape.
        return (try? JSONDecoder().decode([MapFavoritePlace].self, from: data)) ?? []
    }

    /// The one-time merge of the old lists (#2703 §6), with nothing lost: the
    /// dock's people, then its places (the order the dock showed them in),
    /// then the Friends row, then the Following row; a repeat keeps its first
    /// seat. A list never curated (`nil`) adds nothing — its fallback was the
    /// graph, which the row now shows after the favourites anyway.
    static func migrated(
        dockPeople: [ProfileID]?,
        dockPlaces: [MapFavoritePlace],
        friends: [ProfileID]?,
        following: [ProfileID]?
    ) -> [MapFavoriteItem] {
        let people = { (ids: [ProfileID]?) in (ids ?? []).map(MapFavoriteItem.person) }
        return MapFavoriteItem.unique(
            people(dockPeople) + dockPlaces.map(MapFavoriteItem.place) + people(friends) + people(following)
        )
    }
}
