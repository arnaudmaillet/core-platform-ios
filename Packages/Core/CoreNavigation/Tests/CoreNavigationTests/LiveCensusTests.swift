import Testing
@testable import Instrumentation

/// The live objects' count (#3128). The census is the process's, shared with
/// the suites running beside this one: each name here is this suite's own.
@MainActor
struct LiveCensusTests {
    private final class Owner { var held = 1 }

    @Test func twoOwnersOfTheSameThingAddUpAndOneLetGoLeaves() {
        let first = Owner()
        var second: Owner? = Owner()
        for owner in [first, second].compactMap({ $0 }) {
            LiveCensus.watch(owner) { ["census.maps": $0.held] }
        }
        #expect(LiveCensus.counts()["census.maps"] == 2)
        LiveCensus.watch(first) { ["census.maps": $0.held * 5] }
        #expect(LiveCensus.counts()["census.maps"] == 6, "watched again, an owner is still one")
        second = nil
        #expect(LiveCensus.counts()["census.maps"] == 5)
    }

    @Test func onlyWhatChangedIsListed() {
        let changes = LiveCensus.changes(from: ["a": 1, "b": 2, "gone": 3], to: ["a": 1, "b": 4, "new": 1])
        #expect(changes.map(\.name) == ["b", "gone", "new"])
        #expect(changes.map(\.was) == [2, 3, 0])
        #expect(changes.map(\.isNow) == [4, 0, 1])
    }
}
