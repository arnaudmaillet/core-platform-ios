import XCTest

/// Guest mode, end to end, through real taps (`dev/GUEST_MODE_REPORT.md` §6.7).
///
/// A `-guest` run starts signed out against a mock whose edge refuses a
/// guest's writes (`MockEdgePolicy`), and takes its `-open-*` deep links as
/// that guest. What these assert is what a unit test cannot reach: that the
/// gate's sheet is the one that appears, that closing it leaves the guest
/// where they were, and that signing in from it lands the action they started
/// without moving them.
final class GuestModeUITests: XCTestCase {

    override func setUp() { continueAfterFailure = false }

    /// A post a guest may read: its author is public. A private author's
    /// posts read as not found to a guest (viewer-aware reads, #447), and
    /// the mock's post-0001 is by one (`MockSocialDataset
    /// .isRelationshipsPrivate`: index % 9 < 4).
    private static let publicPost = "post-0005"

    /// How long one step of a flow may take to show: a sheet, a field, the
    /// next screen. A wait returns as soon as the element is there, so this
    /// only bounds a failure. GitHub's macOS runners (three cores, iOS 26)
    /// take several times longer than a local Mac: the 5–10 s waits these
    /// steps had failed there while the whole class passed locally (#2389).
    ///
    /// For the same reason the `-guest-sign-in-after` and
    /// `-guest-sign-out-after` delays below, which count from the launch,
    /// leave the guest half of a test room to finish before the account
    /// changes under it.
    private static let step: TimeInterval = 20

    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-guest", "-welcome-gift-reset"] + arguments
        app.launch()
        return app
    }

    private func staticText(beginningWith prefix: String, in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    /// The sign-in sheet's bar (#1969): one title, whatever opened it.
    private func signInSheet(in app: XCUIApplication) -> XCUIElement {
        app.navigationBars["Log in or sign up"]
    }

    /// The guest bar holds only what a guest can use (#626): Home and
    /// Settings — no Messages — with Sign in in Home's top bar (#2489).
    /// Settings is the tab's root, with the bar still under it. Signing in
    /// turns the bar back into the member's, and Sign in into the "+",
    /// without a tap.
    func testTheGuestBarHoldsOnlyWhatAGuestCanUseUntilTheySignIn() {
        let app = launch(["-guest-sign-in-after", "45"])
        let bar = app.tabBars.firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 25), "no tab bar")
        let settings = bar.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: Self.step), "the guest bar has no Settings")
        XCTAssertTrue(app.navigationBars.buttons["Sign in"].exists, "Home's top bar has no Sign in")
        XCTAssertFalse(bar.buttons["Sign in"].exists, "Sign in is still in the tab bar")
        XCTAssertFalse(bar.buttons["Messages"].exists, "Messages is in the guest bar")

        settings.tap()
        XCTAssertTrue(app.staticTexts["Playback and Sound"].waitForExistence(timeout: Self.step),
                      "Settings is not the tab's root")
        XCTAssertTrue(bar.isHittable, "the bar left with the Settings root")

        XCTAssertTrue(bar.buttons["Messages"].waitForExistence(timeout: 90), "signing in did not bring Messages back")
        XCTAssertTrue(bar.buttons["Profile"].exists, "the member bar has no Profile")
        XCTAssertFalse(bar.buttons["Create"].exists, "the \"+\" is still in the tab bar")
        XCTAssertFalse(bar.buttons["Settings"].exists, "the guest's Settings tab outlived the sign-in")
        bar.buttons["Home"].firstMatch.tap()
        let create = app.navigationBars.buttons["Create"]
        XCTAssertTrue(create.waitForExistence(timeout: Self.step),
                      "Home's top bar has no \"+\": \(app.navigationBars.buttons.allElementsBoundByIndex.map { $0.label })")
    }

    /// No bell, no balance and no Shop in a guest's bars (#1146, the owner
    /// 2026-10-14) — Home and Settings — and signing in brings them back
    /// without a relaunch: the bell, on Home. No header wears the balance,
    /// the map's (#2336) nor the own profile's (#2475).
    func testAGuestSeesNoBellBalanceOrShopUntilTheySignIn() {
        let app = launch(["-guest-sign-in-after", "60"])
        let bar = app.tabBars.firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 25), "no tab bar")
        // The app opens on the map (#2453).
        let search = app.navigationBars.buttons["Search"]
        XCTAssertTrue(search.waitForExistence(timeout: 15), "Home's header has no search")
        assertNoMemberItems(in: app, on: "Home")

        // Signed in (`-guest-sign-in-after`): Home re-dressed in place,
        // and the own profile in the bar.
        XCTAssertTrue(bar.buttons["Profile"].waitForExistence(timeout: 90), "signing in did not bring Profile back")
        bar.buttons["Home"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars.buttons["Notifications"].waitForExistence(timeout: Self.step),
                      "signing in did not bring Home's bell back")
        XCTAssertFalse(balance(in: app).exists, "the member's map wears the balance (#2336)")
        bar.buttons["Profile"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars.buttons["Settings"].waitForExistence(timeout: Self.step),
                      "the own profile's bar has no Settings")
        XCTAssertFalse(balance(in: app).exists, "the own profile wears the balance (#2475)")
    }

    /// Signing out takes the bell, the balance and the Shop off Home, in
    /// place (#1146). The member's Home wears the bell and no
    /// balance (#2336), so the bell is what comes and goes there.
    func testSigningOutTakesTheMemberItemsAway() {
        let app = launch(["-guest-sign-in-after", "30", "-guest-sign-out-after", "60"])
        let bar = app.tabBars.firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 25), "no tab bar")
        // The app opens on the map (#2453).
        XCTAssertTrue(app.navigationBars.buttons["Search"].waitForExistence(timeout: 15), "Home's header has no search")
        let bell = app.navigationBars.buttons["Notifications"]
        XCTAssertTrue(bell.waitForExistence(timeout: 60), "the member's Home never showed the bell")
        XCTAssertFalse(balance(in: app).exists, "the member's map wears the balance (#2336)")
        // ⚠️ WAIT FOR THE SETTLED GUEST BAR, NOT FOR ONE ABSENCE OF THE BELL.
        // The sign-out re-dresses the tab bar (`setTabs(animated:)`) and swaps
        // Home's leading item in the same turn, both animated: one snapshot
        // in between lacked the bell, the next had it again, still fading out,
        // and the absence check below read it (hero-uitests run 44723558388,
        // PR #2510). The guest's markers first — Sign in in Home's top bar
        // (#2489), Profile out of the tab bar — then a fresh wait for the bell
        // to go, and a short window it has to stay gone through.
        XCTAssertTrue(app.navigationBars.buttons["Sign in"].waitForExistence(timeout: 90),
                      "signing out did not bring the guest's Sign in")
        XCTAssertTrue(bar.buttons["Profile"].waitForNonExistence(timeout: Self.step),
                      "signing out left Profile in the bar")
        XCTAssertTrue(bell.waitForNonExistence(timeout: Self.step), "signing out left Home's bell")
        assertStaysAbsent(bell, for: 3, "Home's bell came back after signing out")
        assertNoMemberItems(in: app, on: "Home after signing out")
    }

    /// `element` is absent now and through the next `duration` seconds:
    /// one `waitForNonExistence` passes on a single snapshot, which an
    /// animation between two bars can provide.
    private func assertStaysAbsent(
        _ element: XCUIElement, for duration: TimeInterval, _ message: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let deadline = Date().addingTimeInterval(duration)
        repeat {
            XCTAssertFalse(element.exists, message, file: file, line: line)
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        } while Date() < deadline
    }

    /// A pushed profile: no balance for a guest (#1146).
    func testAGuestsPushedProfileHasNoBalance() {
        let app = launch(["-open-profile", "prof-1"])
        let follow = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'Follow'")).firstMatch
        XCTAssertTrue(follow.waitForExistence(timeout: 25), "the profile never showed")
        assertNoMemberItems(in: app, on: "a pushed profile")
    }

    /// The balance badge: its bar item reads "Likes balance" (a feature
    /// screen's own badge may surface its button's "Wallet, N likes…").
    private func balance(in app: XCUIApplication) -> XCUIElement {
        app.navigationBars.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'Likes balance' OR label BEGINSWITH 'Wallet'")).firstMatch
    }

    private func assertNoMemberItems(in app: XCUIApplication, on screen: String, file: StaticString = #filePath, line: UInt = #line) {
        let bars = app.navigationBars
        XCTAssertFalse(balance(in: app).exists, "\(screen) shows a guest the balance", file: file, line: line)
        XCTAssertFalse(bars.buttons["Notifications"].exists, "\(screen) shows a guest the bell", file: file, line: line)
        XCTAssertFalse(bars.buttons["Shop"].exists, "\(screen) shows a guest the Shop", file: file, line: line)
    }

    /// One tap on the guest's Sign in, in Home's top bar (#2489), opens
    /// the login sheet — no create menu.
    func testTheSignInBubbleOpensTheSheetInOneTap() {
        let app = launch([])
        let signIn = app.navigationBars.buttons["Sign in"]
        XCTAssertTrue(signIn.waitForExistence(timeout: 25), "Home's top bar has no Sign in")
        signIn.tap()
        let email = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] 'with email'")).firstMatch
        XCTAssertTrue(email.waitForExistence(timeout: Self.step), "the bubble did not open the login sheet")
        XCTAssertFalse(app.buttons["Text Post"].exists, "the create menu opened for a guest")
    }

    /// A gated action asks, under the sheet's one title; a swipe down closes
    /// it and leaves the guest on the screen they were reading.
    func testClosingTheSignUpSheetLeavesTheGuestWhereTheyWere() {
        let (app, follow, prompt) = askToFollowAsGuest()
        // The swipe down, from the grabber above the bar, to the bottom of
        // the screen.
        let grabber = prompt.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: -0.2))
        grabber.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))

        XCTAssertTrue(prompt.waitForNonExistence(timeout: Self.step), "the sign-up sheet did not close")
        XCTAssertTrue(follow.waitForExistence(timeout: Self.step), "closing the sheet moved the guest off the profile")
    }

    /// × closes the sheet at once (#1969), the same exit as the swipe.
    func testTheCloseItemClosesTheSignUpSheet() {
        let (_, follow, prompt) = askToFollowAsGuest()
        let close = prompt.buttons["auth.methods.close"]
        XCTAssertTrue(close.waitForExistence(timeout: Self.step), "the sheet's bar has no close item")
        XCTAssertTrue(prompt.buttons["auth.methods.help"].exists, "the sheet's bar has no help item")
        close.tap()

        XCTAssertTrue(prompt.waitForNonExistence(timeout: Self.step), "× did not close the sign-up sheet")
        XCTAssertTrue(follow.waitForExistence(timeout: Self.step), "closing the sheet moved the guest off the profile")
    }

    /// A guest taps Follow on a profile: its Follow button and the sheet's bar.
    private func askToFollowAsGuest() -> (XCUIApplication, XCUIElement, XCUIElement) {
        let app = launch(["-open-profile", "prof-1"])
        // By its LABEL, whatever its type (#1154): Follow is a toggle
        // (`AppButton.isToggle`), which XCUITest lists as a toggle, not a
        // button — `app.buttons["Follow"]` found nothing.
        let follow = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'Follow'")).firstMatch
        XCTAssertTrue(follow.waitForExistence(timeout: 25), "the profile has no Follow button")
        follow.tap()

        let prompt = signInSheet(in: app)
        XCTAssertTrue(prompt.waitForExistence(timeout: Self.step), "Follow did not ask the guest to sign up")
        return (app, follow, prompt)
    }

    /// The whole loop: a guest reads a post and its comments, likes it (the
    /// rail's like stakes a point), signs in from the sheet with a code sent
    /// to the mock's demo address — and is still on that post, with the like
    /// landed.
    func testAGuestsLikeLandsAfterSigningInFromTheSheet() {
        let app = launch(["-open-post", Self.publicPost])
        let (like, prompt) = likeAsGuest(in: app)

        continueWithEmail("demo@example.com", code: "123456", in: app)

        XCTAssertTrue(prompt.waitForNonExistence(timeout: 15), "signing in did not close the sheet")
        assertLikeLanded(like, in: app)
    }

    /// A new address signs up from the sheet — code, birthday, consent,
    /// username — and the like the guest started lands on the post they were
    /// reading (#444).
    func testAGuestSignsUpByCodeAndTheirLikeLands() {
        let app = launch(["-open-post", Self.publicPost])
        let (like, prompt) = likeAsGuest(in: app)

        continueWithEmail("new.guest@example.com", code: "123456", in: app)
        let birthday = app.buttons["Continue"]
        XCTAssertTrue(app.staticTexts["When\u{2019}s Your Birthday?"].waitForExistence(timeout: Self.step), "no birthday step")
        birthday.tap()
        let agree = app.buttons["Agree and Continue"]
        XCTAssertTrue(agree.waitForExistence(timeout: Self.step), "no consent step")
        agree.tap()
        let handle = app.textFields["signup.handle"]
        XCTAssertTrue(handle.waitForExistence(timeout: Self.step), "no username step")
        handle.typeText("new.guest")
        XCTAssertTrue(staticText(beginningWith: "@new.guest is available", in: app).waitForExistence(timeout: Self.step),
                      "the username was never checked")
        app.buttons["Create Account"].tap()

        XCTAssertTrue(prompt.waitForNonExistence(timeout: 15), "signing up did not close the sheet")
        // A new member is offered a passkey once the sheet has gone (#840).
        let offer = app.alerts["Sign In Faster With a Passkey"]
        XCTAssertTrue(offer.waitForExistence(timeout: Self.step), "the sign-up did not offer a passkey")
        offer.buttons["Not Now"].tap()
        XCTAssertTrue(offer.waitForNonExistence(timeout: Self.step), "Not Now did not put the offer away")
        assertLikeLanded(like, in: app)
    }

    /// The post's comment field, in its toolbar (#3090), invites a guest to
    /// sign up, and opens the sheet in place of the composer.
    func testAGuestsCommentAsksThemToSignUp() {
        let app = launch(["-open-post", Self.publicPost])
        let field = commentField(in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 25), "the post's toolbar has no comment field")
        field.tap()
        XCTAssertTrue(signInSheet(in: app).waitForExistence(timeout: Self.step), "commenting did not ask the guest to sign up")
    }

    // MARK: Steps

    private func commentField(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Sign up to comment'")).firstMatch
    }

    /// Opens the post's sign-up sheet by liking it as a guest: the like
    /// button and the sheet's bar. `-open-post` opens
    /// the vertical feed (#1577, one post screen): its rail's heart.
    private func likeAsGuest(in app: XCUIApplication) -> (XCUIElement, XCUIElement) {
        let like = app.buttons["Like"]
        XCTAssertTrue(like.waitForExistence(timeout: 25), "the post never showed its like button")
        // The comments are readable; writing one is what needs an account.
        XCTAssertTrue(commentField(in: app).waitForExistence(timeout: Self.step), "the post's toolbar has no comment field")
        XCTAssertFalse(like.isSelected, "a guest's heart is filled")
        like.tap()
        // The sheet's one title (#1969): never the welcome gift, nor an
        // amount of likes (#1146, the owner 2026-10-14).
        let prompt = signInSheet(in: app)
        XCTAssertTrue(prompt.waitForExistence(timeout: Self.step), "like did not ask the guest to sign up")
        return (like, prompt)
    }

    /// "Continue with email": the address, then the six digits (the step
    /// submits on the sixth). A method is a list row, so it is matched at any
    /// type.
    private func continueWithEmail(_ address: String, code: String, in app: XCUIApplication) {
        let email = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] 'with email'")).firstMatch
        XCTAssertTrue(email.waitForExistence(timeout: Self.step), "the sheet offers no email sign-in")
        email.tap()
        let field = app.textFields["signup.email"]
        XCTAssertTrue(field.waitForExistence(timeout: Self.step), "the email step never appeared")
        // Return is the step's Go: it sends the code.
        field.typeText("\(address)\n")
        let codeField = app.textFields["signup.code"]
        XCTAssertTrue(codeField.waitForExistence(timeout: Self.step), "the code step never appeared")
        codeField.typeText(code)
    }

    /// The replayed like fills the heart — even when the account already
    /// liked the post, as this simulator's may from an earlier run: a guest's
    /// tap never takes a like back — and the viewer is still on the post,
    /// pushed where they were: its heart and its back button. The count is
    /// not asked: signing in reads the post again before the like is sent.
    private func assertLikeLanded(_ like: XCUIElement, in app: XCUIApplication) {
        let landed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: like)
        XCTAssertEqual(XCTWaiter.wait(for: [landed], timeout: Self.step), .completed, "the like did not land")
        XCTAssertTrue(commentField(in: app).waitForNonExistence(timeout: Self.step), "the member is still asked to sign up")
        XCTAssertTrue(like.exists, "signing in moved the viewer off the post")
        XCTAssertTrue(app.navigationBars.buttons["Back"].firstMatch.exists, "signing in reset the post's stack")
    }
}
