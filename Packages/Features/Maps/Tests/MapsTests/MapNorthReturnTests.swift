import Foundation
import Testing
@testable import Maps

/// The map comes back to north at the last finger's lift (#3275).
struct MapNorthTurnTests {
    @Test func itGoesTheShortWayRoundAndEndsOnNorth() throws {
        for (bearing, from) in [(5.0, 5.0), (90, 90), (170, 170), (190, -170), (355, -5), (-90, -90)] {
            let turn = try #require(MapNorthTurn(bearing: bearing, at: 10))
            #expect(abs(turn.from - from) < 1e-9, "\(bearing)")
            #expect(abs(turn.bearing(at: 10) - from) < 1e-9)
            var last = abs(from)
            for frame in 1...35 {
                let now = turn.bearing(at: 10 + Double(frame) / 120)
                #expect(abs(now) <= last + 1e-9 && now * from >= 0, "never past north, never back")
                last = abs(now)
            }
            #expect(turn.bearing(at: 10 + MapNorthTurn.duration) == 0)
        }
    }

    @Test func northUpHasNothingToDo() {
        #expect(MapNorthTurn(bearing: 0, at: 0) == nil)
        #expect(MapNorthTurn(bearing: 360, at: 0) == nil)
    }
}

@MainActor
struct MapNorthReturnTests {
    private final class Map: MapNorthReturnHost {
        var northBearing = 90.0
        var northIsInstant = false
        var moves: [String] = []
        func northWillTurn() { moves.append("begin") }
        func northTurns(to bearing: Double) { northBearing = bearing }
        func northDidTurn() { moves.append("end") }
    }

    private func turning(by bearing: Double = 90, instant: Bool = false) -> (MapNorthReturn, Map) {
        let map = Map()
        map.northBearing = bearing
        map.northIsInstant = instant
        let north = MapNorthReturn(runsOnDisplay: false)
        north.host = map
        return (north, map)
    }

    @Test func oneMoveFromTheLiftToNorth() {
        let (north, map) = turning()
        north.fingersLifted(at: 0)
        north.tick(at: 0.1)
        #expect(map.northBearing < 90 && map.northBearing > 0 && map.moves == ["begin"])
        north.tick(at: 0.3)
        #expect(map.northBearing == 0 && map.moves == ["begin", "end"] && !north.isRunning)
    }

    @Test func aTouchStopsItAndTheNextLiftTakesItUpAgain() async {
        let (north, map) = turning()
        north.fingersLifted(at: 0)
        north.tick(at: 0.05)
        let held = map.northBearing
        north.touched()
        north.tick(at: 0.2)
        #expect(map.northBearing == held && !north.isRunning)
        #expect(map.moves == ["begin"], "told once every recogniser knows the finger is down")
        await Task.yield()
        for _ in 0..<50 where map.moves.count < 2 { await Task.yield() }
        #expect(map.moves == ["begin", "end"])
        north.fingersLifted(at: 1)
        north.tick(at: 1.3)
        #expect(map.northBearing == 0 && map.moves == ["begin", "end", "begin", "end"])
    }

    @Test func reduceMotionTurnsAtOnce() {
        let (north, map) = turning(instant: true)
        north.fingersLifted(at: 0)
        #expect(map.northBearing == 0 && map.moves == ["begin", "end"] && !north.isRunning)
    }

    @Test func aMapNorthUpDoesNotMove() {
        let (north, map) = turning(by: 0)
        north.fingersLifted(at: 0)
        #expect(map.moves.isEmpty && !north.isRunning)
    }

    @Test func leavingTheScreenEndsItOnNorth() {
        let (north, map) = turning()
        north.fingersLifted(at: 0)
        north.finish()
        #expect(map.northBearing == 0 && map.moves == ["begin", "end"])
    }
}
