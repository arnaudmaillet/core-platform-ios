import CoreModels
import Foundation
import Testing
@testable import CoreStorage

/// Where the next post starts on the map (#3102): its author's last choice,
/// except an exact place, per profile.
struct PostPlaceDefaultStoreTests {
    private func makeStore(_ scope: StorageScope) throws -> PostPlaceDefaultStore {
        let defaults = try #require(UserDefaults(suiteName: "post-place-\(UUID().uuidString)"))
        return PostPlaceDefaultStore(defaults: defaults, scope: scope)
    }

    @Test func theFirstPostIsAroundTheNeighbourhood() throws {
        let store = try makeStore(StorageScope())
        #expect(store.level == .neighbourhood && store.startsOnMap)
    }

    @Test func theLastChoiceIsKeptExceptAnExactPlace() throws {
        let store = try makeStore(StorageScope())
        store.remember(.city)
        #expect(store.level == .city)
        store.remember(.precise)
        #expect(store.level == .city, "an exact place carried over")
        store.remember(.offMap)
        #expect(store.level == .offMap && !store.startsOnMap)
    }

    @Test func settingsSwitchIsTheSameValue() throws {
        let store = try makeStore(StorageScope())
        store.remember(.city)
        store.startsOnMap = true
        #expect(store.level == .city, "the switch already said so")
        store.startsOnMap = false
        store.startsOnMap = true
        #expect(store.level == .neighbourhood)
    }

    @Test func eachProfileHasItsOwn() throws {
        let scope = StorageScope(owner: .member(account: "a", profile: "one"))
        let store = try makeStore(scope)
        store.remember(.country)
        #expect(store.takeExplanationIfDue())
        #expect(!store.takeExplanationIfDue(), "explained twice")
        scope.owner = .member(account: "a", profile: "two")
        #expect(store.level == .neighbourhood)
        #expect(store.takeExplanationIfDue())
    }

    @Test @MainActor func aTextDraftKeepsItsPlace() throws {
        let name = "post-drafts-place-\(UUID().uuidString)"
        let choice = PostPlaceChoice(place: PostPlace(name: "Bercy", latitude: 48.83, longitude: 2.38), level: .city)
        let first = PostDraftStore(name: name, scope: StorageScope())
        first.save("Here", place: choice)
        first.save("Nowhere")
        let again = PostDraftStore(name: name, scope: StorageScope())
        #expect(again.drafts.map(\.place) == [nil, choice])
    }
}
