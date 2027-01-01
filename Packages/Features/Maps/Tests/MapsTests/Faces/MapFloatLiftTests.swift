import Testing
@testable import Maps

/// A preview the finger leaves shrinks over its neighbours (#3249).
struct MapFloatLiftTests {
    @Test func theFaceLeftStaysLiftedTillItIsSmall() {
        var lift = MapFloatLift()
        lift.step(top: "a", floats: true) { _ in true }
        #expect(lift.shrinking.isEmpty, "the heard one is the halo's to lift")
        lift.step(top: "b", floats: true) { _ in true }
        lift.step(top: "b", floats: true) { $0 == "a" }
        #expect(lift.shrinking == ["a"])
        lift.step(top: "b", floats: true) { _ in false }
        #expect(lift.shrinking.isEmpty)
    }

    @Test func closingWithTheLiftOfTheFingerStillLiftsIt() {
        var lift = MapFloatLift()
        lift.step(top: "a", floats: true) { _ in true }
        lift.step(top: nil, floats: false) { _ in true }
        #expect(lift.shrinking == ["a"])
        lift.step(top: "a", floats: false) { _ in true }
        #expect(lift.shrinking.isEmpty, "heard again: the halo's")
    }

    /// Never a finger's preview: nothing lifted, as with the flag off.
    @Test func withNoFingerNothingIsLifted() {
        var lift = MapFloatLift()
        for top in ["a", "b", nil, "c"] {
            lift.step(top: top, floats: false) { _ in true }
            #expect(lift.shrinking.isEmpty)
        }
    }

    @Test func aRunOfChangesKeepsTheLastLeftOnTop() {
        var lift = MapFloatLift()
        for top in ["a", "b", "c", "a", "d"] { lift.step(top: top, floats: true) { _ in true } }
        #expect(lift.shrinking == ["b", "c", "a"])
    }
}
