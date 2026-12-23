import XCTest

/// The one count of the wide views (#3103), under a real finger: it passes
/// from one city to the next and opens the place's page. The test first
/// proves the reticle reached the city, so a drag that stops short fails
/// instead of passing with no count.
final class MapPlaceCountUITests: MapFingerTestCase {
    /// Lyon to Marseille: the count moves, then its tap opens the page.
    func testTheCountPassesToTheNextCityAndOpensItsPage() throws {
        let app = open("45.764,4.8357,8")
        defer { app.terminate() }
        XCTAssertEqual(counts(in: app).map(place), ["Lyon"], "the map opens on Lyon")

        // Marseille's faces are laid out again once Lyon's lets go: aim at
        // the nearest until one is on the reticle.
        let reticle = reticle(in: app)
        var aimed: String?
        for _ in 0..<5 where !isOnReticle(aimed, in: app) {
            let nearest = try XCTUnwrap(
                faces(in: app).filter { $0.key.contains("Marseille") }
                    .min { distance($0.value, reticle) < distance($1.value, reticle) },
                "no face of Marseille on the screen: \(faces(in: app).keys.sorted())"
            )
            // Heard, the face leaves its place to the count (VoiceOver).
            aimed = nearest.key.components(separatedBy: ", Marseille").first
            drag(app, by: CGVector(dx: reticle.x - nearest.value.midX, dy: reticle.y - nearest.value.midY))
        }
        keep("marseille")
        XCTAssertTrue(isOnReticle(aimed, in: app), "the reticle never reached Marseille: nothing is proven")
        XCTAssertEqual(counts(in: app).map(place), ["Marseille"], "the count passes to Marseille, and is the only one")

        let count = try XCTUnwrap(countButtons(in: app).first)
        count.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: count)
        XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 8), .completed, "the map is still there")
        sleep(1)
        keep("page")
        XCTAssertTrue(app.staticTexts["Marseille"].firstMatch.exists, "the page opened is not Marseille's")
    }
}
