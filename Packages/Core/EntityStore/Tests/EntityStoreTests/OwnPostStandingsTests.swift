import CoreModels
import Foundation
import Synchronization
import Testing
@testable import EntityStore

/// Only the author learns that their post is limited, age-restricted or
/// removed (#3112): the store takes nobody else's, and forgets it with the
/// viewer.
@MainActor
struct OwnPostStandingsTests {
    private let id = PostID("p1")
    private let me = ProfileID("me")

    private func standings(_ store: EntityStore, viewer: ProfileID?) -> OwnPostStandings {
        OwnPostStandings(entities: store) { viewer }
    }

    @Test func theAuthorsOwnPostIsKeptAndTold() async {
        let store = EntityStore()
        var heard = 0
        let observation = store.observePost(id) { _ in heard += 1 }
        await standings(store, viewer: me).saw(.limited, of: id, by: me)
        #expect(store.post(id)?.standing == .limited)
        #expect(await yielded { heard == 1 })
        withExtendedLifetime(observation) {}
    }

    /// ⚠️ The server says a limited post's state to every reader.
    @Test func anotherPersonsPostIsNeverWritten() async {
        let store = EntityStore()
        await standings(store, viewer: ProfileID("someone")).saw(.limited, of: id, by: me)
        await standings(store, viewer: nil).saw(.ageRestricted, of: id, by: me)
        #expect(store.post(id) == nil)
        #expect(store.standing(of: id) == nil)
    }

    /// A decision reversed: the next read says nothing is imposed, and the
    /// label goes by itself.
    @Test func aReversedDecisionTakesTheLabelOff() async {
        let store = EntityStore()
        await standings(store, viewer: me).saw(.removed, of: id, by: me)
        await standings(store, viewer: me).saw(nil, of: id, by: me)
        #expect(store.post(id)?.standing == nil)
    }

    /// The viewer switches account while the answer is being written.
    @Test func aSwitchWhileItIsWrittenTakesItBackOut() async {
        let store = EntityStore()
        let asked = Mutex(0)
        let me = me
        let standings = OwnPostStandings(entities: store) {
            asked.withLock { count in
                count += 1
                return count == 1 ? me : ProfileID("next")
            }
        }
        await standings.saw(.limited, of: id, by: me)
        #expect(asked.withLock { $0 } == 2)
        #expect(store.standing(of: id) == nil)
    }

    @Test func theNextAccountOnTheDeviceFindsNothing() async {
        let store = EntityStore()
        await standings(store, viewer: me).saw(.removed, of: id, by: me)
        store.viewerDidChange()
        #expect(store.post(id) == nil)
    }

    /// The words say what the server does, and accuse no one.
    @Test func theWordsAreCalm() {
        for standing in PostStanding.allCases {
            let said = (standing.label + " " + standing.detail).lowercased()
            for word in ["violat", "warning", "banned", "strike", "punish", "guilty"] {
                #expect(!said.contains(word))
            }
        }
        #expect(PostStanding.removed.detail == "Only you can see it.")
    }

    private func yielded(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<1_000 where !condition() { await Task.yield() }
        return condition()
    }
}
