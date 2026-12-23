import CoreLocation
import Testing
import UIKit
@testable import Maps

/// Level 2's rule, counted (#3128): a frame's work follows the faces drawn,
/// which are capped, not the posts received.
@MainActor
struct MapFrameWorkTests {
    /// The records one frame walks with `posts` posts in the view, and what
    /// it draws.
    private func frame(posts: Int) async throws -> (walked: Int, drawn: Int) {
        let home = MapLoadJourney.home
        let rig = try MapLoadRig(posts: [], centre: home, zoom: 13)
        // All of them inside the screen, however many.
        let spacing = (380.0 * 880 / Double(posts)).squareRoot()
        let columns = Int(380 / spacing)
        rig.addFaces(MapLoadRig.field(
            "x", around: home, zoom: 13, rows: posts / columns, columns: columns, spacing: spacing
        ))
        #expect(await rig.rest())
        let before = rig.scene.model.work.walked
        let list = rig.drawOnly()
        return (rig.scene.model.work.walked - before, list.instances.count)
    }

    @Test(arguments: [100, 1_000, 5_000])
    func aFrameWalksTheFacesItDraws(posts: Int) async throws {
        let (walked, drawn) = try await frame(posts: posts)
        #expect(drawn > 0)
        #expect(walked <= 4 * drawn + 200, "\(posts) posts: \(walked) records walked for \(drawn) drawn")
    }
}
