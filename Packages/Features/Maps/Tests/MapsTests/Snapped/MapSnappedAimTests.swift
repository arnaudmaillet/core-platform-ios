import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// The swipe's live target while the finger is down (#2832): the release's
/// own rule, from the scrub's start (#2931); and where the line toward an
/// off-screen target leaves the stage, for its thumbnail.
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

    /// A swipe `dy` points down (the swipe points the way, #2982).
    private func aim(_ dy: CGFloat) -> MapSnappedAim.Aim? {
        MapSnappedAim.aim(MapSnappedAim.Swipe(
            translation: CGVector(dx: 0, dy: dy), origin: origin, onScreen: column,
            offScreen: { [] }, reach: 1_200, focused: "me", seen: []
        ))
    }

    // MARK: - Live, the release's rule

    /// The ranking's first is the plain step's target, on the screen or off
    /// it — the release never disagrees with what the swipe showed. On the
    /// screen (#2982): the faces the corridor meets, first to last along the
    /// way; nothing more than ±45° off it ("side", 84°); then off the screen.
    @Test func theRankingsFirstIsThePlainStepsTarget() {
        let tuning = MapSnappedNavTuning.standard
        for direction in [CGVector(dx: 0, dy: 1), CGVector(dx: 1, dy: 0.1), CGVector(dx: -1, dy: 0), CGVector(dx: 0, dy: -1)] {
            let next = MapSnappedNavigator.next(
                from: origin, direction: direction, onScreen: column, offScreen: { [self.candidate("far", -300, 400)] },
                reach: 1_200, excluding: "me", seen: [], tuning: tuning
            )
            let first = MapSnappedAim.ranked(
                from: origin, direction: direction, onScreen: column, offScreen: { [self.candidate("far", -300, 400)] },
                reach: 1_200, excluding: "me", seen: [], tuning: tuning, whole: false
            ).first
            #expect(next == first, "\(direction)")
        }
        let ranked = MapSnappedAim.ranked(
            from: origin, direction: CGVector(dx: 0, dy: 1), onScreen: column, offScreen: { [self.candidate("e", 200, 1_000)] },
            reach: 1_200, excluding: "me", seen: [], tuning: tuning
        )
        #expect(ranked.map(\.id) == ["b", "c", "d", "e"])
        // To the right: "side" is on the way.
        #expect(MapSnappedNavigator.next(
            from: origin, direction: CGVector(dx: 1, dy: 0.1), onScreen: column, offScreen: { [] }, reach: 1_200,
            excluding: "me", seen: [], tuning: tuning
        )?.id == "side")
    }

    /// Under the scrub's start: no target; past it, the neighbour, on the
    /// screen — or off it, for its thumbnail at the stage's edge.
    @Test func aSwipeAimsFromTheScrubsStart() throws {
        #expect(aim(MapStepScrub.start - 1) == nil)
        let shown = try #require(aim(60))
        #expect(shown.target?.id == "b" && shown.onScreen)
        let off = try #require(MapSnappedAim.aim(MapSnappedAim.Swipe(
            translation: CGVector(dx: 0, dy: -60), origin: origin, onScreen: column,
            offScreen: { [self.candidate("up", 200, -200)] }, reach: 1_200, focused: "me", seen: []
        )))
        #expect(off.target?.id == "up" && !off.onScreen)
    }

    /// Where the line leaves the screen: on a side, or on a corner's curve.
    @Test func theLineLeavesTheScreenOnASideOrACornersCurve() throws {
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
}
