import Foundation
import Testing
@testable import Maps

/// **THE COST: UNDER 4 MS PER PASS FOR 2,000 CANDIDATES** (#2627).
///
/// The 4 ms is for the optimised code the app ships, and it is measured
/// where it means something: at -O on the owner's iPhone (0.4–0.7 ms per pass)
/// and on the simulator (1.4–2.1 ms), as reported on the issue.
///
/// ⚠️ NO WALL CLOCK IS ASSERTED HERE. Package tests build Debug (-Onone), and
/// CI's shared runners are starved: a 200 ms guard failed on a hosted runner
/// at 371 ms for a pass the phone does in under 1 ms (#2631's first run).
/// What a regression changes is the WORK, and the work is deterministic: the
/// exact circle tests a pass makes (`PlacementEngine.measured`) and the
/// positions a KD-tree query examines. Those are bounded, so a pass gone
/// quadratic fails on every machine, and a busy one never does. The timings
/// are still printed, as a measurement.
struct PlacementCostTests {
    /// 2,000 markers packed into one city's screen and its overscan, every
    /// one inside the region: the most work one pass can be handed.
    private static func scene(count: Int = 2000) -> (index: PlacementIndex, camera: PlacementTestCamera) {
        let camera = PlacementTestCamera(centre: PlacementFixtures.paris, zoom: 14)
        let candidates = PlacementFixtures.field(
            count: count, centre: camera.centre, spread: camera.visible.width * 0.6, hotspots: 16, seed: 2026
        )
        return (PlacementIndex(candidates), camera)
    }

    private static func medianMs(runs: Int, _ body: () -> Void) -> Double {
        let clock = ContinuousClock()
        var samples: [Double] = []
        for _ in 0..<runs {
            let parts = clock.measure(body).components
            samples.append(Double(parts.seconds) * 1_000 + Double(parts.attoseconds) / 1e15)
        }
        return samples.sorted()[samples.count / 2]
    }

    /// Each candidate tries at most its true point and `displacedSlots`
    /// spiral slots per tier, and a placed circle has only a bounded number
    /// of placed neighbours (they never overlap). So a pass's circle tests
    /// grow linearly with the candidates.
    @Test func aPassDoesWorkLinearInItsCandidates() {
        let (index, camera) = Self.scene()
        let fromScratch = PlacementEngine.measured(camera.snapshot(index))
        #expect(fromScratch.layout.considered == 2000, "every candidate must stand in the region")
        let steady = PlacementEngine.measured(
            camera.zoomed(by: 0.1).snapshot(index, previous: fromScratch.layout)
        )
        let perCandidate = Double(fromScratch.circleTests) / 2000
        let perCandidateSteady = Double(steady.circleTests) / 2000
        print(String(
            format: "[placement-cost] circle tests per candidate: from scratch %.1f, with the last layout %.1f",
            perCandidate, perCandidateSteady
        ))
        #expect(perCandidate <= Self.circleTestsPerCandidate, "from scratch: \(perCandidate) per candidate")
        #expect(perCandidateSteady <= Self.circleTestsPerCandidate, "steady: \(perCandidateSteady) per candidate")
    }

    /// Doubling the candidates on the same screen doubles the work, give or
    /// take: a quadratic pass would quadruple it.
    @Test func doublingTheCandidatesAboutDoublesTheWork() {
        let work = [1000, 2000, 4000].map { count -> Int in
            let (index, camera) = Self.scene(count: count)
            return PlacementEngine.measured(camera.snapshot(index)).circleTests
        }
        print("[placement-cost] circle tests for 1,000 / 2,000 / 4,000 candidates: \(work)")
        for (smaller, larger) in zip(work, work.dropFirst()) {
            #expect(Double(larger) <= 2.6 * Double(max(smaller, 1)), "work grew faster than linear: \(work)")
        }
    }

    /// A KD-tree range query examines about √n positions plus what it finds,
    /// never the whole set.
    @Test func aRangeQueryExaminesFewPositions() {
        let (index, camera) = Self.scene()
        let tree = PlacementKDTree(points: index.candidates.map(\.anchor))
        let visible = camera.visible
        let small = MapRect(
            x: visible.midX - visible.width / 16, y: visible.midY - visible.height / 16,
            width: visible.width / 8, height: visible.height / 8
        )
        var visited = 0
        let found = tree.items(in: small, visited: &visited).count
        let bound = 4 * (Int(Double(index.candidates.count).squareRoot()) + found) + 2 * 64
        print("[placement-cost] range query over 2,000: \(found) found, \(visited) examined (bound \(bound))")
        #expect(visited <= bound, "examined \(visited) for \(found) found")
        #expect(visited < index.candidates.count, "the query examined every position")
    }

    /// Printed only, never asserted: see the type's comment.
    @Test func theTimingsArePrinted() {
        let (index, camera) = Self.scene()
        let first = PlacementEngine.layout(camera.snapshot(index))
        let zoomed = camera.zoomed(by: 0.1)
        let fromScratch = Self.medianMs(runs: 9) { _ = PlacementEngine.layout(camera.snapshot(index)) }
        let steady = Self.medianMs(runs: 9) { _ = PlacementEngine.layout(zoomed.snapshot(index, previous: first)) }
        let candidates = index.candidates
        let build = Self.medianMs(runs: 9) { _ = PlacementIndex(candidates) }
        print(String(
            format: "[placement-cost] this build: pass from scratch %.2f ms, with the last layout %.2f ms,"
                + " index %.2f ms (the 4 ms budget is for -O; see the type's comment)",
            fromScratch, steady, build
        ))
        #expect(first.considered == 2000)
    }

    /// The most exact circle tests one candidate may cost a pass: the bound
    /// `aPassDoesWorkLinearInItsCandidates` holds the engine to.
    static let circleTestsPerCandidate = 200.0
}
