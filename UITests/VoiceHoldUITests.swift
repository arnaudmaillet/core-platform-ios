import XCTest

/// Does the finger that holds the bar's field keep the recorder, once the
/// composer has taken that field's place (#3170)?
///
/// # Why this is a UITest
///
/// The package tests relay the hold's events by hand. Whether they still come
/// is UIKit's: the bar takes its glass away under a finger already down on it,
/// and a view it hosted anew there would lose the touch. Only a real one says.
///
/// A media page, then text pages. Needs the microphone:
/// `xcrun simctl privacy <udid> grant microphone cn.wynn.core-platform-ios`.
final class VoiceHoldUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// The mock feed's clip, a text page, and one with too few comments for
    /// the read item: its field is alone in the bar.
    private static let pages = ["9", "10", "2"]

    @MainActor func testLetGoSends() {
        for page in Self.pages {
            let (app, field) = open(page)
            hold(field, for: 2.2)
            if page == "9" {
                XCTAssertTrue(app.staticTexts["Comment posted"].waitForExistence(timeout: 8), "the take was not sent")
            }
            expectAtRest(app, field)
        }
    }

    @MainActor func testSlidAwayItIsCancelled() {
        for page in Self.pages {
            let (app, field) = open(page)
            hold(field, for: 1.4, thenBy: CGVector(dx: -80, dy: 0))
            expectAtRest(app, field)
            XCTAssertFalse(app.staticTexts["Comment posted"].exists, "a take thrown away was sent")
        }
    }

    @MainActor func testSlidUpItIsLockedThenThrownAwayOrSent() {
        for page in Self.pages {
            let (app, field) = open(page)
            hold(field, for: 1.4, thenBy: CGVector(dx: 0, dy: -130))
            let send = app.buttons["Send voice message"], bin = app.buttons["Delete recording"]
            XCTAssertTrue(send.waitForExistence(timeout: 4), "the locked take has no send")
            XCTAssertTrue(send.isHittable && bin.isHittable, "something covers the locked take's controls")
            // The page takes no touch meanwhile: the take stays.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).tap()
            XCTAssertTrue(send.exists && bin.exists, "a touch on the page put the take away")
            touch(app.buttons["Pause recording"])
            XCTAssertTrue(app.buttons["Play recording"].waitForExistence(timeout: 4))
            touch(bin)
            expectAtRest(app, field)
            hold(field, for: 1.2, thenBy: CGVector(dx: 0, dy: -130))
            XCTAssertTrue(send.waitForExistence(timeout: 4))
            touch(send)
            expectAtRest(app, field)
        }
    }

    /// A reply is held over the keys: thrown away, it is still being written.
    @MainActor func testAReplyIsHeldOverTheKeys() {
        let (app, _) = open("10")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.62)).press(forDuration: 0.9)
        let reply = app.buttons["Reply"].firstMatch
        XCTAssertTrue(reply.waitForExistence(timeout: 6), "no comment under the finger")
        reply.tap()
        let input = app.textViews.firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 6), "no reply to write")
        sleep(2)
        hold(input, for: 1.4, thenBy: CGVector(dx: -80, dy: 0))
        sleep(1)
        XCTAssertTrue(input.exists && app.keyboards.firstMatch.exists, "the reply went with its take")
    }

    /// A comment's row on the keys: a tap records, the bin stands where the
    /// face was, and the face is back once the take is thrown away.
    @MainActor func testACommentIsRecordedOverTheKeys() {
        let (app, field) = open("10")
        touch(field)
        let microphone = app.buttons["Record voice comment"], bin = app.buttons["Delete recording"]
        XCTAssertTrue(microphone.waitForExistence(timeout: 6), "no microphone on the keys")
        sleep(2)
        for _ in 0..<2 {
            touch(microphone)
            XCTAssertTrue(bin.waitForExistence(timeout: 4), "a tap records nothing")
            sleep(2)
            touch(bin)
            XCTAssertTrue(app.buttons["Switch profile"].waitForExistence(timeout: 4), "the face is not back")
            sleep(1)
        }
        XCTAssertTrue(app.keyboards.firstMatch.exists, "the keys went with the take")
    }

    /// The microphone of a conversation's row is a bar's item, taken away under
    /// the finger that holds it (#3160): the hold goes on, and the item is back
    /// after it. A tap records locked at once; a draft's tap sends.
    @MainActor func testTheRowsMicrophoneIsHeldAndTapped() {
        let app = XCUIApplication()
        app.launchArguments = ["-mock-auto-login", "-open-conversation", "conv-1"]
        app.launch()
        let microphone = app.buttons["Record voice message"], send = app.buttons["Send voice message"]
        XCTAssertTrue(microphone.waitForExistence(timeout: 40), "no microphone in the row")
        sleep(3)
        func expectBack(_ after: String) {
            XCTAssertTrue(microphone.waitForExistence(timeout: 6) && microphone.isHittable, "no microphone after \(after)")
            sleep(1)
        }
        hold(microphone, for: 1.4, thenBy: CGVector(dx: 0, dy: -130))
        XCTAssertTrue(send.waitForExistence(timeout: 4), "the hold was lost with the item")
        touch(app.buttons["Delete recording"])
        expectBack("a take thrown away")
        hold(microphone, for: 1.4, thenBy: CGVector(dx: -120, dy: 0))
        XCTAssertFalse(send.exists, "a take slid away was kept")
        expectBack("a take slid away")
        hold(microphone, for: 2)
        expectBack("a take sent")
        touch(microphone)
        XCTAssertTrue(send.waitForExistence(timeout: 4), "a tap records nothing")
        touch(app.buttons["Delete recording"])
        expectBack("a tapped take")
        let field = app.textViews.firstMatch
        field.tap()
        field.typeText("Hi")
        let text = app.buttons["Send message"]
        XCTAssertTrue(text.waitForExistence(timeout: 4) && text.isHittable, "no send over a draft")
        touch(text)
        XCTAssertTrue(microphone.waitForExistence(timeout: 4), "the draft was not sent")
    }

    // MARK: - The finger

    @MainActor private func open(_ page: String) -> (XCUIApplication, XCUIElement) {
        let app = XCUIApplication()
        app.launchArguments = ["-mock-auto-login", "-open-feed", "-snap-start-index", page]
        app.launch()
        let field = app.descendants(matching: .any)["feed.bar.write"]
        XCTAssertTrue(field.waitForExistence(timeout: 40), "no field in the bar")
        sleep(3)
        return (app, field)
    }

    /// A touch where the control stands: a button drawn under another view
    /// would not hear it.
    @MainActor private func touch(_ control: XCUIElement) {
        control.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    /// Down on the field for `seconds`, then `travel` away, held there a
    /// moment, and up.
    @MainActor private func hold(_ field: XCUIElement, for seconds: TimeInterval, thenBy travel: CGVector? = nil) {
        let start = field.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5))
        guard let travel else { return start.press(forDuration: seconds) }
        start.press(
            forDuration: seconds, thenDragTo: start.withOffset(travel), withVelocity: 160, thenHoldForDuration: 0.8
        )
    }

    /// The bar has its field back, and nothing of the composer is left.
    @MainActor private func expectAtRest(_ app: XCUIApplication, _ field: XCUIElement) {
        XCTAssertTrue(field.waitForExistence(timeout: 6), "the bar has not its field back")
        sleep(1)
        XCTAssertTrue(field.isHittable, "something still covers the field")
        XCTAssertFalse(app.buttons["Send voice message"].exists)
    }
}
