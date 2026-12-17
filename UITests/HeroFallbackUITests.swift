import XCTest

/// The other openings, exercised end-to-end (plan IDs S04, S08, S10–S12, D11):
/// words, which fly through the same hero since #2988, and a map pin — each
/// must land somewhere sane and leave the same nothing behind as the happy
/// path.
final class HeroFallbackUITests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    // MARK: - S04: words through the hero (#2988)

    /// A text post opens through the HERO since #2988 — the text window
    /// (`RevealTransition`) is gone. A shelf's text card on the hashtag page
    /// flies its own twin, the page's words fading in through the ground; the
    /// scripted opener drives it (`-search-open-card`, the fourth card of the
    /// mock's #travel row is words), the swipe closes it, and the checklist
    /// is the one every hero owes: no residue.
    func testATextCardFliesOpenAndClosesClean() {
        let app = launchHeroApp(arguments: ["-open-hashtag", "travel", "-search-open-card", "3"])
        let opened = waitForHeroSettle(in: app, after: 0, "the text card's flight never settled")
        assertHeroResidueClear(opened, "after the text card opened")
        attachHeroEvidence(app, name: "s04-text-card-open")

        let before = opened?.sequence ?? 0
        app.swipeRight()
        let returned = waitForHeroSettle(in: app, after: before, "the text card's close never settled")
        assertHeroResidueClear(returned, "after the text card closed")
        attachHeroEvidence(app, name: "s04-text-card-closed")
    }

    // MARK: - S08: the map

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
