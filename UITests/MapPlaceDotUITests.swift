import XCTest

/// A city too near a bigger one shows a small dot (#3161): a real tap on it
/// zooms in until the city has faces of its own.
final class MapPlaceDotUITests: MapFingerTestCase {
    func testTheSmallDotOfAmiensOpensAmiens() throws {
        // Amiens and Paris about 62 pt apart: a dot, no face.
        let app = open("48.4,2.33,11.7")
        defer { app.terminate() }
        keep("dot")
        XCTAssertTrue(faces(in: app).keys.allSatisfy { !$0.contains("Amiens") }, "Amiens has a face already")
        let dot = try XCTUnwrap(
            countButtons(in: app).first { place($0.label) == "Amiens" }, "no dot for Amiens: \(counts(in: app))"
        )
        dot.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        sleep(4)
        keep("opened")
        // Paris was heard; the map went to Amiens, which has faces now: one
        // of them is heard, its count under it.
        XCTAssertEqual(countButtons(in: app).map { place($0.label) }, ["Amiens"], "Amiens did not open")
    }
}
