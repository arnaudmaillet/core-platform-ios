import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// The endurance journey's own rules (#3128): each minute can be read against
/// the first, and the numbers a line gives are the frames'.
struct MapLoadJourneyTests {
    private func shape(_ steps: [MapLoadJourney.Step]) -> [String] {
        steps.map { step in
            switch step {
            case .drag(let offset, let seconds): "drag \(offset.dx),\(offset.dy) \(seconds)"
            case .zoom(let delta, let seconds): "zoom \(delta) \(seconds)"
            case .still(let still, let seconds): "still \(still) \(seconds)"
            case .open(let seconds): "open \(seconds)"
            case .visit(_, let zoom): "visit \(zoom)"
            case .settle(let seconds): "settle \(seconds)"
            }
        }
    }

    /// The seconds a lap asks for, its longest waits aside.
    private func seconds(_ steps: [MapLoadJourney.Step]) -> Double {
        steps.reduce(0) { sum, step in
            switch step {
            case .drag(_, let seconds), .zoom(_, let seconds), .open(let seconds), .settle(let seconds):
                sum + seconds
            // Its springs settle, or the reticle arrives, before the count.
            case .still(_, let seconds): sum + seconds + 1.5
            case .visit: sum
            }
        }
    }

    @Test func everyMinutePlaysTheSameLapInAnotherCity() {
        let first = shape(MapLoadJourney.lap(0))
        #expect((1..<15).allSatisfy { shape(MapLoadJourney.lap($0)) == first })
        #expect(MapLoadJourney.cities.count == 10)
        #expect(seconds(MapLoadJourney.lap(0)) < 55, "a lap must fit its minute")
    }

    /// A lap ends where it began, so the counts are read over the same faces.
    @Test func aLapComesHome() throws {
        #expect(seconds(MapLoadJourney.globe) < 55, "the globe's lap must fit its minute")
        for steps in [MapLoadJourney.drags, MapLoadJourney.zooms, MapLoadJourney.globe] {
            var (offset, zoom) = (CGVector.zero, 0.0)
            for step in steps {
                if case .drag(let by, _) = step { offset = CGVector(dx: offset.dx + by.dx, dy: offset.dy + by.dy) }
                if case .zoom(let by, _) = step { zoom += by }
            }
            #expect(offset == .zero && zoom == 0)
        }
        guard case .visit(let home, let zoom)? = MapLoadJourney.lap(3).dropLast().last else {
            Issue.record("the lap does not end at home")
            return
        }
        #expect(home.latitude == MapLoadJourney.home.latitude && zoom == MapLoadJourney.homeZoom)
    }

    @Test func aLinesFramesAreCounted() {
        var frames = MapLoadFrames()
        #expect(frames.fps == 0 && frames.worstHundredth == 0 && frames.hitch == 0)
        for _ in 0..<198 { frames.add(0.01, expected: 0.01) }
        frames.add(0.05, expected: 0.01)
        frames.add(0.03, expected: 0.01)
        frames.add(0, expected: 0.01) // No time passed: not a frame.
        #expect(frames.intervals.count == 200)
        #expect(abs(frames.fps - 200 / 2.06) < 0.001)
        #expect(abs(frames.worstHundredth - 40) < 0.001, "the mean of the two slowest")
        #expect(abs(frames.hitch - 60 / 2.06) < 0.001, "40 and 20 ms late")
    }
}
