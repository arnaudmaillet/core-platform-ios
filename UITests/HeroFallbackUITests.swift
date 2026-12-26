import XCTest

/// The degradations, exercised end-to-end (plan IDs S04, S08, S10–S12, D11):
/// every way a post opens when there is nothing to fly, or the thing to fly
/// is late, failing, or gone — each must land somewhere sane and leave the
/// same nothing behind as the happy path.
final class HeroFallbackUITests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    // MARK: - S04/S08: the plain push, via the Maps text pin

    /// A text pin opens with the stack's own PUSH (#2015, every text post
    /// since #3019) — the scripted opener drives it, the swipe closes it with
    /// the pop, and the checklist is the same one the hero owes: no card, no
    /// flight, still zero residue.
    func testATextPinPushesAndPopsClean() {
        let app = launchHeroApp(arguments: ["-maps-open-first-text-pin"])
        let opened = waitForThePage(in: app)
        assertHeroResidueClear(opened, "after the push opened")
        attachHeroEvidence(app, name: "s04-text-push-open")

        let before = opened?.sequence ?? 0
        app.swipeRight()
        let returned = waitForHeroSettle(in: app, after: before, "the pop never settled")
        assertHeroResidueClear(returned, "after the pop")
        assertTheMapIsBack(in: app)
        attachHeroEvidence(app, name: "s04-text-push-closed")
    }

    /// The media pin flies a PinCardView — the Maps side of the shared
    /// machinery, smoke-tested through the same checklist.
    func testAMediaPinFliesAndReturns() {
        let app = launchHeroApp(arguments: ["-maps-open-first-pin", "-maps-force-video"])
        let opened = waitForThePage(in: app)
        assertHeroResidueClear(opened, "after the pin opened")
        attachHeroEvidence(app, name: "s08-pin-open")

        let before = opened?.sequence ?? 0
        back(in: app).tap()
        let returned = waitForHeroSettle(in: app, after: before, "the pin return never settled")
        assertHeroResidueClear(returned, "after the pin return")
        assertTheMapIsBack(in: app)
        attachHeroEvidence(app, name: "s08-pin-returned")
    }
    /// The same flight closed by the finger, let go as it still moves: the
    /// map is back and takes the next touch.
    func testAMediaPinClosesUnderAFlick() { closeAMediaPin(velocity: .fast, holding: 0, name: "s08-pin-flicked") }

    /// And carried slowly, held, then let go at rest.
    func testAMediaPinClosesUnderASlowDrag() { closeAMediaPin(velocity: .slow, holding: 0.3, name: "s08-pin-dragged") }

    private func closeAMediaPin(velocity: XCUIGestureVelocity, holding: TimeInterval, name: String) {
        let app = launchHeroApp(arguments: ["-maps-open-first-pin", "-maps-force-video"])
        let opened = waitForThePage(in: app)
        assertHeroResidueClear(opened, "after the pin opened")

        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.45))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.45))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: velocity, thenHoldForDuration: holding)

        let returned = waitForHeroSettle(in: app, after: opened?.sequence ?? 0, "the dragged return never settled")
        assertHeroResidueClear(returned, "after the dragged return")
        assertTheMapIsBack(in: app)
        attachHeroEvidence(app, name: name)
    }

    // MARK: Steps

    private func back(in app: XCUIApplication) -> XCUIElement { app.navigationBars.buttons["Back"].firstMatch }

    /// ⚠️ THE FIRST SETTLE IS THE LAUNCH'S, not the page's: the opener waits
    /// for the map's pins, and a gesture made at the first settle moved the
    /// map. The page is there with its way back; then its own flight settles.
    private func waitForThePage(in app: XCUIApplication) -> HeroProbe? {
        XCTAssertTrue(back(in: app).waitForExistence(timeout: 30), "the opener opened no page")
        return waitForHeroSettle(in: app, after: 0, "the opening never settled")
    }

    private func assertTheMapIsBack(in app: XCUIApplication) {
        XCTAssertTrue(back(in: app).waitForNonExistence(timeout: 10), "the page is still there")
        let tab = app.tabBars.buttons.firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 10) && tab.isHittable, "the map is not back under the finger")
    }
}
