import CoreLocation
import XCTest

/// The location arrow in the map's top bar (#3162), under a real finger.
final class MapLocateUITests: MapFingerTestCase {
    private func arrow(in app: XCUIApplication) -> XCUIElement { app.navigationBars.buttons["map.locate"] }

    private func loader(in app: XCUIApplication) -> XCUIElement {
        app.navigationBars.descendants(matching: .any)["Finding where you are"]
    }

    /// Never asked: the tap asks, then the map goes to where the person is, and
    /// the arrow leaves: nothing is left to ask (#3241).
    func testTheArrowAsksThenGoesToWhereThePersonIs() {
        XCUIDevice.shared.location = XCUILocation(location: CLLocation(latitude: 48.8566, longitude: 2.3522))
        XCUIApplication().resetAuthorizationStatus(for: .location)
        let app = open("40.4,-3.7,6")
        defer { app.terminate() }
        XCTAssertEqual(arrow(in: app).label, "Use your location")
        let search = app.navigationBars.buttons["Search"].frame
        keep("never-asked")
        arrow(in: app).tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.alerts.buttons["Allow While Using App"]
        XCTAssertTrue(allow.waitForExistence(timeout: 20), "the tap asked nothing")
        keep("question")
        allow.tap()
        sleep(8)
        keep("there")
        XCTAssertFalse(arrow(in: app).exists, "the arrow stays once location is allowed")
        XCTAssertEqual(app.navigationBars.buttons["Search"].frame, search, "the search moved")
        XCTAssertTrue(counts(in: app).contains { place($0) == "Paris" }, "not in Paris: \(counts(in: app))")
    }

    /// A post opened and closed under a finger, then another tab and back: the
    /// search, the arrow and the Mapbox mark stand where they stood. A text post
    /// pulled down and a photo slid from the edge: both left the mark 49 pt
    /// too high, and the way back's button did not.
    func testNothingMovesRoundAPostOrAnotherTab() throws {
        // The arrow is there only while location is not allowed (#3241), and
        // another test may have allowed it.
        XCUIApplication().resetAuthorizationStatus(for: .location)
        let app = open("48.8566,2.3522,0.6")
        defer { app.terminate() }
        func frames() -> [CGRect] {
            [app.navigationBars.buttons["Search"], arrow(in: app), app.images["Mapbox"]].map { $0.frame }
        }
        func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
            app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        }
        XCTAssertTrue(app.images["Mapbox"].exists, "no mark to read")
        let before = frames()
        let closes = [("text", at(0.5, 0.3), at(0.5, 0.8)), ("photo", at(0.002, 0.5), at(0.8, 0.5))]
        for (kind, from, to) in closes {
            let face = try XCTUnwrap(faces(in: app).first { $0.key.contains(", \(kind)") }, "no \(kind)").value
            at(0, 0).withOffset(CGVector(dx: face.midX, dy: face.midY)).tap()
            XCTAssertTrue(arrow(in: app).waitForNonExistence(timeout: 10), "\(kind): no post opened")
            sleep(2)
            from.press(forDuration: 0.02, thenDragTo: to)
            XCTAssertTrue(arrow(in: app).waitForExistence(timeout: 10), "\(kind): the post never closed")
            sleep(3)
            keep("\(kind)-closed")
            XCTAssertEqual(frames(), before, "after a \(kind) post")
        }
        app.tabBars.buttons["Messages"].tap()
        sleep(2)
        app.tabBars.buttons["Home"].tap()
        sleep(2)
        XCTAssertEqual(frames(), before, "after another tab")
    }

    /// No position comes: the loader takes the arrow's place, a pan ends the
    /// wait; left alone, the wait ends with a word.
    func testMovingTheMapEndsTheWait() {
        let app = open("48.8566,2.3522,3", ["-current-country", "FR"])
        defer { app.terminate() }
        let place = arrow(in: app).frame
        arrow(in: app).tap()
        XCTAssertTrue(loader(in: app).waitForExistence(timeout: 5), "no loader while it waits")
        XCTAssertEqual(loader(in: app).frame.midX, place.midX, accuracy: 1, "the loader is not in the arrow's place")
        XCTAssertEqual(loader(in: app).frame.width, place.width, accuracy: 1, "the bubble changed width")
        keep("waiting")
        drag(app, by: CGVector(dx: 60, dy: 0))
        XCTAssertTrue(arrow(in: app).waitForExistence(timeout: 5), "the wait outlived the move")
        arrow(in: app).tap()
        let word = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'find where you are'"))
        XCTAssertTrue(word.firstMatch.waitForExistence(timeout: 30), "nothing said the wait was over")
        keep("gave-up")
        XCTAssertTrue(arrow(in: app).waitForExistence(timeout: 5))
    }
}
