import XCTest

/// A city's flower holds its own posts (#3142): the map opens on Marseille
/// with Paris under the top bar, then a real finger drags it down until
/// Lyon's dot is on the reticle.
final class MapFlowerPlaceUITests: MapFingerTestCase {
    /// With another city's posts round it, Lyon's dot had no room for its
    /// count, and "Paris" was written there. No face is on the reticle, so
    /// the count is the dot's.
    func testACityUnderTheTopBarLeavesTheNextOneItsCount() {
        let app = open("43.2965,5.3698,8")
        defer { app.terminate() }
        // The dot can't be read from here: aim where it is, then around.
        for step in [CGVector(dx: 31.5, dy: 164.5), CGVector(dx: 0, dy: 7), CGVector(dx: 0, dy: -14)] {
            drag(app, by: step)
            keep("dot-step")
            if !counts(in: app).isEmpty { break }
        }
        keep("dot")
        let reticle = reticle(in: app)
        let covering = faces(in: app).filter { $0.value.contains(reticle) }.keys
        XCTAssertTrue(covering.isEmpty, "a face is on the reticle, so the dot proves nothing: \(covering)")
        let strangers = faces(in: app).filter { face, frame in
            face.contains("Paris") && distance(frame, reticle) < 140
        }.keys
        XCTAssertTrue(strangers.isEmpty, "posts of Paris round Lyon's dot: \(strangers)")
        XCTAssertEqual(counts(in: app).map(place), ["Lyon"], "no count: the dot has none, or the reticle missed it")
    }
}
