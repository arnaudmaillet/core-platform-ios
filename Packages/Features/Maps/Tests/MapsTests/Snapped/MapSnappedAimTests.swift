import CoreGraphics
import Foundation
import Metal
import Testing
@testable import Maps

/// The swipe's target while the finger is down (#2832): the release's own
/// rule, live; the bow's detents; the edge's arc point; the lift.
@MainActor
struct MapSnappedAimTests {
    private func candidate(_ id: String, _ x: CGFloat, _ y: CGFloat) -> MapSnappedPick.Candidate {
        MapSnappedPick.Candidate(id: id, centre: CGPoint(x: x, y: y))
    }

    private let origin = CGPoint(x: 200, y: 400)
    /// Below the focused face: near, farther, farthest; one aside; one off
    /// the screen below.
    private var column: [MapSnappedPick.Candidate] {
        [candidate("me", 200, 400), candidate("b", 200, 520), candidate("c", 210, 640), candidate("d", 190, 760),
         candidate("side", 380, 420)]
    }

    private func aim(_ dy: CGFloat, speed: CGFloat = 0, draws: Bool, offScreen: [MapSnappedPick.Candidate] = [])
        -> MapSnappedAim.Aim? {
        MapSnappedAim.aim(MapSnappedAim.Swipe(
            translation: CGVector(dx: 0, dy: -dy), speed: speed, origin: origin, onScreen: column,
            offScreen: { offScreen }, reach: 1_200, focused: "me", seen: [], draws: draws
        ))
    }

    // MARK: - Live, the release's rule

