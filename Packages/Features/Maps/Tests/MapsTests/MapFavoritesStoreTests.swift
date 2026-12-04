import CoreModels
import CoreStorage
import Foundation
import MapsInterface
import Testing
@testable import Maps

/// The map's favourites (#2703): ONE ordered list of people and places per
/// profile, and the one-time merge of the four lists it replaced (the dock's
/// people, the Friends and Following rows, the dock's places).
struct MapFavoritesStoreTests {
    private static func makeDefaults() -> UserDefaults {
        // A suite per test: the runner is parallel, and a shared suite would
        // let one test's writes race another's reads.
        let suite = "maps-favorites-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    private static let ada = MapFavoriteItem.person(ProfileID("ada"))
    private static let lena = MapFavoriteItem.person(ProfileID("lena"))
    private static let marcus = MapFavoriteItem.person(ProfileID("marcus"))
    private static let paris = MapFavoritePlace(url: "https://example.test/place/city:paris", name: "Paris")
    private static let spain = MapFavoritePlace(url: "https://example.test/place/country:es", name: "Spain")

    /// The old lists as an install from before #2703 wrote them.
    private static func writeLegacy(
        in defaults: UserDefaults,
        dock: [String]? = nil, places: [MapFavoritePlace] = [],
        friends: [String]? = nil, following: [String]? = nil
    ) throws {
        typealias Key = MapFavoritesStore.LegacyKey
        if let dock { defaults.set(dock, forKey: Key.dockPeople) }
        if let friends { defaults.set(friends, forKey: Key.friends) }
        if let following { defaults.set(following, forKey: Key.following) }
        if !places.isEmpty { defaults.set(try JSONEncoder().encode(places), forKey: Key.dockPlaces) }
    }

    // MARK: - One list

    /// A fresh install has no favourites: the row starts with everyone.
    @Test func aFreshInstallHasNoFavourites() {
        let store = MapFavoritesStore(defaults: Self.makeDefaults(), scope: StorageScope())
        #expect(store.items.isEmpty)
        #expect(store.profileIDs.isEmpty)
        #expect(store.places.isEmpty)
    }

    /// People and places in one list, in the order they were added; a removed
    /// favourite added again goes last.
    @Test func peopleAndPlacesShareOneOrderedList() {
        let store = MapFavoritesStore(defaults: Self.makeDefaults(), scope: StorageScope())
        #expect(store.toggle(Self.ada))
        #expect(store.toggle(.place(Self.paris)))
        #expect(store.toggle(Self.lena))
        #expect(store.items == [Self.ada, .place(Self.paris), Self.lena])
        #expect(store.profileIDs == [ProfileID("ada"), ProfileID("lena")])
        #expect(store.places == [Self.paris])
        #expect(!store.toggle(Self.ada))
        store.setFavorite(true, Self.ada)
        #expect(store.items == [.place(Self.paris), Self.lena, Self.ada])
    }

    /// A place is the same favourite under another spelling of its name: its
    /// link is its identity.
    @Test func aPlaceIsItsLink() {
        let store = MapFavoritesStore(defaults: Self.makeDefaults(), scope: StorageScope())
        store.setFavorite(true, .place(Self.paris))
        let renamed = MapFavoritePlace(url: Self.paris.url, name: "Paris, France")
        #expect(store.contains(.place(renamed)))
        store.setFavorite(true, .place(renamed))
        #expect(store.items.count == 1)
    }

    /// The sheet's reorder replaces the list; a repeat keeps its first seat.
    @Test func aReorderReplacesTheListOnce() {
        let store = MapFavoritesStore(defaults: Self.makeDefaults(), scope: StorageScope())
        store.setItems([Self.ada, Self.lena, .place(Self.spain)])
        store.setItems([.place(Self.spain), Self.ada, Self.lena, Self.ada])
        #expect(store.items == [.place(Self.spain), Self.ada, Self.lena])
    }

    /// Two stores on one defaults are one list: the place page's and the map's.
    @Test func everyStoreReadsTheSameList() {
        let defaults = Self.makeDefaults()
        MapFavoritesStore(defaults: defaults, scope: StorageScope()).toggle(.place(Self.spain))
        #expect(MapFavoritesStore(defaults: defaults, scope: StorageScope()).contains(.place(Self.spain)))
    }

    /// A profile's menu reaches the list through the interface: yes or no.
    @Test func aProfileIsAFavouriteOrNot() async {
        let store = MapFavoritesStore(defaults: Self.makeDefaults(), scope: StorageScope())
        let favorites: any MapProfileFavoriting = store
        #expect(await favorites.isFavorite(ProfileID("ada")) == false)
        await favorites.setFavorite(true, for: ProfileID("ada"))
        await favorites.setFavorite(true, for: ProfileID("ada"))
        #expect(await favorites.isFavorite(ProfileID("ada")))
        #expect(store.items == [Self.ada], "idempotent: one seat")
        await favorites.setFavorite(false, for: ProfileID("ada"))
        #expect(store.items.isEmpty)
    }

    /// Every write that changes the list is announced; one that changes
    /// nothing is not.
    @Test func everyChangePostsOnce() {
        let store = MapFavoritesStore(defaults: Self.makeDefaults(), scope: StorageScope())
        let posts = Counter()
        let observer = NotificationCenter.default.addObserver(
            forName: MapFavoritesStore.didChangeNotification, object: store, queue: nil
        ) { _ in posts.bump() }
        defer { NotificationCenter.default.removeObserver(observer) }
        store.setFavorite(true, Self.ada)
        store.setFavorite(true, Self.ada)
        store.setItems([Self.ada])
        store.toggle(Self.ada)
        #expect(posts.value == 2)
    }

    /// The profile is known after the map first reads its row: a new owner is
    /// announced as a change, and each profile keeps its own list.
    @Test func eachProfileHasItsOwnList() {
        let defaults = Self.makeDefaults()
        let scope = StorageScope(owner: .member(account: "acct", profile: "prof"))
        let store = MapFavoritesStore(defaults: defaults, scope: scope)
        store.toggle(.place(Self.spain))
        let posts = Counter()
        let observer = NotificationCenter.default.addObserver(
            forName: MapFavoritesStore.didChangeNotification, object: store, queue: nil
        ) { _ in posts.bump() }
        defer { NotificationCenter.default.removeObserver(observer) }
        scope.owner = .member(account: "acct", profile: "other")
        #expect(posts.value == 1)
        #expect(store.items.isEmpty, "another profile's favourites are its own")
        scope.owner = .member(account: "acct", profile: "prof")
        #expect(store.items == [.place(Self.spain)])
    }

    // MARK: - The migration (#2703 §6)

    /// THE ORDER: the dock's people, then its places, then the Friends row,
    /// then the Following row — and each person once, at their first seat.
    @Test func theOldListsMergeInOrderWithoutRepeats() throws {
        let defaults = Self.makeDefaults()
        try Self.writeLegacy(
            in: defaults,
            dock: ["lena", "ada"], places: [Self.spain, Self.paris],
            friends: ["marcus", "lena"], following: ["ada", "zoe", "marcus"]
        )
        let store = MapFavoritesStore(defaults: defaults, scope: StorageScope())
        #expect(store.items == [
            Self.lena, Self.ada, .place(Self.spain), .place(Self.paris), Self.marcus, .person(ProfileID("zoe"))
        ])
    }

    /// A list never curated (`nil`) adds nobody: its fallback was the graph,
    /// which the row shows after the favourites anyway.
    @Test func aListNeverCuratedAddsNothing() throws {
        let defaults = Self.makeDefaults()
        try Self.writeLegacy(in: defaults, places: [Self.paris], following: ["ada"])
        let store = MapFavoritesStore(defaults: defaults, scope: StorageScope())
        #expect(store.items == [.place(Self.paris), Self.ada])
    }

    /// Once: the old keys are never read again, so a later edit of the list
    /// is never undone by them — even an emptied list stays empty.
    @Test func theMigrationRunsOnce() throws {
        let defaults = Self.makeDefaults()
        try Self.writeLegacy(in: defaults, dock: ["ada"])
        let store = MapFavoritesStore(defaults: defaults, scope: StorageScope())
        #expect(store.items == [Self.ada])
        store.toggle(Self.ada)
        #expect(store.items.isEmpty)
        #expect(MapFavoritesStore(defaults: defaults, scope: StorageScope()).items.isEmpty)
        // Left in place for a build from before #2703, never read.
        #expect(defaults.array(forKey: MapFavoritesStore.LegacyKey.dockPeople) as? [String] == ["ada"])
    }

    /// A member's profile adopts the lists the install wrote before keys were
    /// scoped, as the old stores did, and migrates them.
    @Test func aMemberMigratesTheUnscopedLists() throws {
        let defaults = Self.makeDefaults()
        try Self.writeLegacy(in: defaults, dock: ["ada"], places: [Self.spain])
        let scope = StorageScope(owner: .member(account: "acct", profile: "prof"))
        let store = MapFavoritesStore(defaults: defaults, scope: scope)
        #expect(store.items == [Self.ada, .place(Self.spain)])
    }

    /// The merge itself, pure.
    @Test func theMergeIsPure() {
        #expect(MapFavoritesStore.migrated(dockPeople: nil, dockPlaces: [], friends: nil, following: nil).isEmpty)
        #expect(MapFavoritesStore.migrated(dockPeople: [], dockPlaces: [], friends: [], following: []).isEmpty)
        #expect(
            MapFavoritesStore.migrated(
                dockPeople: [ProfileID("ada")], dockPlaces: [Self.paris, Self.paris],
                friends: [ProfileID("ada")], following: nil
            ) == [Self.ada, .place(Self.paris)]
        )
    }

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        var value: Int { lock.withLock { count } }
        func bump() { lock.withLock { count += 1 } }
    }
}
