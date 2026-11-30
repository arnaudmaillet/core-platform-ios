import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// **A PAN CHANGES NOTHING: THE SAME LAYOUT, TRANSLATED** (#2627).
///
/// On the flat map a pan does not change screen distances. The schedule
/// reuses the last layout while the screen stays in its region, and a pass
/// run anyway over that region answers the same entries, every face moved by
/// exactly the pan.
struct PlacementPanTests {
    private static let pans: [CGVector] = [
        CGVector(dx: 37.25, dy: -21.5), CGVector(dx: -80, dy: 120),
        CGVector(dx: 5, dy: 190), CGVector(dx: -60, dy: -180),
    ]

    @Test(arguments: PlacementFixtures.Scene.allCases)
    func aPanInsideTheRegionGivesTheSameLayoutTranslated(scene: PlacementFixtures.Scene) {
        let index = PlacementIndex(scene.candidates)
        let camera = scene.camera
        let before = PlacementEngine.layout(camera.snapshot(index))
        #expect(!before.entries.isEmpty)
        for pan in Self.pans {
            let panned = camera.moved(by: pan)
            let after = PlacementEngine.layout(PlacementSnapshot(
                index: index, region: before.region, projection: panned.projection, previous: before
            ))
            let fresh = PlacementEngine.layout(PlacementSnapshot(
                index: index, region: before.region, projection: panned.projection
            ))
            #expect(after.entries == before.entries, "\(scene) pan \(pan): the layout changed")
            #expect(fresh.entries == before.entries, "\(scene) pan \(pan): from scratch, the layout changed")

            // Every face on screen moved by exactly the pan (the camera moved
            // by +pan, so the content moved by -pan).
            let old = PlacementFixtures.circles(before, index: index, projection: camera.projection)
            let new = PlacementFixtures.circles(after, index: index, projection: panned.projection)
            let drift = zip(old, new).map { hypot($1.x - $0.x + pan.dx, $1.y - $0.y + pan.dy) }.max() ?? 0
            #expect(drift < 1e-6, "\(scene) pan \(pan): a face drifted \(drift) pt")
        }
    }

    @Test(arguments: PlacementFixtures.Scene.allCases)
    func theScheduleReusesTheLayoutForAPanInsideTheRegion(scene: PlacementFixtures.Scene) {
        let camera = scene.camera
        let region = camera.region()
        let last = PlacementRun(
            camera: PlacementCamera(
                zoom: camera.zoom, visible: camera.visible, isGlobe: false, isMoving: false, time: 0
            ),
            region: region, dataVersion: 1, featuredID: nil
        )
        for pan in Self.pans {
            let panned = camera.moved(by: pan)
            let now = PlacementCamera(
                zoom: panned.zoom, visible: panned.visible, isGlobe: false, isMoving: true, time: 1
            )
            let decision = PlacementSchedule.decide(last: last, camera: now, dataVersion: 1, featuredID: nil)
            #expect(decision == .reuse, "\(scene) pan \(pan)")
        }
        // Past the overscan, the screen leaves the region: a new pass.
        let far = camera.moved(by: CGVector(dx: PlacementTestCamera.screen.width * 2, dy: 0))
        let away = PlacementCamera(zoom: far.zoom, visible: far.visible, isGlobe: false, isMoving: true, time: 1)
        let decision = PlacementSchedule.decide(last: last, camera: away, dataVersion: 1, featuredID: nil)
        #expect(decision == .run(.leftRegion))
    }

    @Test func theRegionHoldsTheScreenWithItsOverscanAndSnapsToBlocks() {
        let camera = PlacementFixtures.Scene.denseCity.camera
        let visible = camera.visible
        let region = camera.region()
        let margin = visible.width * PlacementConfig.default.overscan
        #expect(region.minX <= visible.minX - margin && region.maxX >= visible.maxX + margin)
        let rise = visible.height * PlacementConfig.default.overscan
        #expect(region.minY <= visible.minY - rise && region.maxY >= visible.maxY + rise)
        // A short pan keeps the same blocks most of the time; whatever the
        // region, it is a whole number of blocks.
        let block = Double(sign: .plus, exponent: (visible.width / 2).exponent, significand: 1)
        #expect(region.minX.truncatingRemainder(dividingBy: block) == 0)
        #expect(region.width.truncatingRemainder(dividingBy: block) == 0)
    }
}
