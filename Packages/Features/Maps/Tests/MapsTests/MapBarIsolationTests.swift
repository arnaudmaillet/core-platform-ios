import CoreModels
import Foundation
import Testing
@testable import Maps

/// THE DOCK REFUSES AN UPDATE THAT WOULD NOT CHANGE IT.
///
/// The map draws people twice: the dock's carousel in the main bar, and the
/// sub-filter row above it. Every favourites write wakes the dock, so "the
/// same list again" is its most common input, and replaying its arrival for
/// it was a flash. (The rails' change categories went with #2703: one list.)
struct MapBarIsolationTests {
    private static func person(_ id: String) -> MapFavorite {
        MapFavorite(profileID: ProfileID(id), title: id)
    }

    // MARK: - The dock refuses a pointless update

    /// THE FLASH. The carousel is refreshed on every appearance and after any
    /// favorites change, so "the same list again" is its most common input —
    /// and it used to replay its arrival cross-dissolve for each one.
    @Test func anIdenticalCarouselIsANoOp() {
        let people = ["ada", "lena"].map(Self.person)

        #expect(
            MapFilterBarView.FavoritesUpdate.resolve(rendered: people, incoming: people)
                == .unchanged
        )
    }

    /// The first list is an ARRIVAL — it may cross-dissolve in, because there
    /// is nothing on screen for it to disturb.
    @Test func theFirstCarouselPopulates() {
        #expect(
            MapFilterBarView.FavoritesUpdate.resolve(rendered: nil, incoming: [Self.person("ada")])
                == .populate
        )
    }

    /// Every list after that is an edit of one already on screen: only the
    /// pills that changed may move.
    @Test func aChangedCarouselDiffs() {
        let update = MapFilterBarView.FavoritesUpdate.resolve(
            rendered: [Self.person("ada")],
            incoming: ["ada", "lena"].map(Self.person)
        )

        #expect(update == .diff)
    }

    /// Emptying the carousel is still an edit of it, not a fresh arrival.
    @Test func anEmptiedCarouselDiffs() {
        #expect(
            MapFilterBarView.FavoritesUpdate.resolve(rendered: [Self.person("ada")], incoming: [])
                == .diff
        )
    }

    /// An empty first list is still the first list: nothing to disturb, and
    /// the next real list must not be mistaken for an arrival.
    @Test func anEmptyFirstListStillPopulates() {
        #expect(MapFilterBarView.FavoritesUpdate.resolve(rendered: nil, incoming: []) == .populate)
        #expect(
            MapFilterBarView.FavoritesUpdate.resolve(rendered: [], incoming: [Self.person("ada")])
                == .diff
        )
    }
}
