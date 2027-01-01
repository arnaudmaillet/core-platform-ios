import XCTest

/// The likes balance stands where likes are spent or earned, and leaves the
/// screens where it never moves (#2336, the owner 2026-11-12): Messages (no
/// heart, no spend, no claim) and the map (a tap opens the post, which wears
/// it) lose it — and since #2475 every profile, own or someone else's: the
/// wallet is Settings' (Wallet and Purchases).
///
/// ⚠️ **THE TAB COORDINATORS LIVE IN THE APP TARGET**, which has no unit-test
/// bundle: what each root's header wears is asked here, of the running app,
/// as a member (`-mock-auto-login`).
final class BalanceWhereSpentUITests: XCTestCase {

    override func setUp() { continueAfterFailure = false }

    func testTheBalanceLeavesMessagesTheMapAndTheProfile() {
        let app = XCUIApplication()
        app.launchArguments = ["-mock-auto-login"]
        app.launch()
        let bar = app.tabBars.firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 25), "no tab bar")

        // Messages: its selector over the stacked search, no balance, and no
        // bell: the notifications are Chats' first row (#3259).
        bar.buttons["Messages"].firstMatch.tap()
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Notifications, '"))
        XCTAssertTrue(row.firstMatch.waitForExistence(timeout: 15), "no notifications over the conversations")
        XCTAssertFalse(app.navigationBars.buttons["Notifications"].exists, "the Messages header has a bell")
        XCTAssertTrue(balance(in: app).waitForNonExistence(timeout: 8), "the Messages header wears the balance")

        // Home, the map: `… [search][+]`, no balance.
        bar.buttons["Home"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars.buttons["Search"].waitForExistence(timeout: 15),
                      "the map's header has no search")
        XCTAssertFalse(app.navigationBars.buttons["Notifications"].exists, "the map's header has a bell")
        XCTAssertTrue(balance(in: app).waitForNonExistence(timeout: 8), "the map's header wears the balance")

        // The own profile: `… [⋯ ⚙]`, no balance (#2475); ✎ is the
        // banner's corner (#2914).
        bar.buttons["Profile"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars.buttons["Settings"].waitForExistence(timeout: 15),
                      "the own profile's bar has no Settings")
        XCTAssertTrue(balance(in: app).waitForNonExistence(timeout: 8), "the own profile wears the balance")
        app.terminate()
    }

    /// The balance badge: its bar item reads "Likes balance" (a feature
    /// screen's own badge may surface its button's "Wallet, N likes…").
    private func balance(in app: XCUIApplication) -> XCUIElement {
        app.navigationBars.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'Likes balance' OR label BEGINSWITH 'Wallet'")).firstMatch
    }
}