    /// The ranking's first is the plain step's target, on the screen or off
    /// it — the release never disagrees with what the swipe showed.
    @Test func theRankingsFirstIsThePlainStepsTarget() {
        let tuning = MapSnappedNavTuning.standard
        for direction in [CGVector(dx: 0, dy: 1), CGVector(dx: 1, dy: 0.1), CGVector(dx: -1, dy: 0), CGVector(dx: 0, dy: -1)] {
            let next = MapSnappedNavigator.next(
                from: origin, direction: direction, onScreen: column, offScreen: { [self.candidate("far", -300, 400)] },
                reach: 1_200, excluding: "me", seen: [], tuning: tuning
            )
            let plain = MapSnappedPick.next(
                from: origin, direction: direction, among: column, excluding: "me", seen: [], tuning: tuning
            )
            if let plain { #expect(next?.id == plain, "on the screen: \(direction)") }
        }
        let ranked = MapSnappedAim.ranked(
            from: origin, direction: CGVector(dx: 0, dy: 1), onScreen: column, offScreen: { [self.candidate("e", 200, 1_000)] },
            reach: 1_200, excluding: "me", seen: [], tuning: tuning
        )
        #expect(ranked.map(\.id) == ["b", "c", "d", "e"], "nearest first, the screen's, then off it within reach")
    }

    /// Too short to be a step: no target; past it, the neighbour, lifted.
    @Test func aSwipeAimsOnlyOnceItCountsAsAStep() throws {
        #expect(aim(20, draws: false) == nil)
        let shown = try #require(aim(60, draws: false))
        #expect(shown.target?.id == "b" && shown.onScreen && shown.detent == 0)
        let off = try #require(MapSnappedAim.aim(MapSnappedAim.Swipe(
            translation: CGVector(dx: 0, dy: 60), speed: 0, origin: origin, onScreen: column,
            offScreen: { [self.candidate("up", 200, -200)] }, reach: 1_200, focused: "me", seen: [], draws: false
        )))
        #expect(off.target?.id == "up" && !off.onScreen, "off the screen: the arc, not a lift")
    }

    // MARK: - The bow

    /// The first detent is wide, then even slices, capped; a flick holds the
    /// first, whatever its length.
    @Test func theDetentsAreWideFirstThenEvenAndCapped() {
        #expect(MapSnappedAim.detent(distance: 60, speed: 0) == 0)
        #expect(MapSnappedAim.detent(distance: 119, speed: 0) == 0, "an ordinary long swipe skips nothing")
        #expect(MapSnappedAim.detent(distance: 120, speed: 0) == 1)
        #expect(MapSnappedAim.detent(distance: 169, speed: 0) == 1)
        #expect(MapSnappedAim.detent(distance: 170, speed: 0) == 2)
        #expect(MapSnappedAim.detent(distance: 2_000, speed: 0) == 4, "about the screen's length")
        #expect(MapSnappedAim.detent(distance: 400, speed: 1_400) == 0, "a flick is the neighbour")
    }

    /// Drawing farther aims one candidate out per detent, drawing back
    /// comes in; past the last, the reach.
    @Test func drawingTheBowAimsFartherOneCandidatePerDetent() {
        #expect(aim(60, draws: true)?.target?.id == "b")
        #expect(aim(130, draws: true)?.target?.id == "c")
        #expect(aim(180, draws: true)?.target?.id == "d")
        #expect(aim(130, draws: true)?.target?.id == "c", "drawing back shortens the shot")
        let past = aim(240, draws: true)
        #expect(past != nil && past?.target == nil && past?.detent == 3, "past the last: the reach")
        #expect(aim(400, speed: 1_400, draws: true)?.target?.id == "b", "a flick: the neighbour")
    }

    // MARK: - The arc's point

    /// Where the line leaves the screen: on a side, or on a corner's curve.
    @Test func theArcStandsWhereTheLineLeavesTheScreen() throws {
        let screen = CGRect(x: 0, y: 0, width: 400, height: 800)
        let right = try #require(MapSnappedAim.edgePoint(from: CGPoint(x: 200, y: 400), direction: CGVector(dx: 1, dy: 0),
                                                          in: screen, corner: 50))
        #expect(abs(right.x - 400) < 1e-6 && abs(right.y - 400) < 1e-6)
        let corner = try #require(MapSnappedAim.edgePoint(from: CGPoint(x: 200, y: 400), direction: CGVector(dx: 1, dy: -2),
                                                           in: screen, corner: 50))
        let centre = CGPoint(x: 350, y: 50)
        #expect(corner.x > centre.x && corner.y < centre.y, "in the top right corner")
        #expect(abs(hypot(corner.x - centre.x, corner.y - centre.y) - 50) < 1e-6, "on its curve")
        #expect(MapSnappedAim.edgePoint(from: CGPoint(x: -10, y: 400), direction: CGVector(dx: 1, dy: 0),
                                        in: screen, corner: 50) == nil)
    }

    /// The edge light's shader, its arc included (#2832), compiles.
    @Test func theEdgeLightsShaderCompilesWithItsArc() throws {
        #expect(MapFreeGlowMetalView.source.contains("float4 arc;"))
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let library = try device.makeLibrary(source: MapFreeGlowMetalView.source, options: nil)
        #expect(library.makeFunction(name: "glowVertex") != nil)
        #expect(library.makeFunction(name: "glowFragment") != nil)
    }

    // MARK: - The lift

    /// The target rises to a full lift, the one it left settles back, and
    /// nothing moves at rest.
    @Test func theTargetLiftsAndTheOneItLeftSettlesBack() {
        var lifts = MapFaceLifts()
        lifts.target = "b"
        for _ in 0..<60 { lifts.step(elapsed: 1.0 / 60) }
        #expect(lifts.level(of: "b") == 1 && !lifts.isMoving)
        lifts.target = "c"
        lifts.step(elapsed: 1.0 / 60)
        #expect(lifts.level(of: "b") < 1 && lifts.level(of: "c") > 0 && lifts.isMoving)
        lifts.target = nil
        for _ in 0..<60 { lifts.step(elapsed: 1.0 / 60) }
        #expect(lifts.level(of: "b") == 0 && lifts.level(of: "c") == 0 && !lifts.isMoving)
    }
}
