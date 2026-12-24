import XCTest

/// The map under a real finger: what a test reads of it and how it drags it.
/// It has no test of its own.
class MapFingerTestCase: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// The map at `region` (latitude, longitude, degrees), its faces and its
    /// count readable without VoiceOver.
    func open(_ region: String, _ more: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-mock-auto-login", "-idle-calm-off", "-select-tab", "0", "-maps-set-region", region, "-maps-a11y-dump",
        ] + more
        app.launch()
        XCTAssertTrue(countOrFace(in: app).waitForExistence(timeout: 30), "the map never showed a face")
        sleep(6)
        return app
    }

    /// Where the reticle is drawn: the middle of what the bars leave.
    func reticle(in app: XCUIApplication) -> CGPoint {
        CGPoint(x: app.frame.midX, y: app.frame.height * 0.4755)
    }

    /// "Lyon, 3 posts".
    func countButtons(in app: XCUIApplication) -> [XCUIElement] {
        app.buttons.matching(NSPredicate(format: "label MATCHES '.+, [0-9][0-9.,KM]* posts?'")).allElementsBoundByIndex
    }

    func counts(in app: XCUIApplication) -> [String] { countButtons(in: app).map { $0.label } }

    func place(_ label: String) -> String { String(label.prefix { $0 != "," }) }

    func countOrFace(in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'photo' OR label CONTAINS 'video'")).firstMatch
    }

    /// Every face on the screen, whatever VoiceOver calls it.
    func faces(in app: XCUIApplication) -> [String: CGRect] {
        let faces = app.descendants(matching: .any).matching(
            NSPredicate(format: "label MATCHES '.*, (photo|video|text)(, .*)?'")
        )
        var found: [String: CGRect] = [:]
        for face in faces.allElementsBoundByIndex { found[face.label] = face.frame }
        return found
    }

    /// Whether the face whose words start with `words` is on the reticle.
    func isOnReticle(_ words: String?, in app: XCUIApplication) -> Bool {
        guard let words else { return false }
        return faces(in: app).contains { $0.key.hasPrefix(words) && $0.value.contains(reticle(in: app)) }
    }

    func distance(_ frame: CGRect, _ point: CGPoint) -> CGFloat {
        hypot(frame.midX - point.x, frame.midY - point.y)
    }

    /// Drags the map slowly, with no throw, from a corner with no face under
    /// the finger; the pan's own slop is added.
    func drag(_ app: XCUIApplication, by move: CGVector) {
        let long = max(hypot(move.dx, move.dy), 1), slop: CGFloat = 10
        let from = app.coordinate(withNormalizedOffset: CGVector(
            dx: move.dx < 0 ? 0.88 : 0.12, dy: move.dy < 0 ? 0.66 : 0.30
        ))
        let to = from.withOffset(CGVector(
            dx: move.dx + slop * move.dx / long, dy: move.dy + slop * move.dy / long
        ))
        from.press(forDuration: 0.02, thenDragTo: to, withVelocity: 160, thenHoldForDuration: 0.6)
        sleep(3)
    }

    func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        let tree = XCTAttachment(string: XCUIApplication().debugDescription)
        tree.name = name + "-elements"
        tree.lifetime = .keepAlways
        add(tree)
    }
}
