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
        let opened = waitForHeroSettle(in: app, after: 0, "the text-pin push never settled")
        assertHeroResidueClear(opened, "after the push opened")
        attachHeroEvidence(app, name: "s04-text-push-open")

        let before = opened?.sequence ?? 0
        app.swipeRight()
        let returned = waitForHeroSettle(in: app, after: before, "the pop never settled")
        assertHeroResidueClear(returned, "after the pop")
        attachHeroEvidence(app, name: "s04-text-push-closed")
    }

    /// The media pin flies a PinCardView — the Maps side of the shared
    /// machinery, smoke-tested through the same checklist.
    func testAMediaPinFliesAndReturns() {
        let app = launchHeroApp(arguments: ["-maps-open-first-pin", "-maps-force-video"])
        let opened = waitForHeroSettle(in: app, after: 0, "the pin flight never settled")
        assertHeroResidueClear(opened, "after the pin opened")
        attachHeroEvidence(app, name: "s08-pin-open")

        let before = opened?.sequence ?? 0
        app.navigationBars.buttons.firstMatch.tap()
        let returned = waitForHeroSettle(in: app, after: before, "the pin return never settled")
        assertHeroResidueClear(returned, "after the pin return")
        attachHeroEvidence(app, name: "s08-pin-returned")
    }
}
