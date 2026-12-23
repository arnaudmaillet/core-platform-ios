import Testing
import UIKit
@testable import Maps

/// The grounds behind the map (#3135): black shows round the canvas as it
/// steps back under a flight, never through it.
@MainActor
struct MapScreenGroundTests {
    /// The canvas carries the page's ground under the map, so a cold start
    /// and a dip on a far move (`dip`) show no black.
    @Test func aMapNotDrawnYetShowsThePagesGround() throws {
        let ground = try #require(MapboxCanvasView(frame: .zero).backgroundColor)
        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: style)
            #expect(ground.resolvedColor(with: traits) == UIColor.systemBackground.resolvedColor(with: traits))
        }
    }
}
