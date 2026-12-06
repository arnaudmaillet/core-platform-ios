import Foundation
import Testing
import UIKit
@testable import ThreadKit

/// The quick comment over a post (#2760): the shared composer up over the
/// window, the page held still under it, its draft kept per target, a send
/// that closes it, a failure that keeps the words, and the way to the sheet.
@MainActor
struct QuickComposerTests {
    private struct Refused: Error {}

    private static func window() -> UIWindow {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        return window
    }

    /// Waits for `condition`, a send's task landing; false after a second.
    private static func eventually(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<100 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    /// Up over the whole window, above the page: no touch reaches the page
    /// beneath while it is up — no page change, no side list, no back swipe.
    @Test func itStandsOverTheWholeWindowAndHoldsThePageStill() throws {
        let window = Self.window()
        defer { window.isHidden = true }
        let composer = QuickComposer()
        var states: [Bool] = []
        composer.onPresentedChange = { states.append($0) }
        composer.present(for: "p1", commentCount: 12, in: window)
        let host = try #require(composer.debugHost)
        #expect(host.superview === window && window.subviews.last === host)
        #expect(host.frame == window.bounds)
        #expect(composer.bar.isDescendant(of: host))
        #expect(composer.debugViewCommentsTitle == "View comments (12)")
        #expect(composer.targetID == "p1" && states == [true])
        let below = UIView(frame: window.bounds)
        window.insertSubview(below, belowSubview: host)
        #expect(window.hitTest(CGPoint(x: 200, y: 200), with: nil) === host, "a touch reaches the page")
    }

    /// A touch outside the bar closes it, and only that.
    @Test func aTouchOutsideCloses() {
        let window = Self.window()
        defer { window.isHidden = true }
        let composer = QuickComposer()
        composer.present(for: "p1", commentCount: 0, in: window)
        #expect(composer.debugViewCommentsTitle == "View comments")
        composer.debugTouchOutside()
        #expect(!composer.isPresented && composer.debugHost == nil)
    }

    /// The draft survives a dismissal and comes back for its post only.
    @Test func theDraftIsKeptPerPost() {
        let window = Self.window()
        defer { window.isHidden = true }
        let composer = QuickComposer()
        composer.present(for: "p1", commentCount: 3, in: window)
        composer.bar.draftText = "half a thought"
        composer.dismiss()
        #expect(composer.debugDraft(for: "p1") == "half a thought")
        composer.present(for: "p2", commentCount: 3, in: window)
        #expect(composer.bar.draftText.isEmpty)
        composer.dismiss()
        composer.present(for: "p1", commentCount: 3, in: window)
        #expect(composer.bar.draftText == "half a thought")
    }

    /// A send that lands closes the composer and drops the draft.
    @Test func aSendThatLandsCloses() async {
        let window = Self.window()
        defer { window.isHidden = true }
        let composer = QuickComposer()
        var sent: [(String, String)] = []
        composer.send = { text, id in sent.append((text, id)) }
        composer.present(for: "p1", commentCount: 3, in: window)
        composer.bar.draftText = "so good"
        composer.bar.send()
        #expect(await Self.eventually { !composer.isPresented })
        #expect(sent.map(\.0) == ["so good"] && sent.map(\.1) == ["p1"])
        #expect(composer.debugDraft(for: "p1") == nil)
    }

    /// A failure keeps the composer open with the words, and says so.
    @Test func aFailureKeepsTheWords() async {
        let window = Self.window()
        defer { window.isHidden = true }
        let composer = QuickComposer()
        composer.send = { _, _ in throw Refused() }
        composer.present(for: "p1", commentCount: 3, in: window)
        composer.bar.draftText = "so good"
        composer.bar.send()
        #expect(await Self.eventually { composer.debugViewCommentsTitle == QuickComposer.failureText })
        #expect(composer.isPresented)
        #expect(composer.bar.draftText == "so good")
        #expect(!composer.bar.isSending)
    }

    /// "View comments" closes the composer and hands the post to the sheet.
    @Test func viewCommentsOpensTheSheet() {
        let window = Self.window()
        defer { window.isHidden = true }
        let composer = QuickComposer()
        var opened: [String] = []
        composer.onViewComments = { opened.append($0) }
        composer.present(for: "p1", commentCount: 3, in: window)
        composer.debugTapViewComments()
        #expect(opened == ["p1"])
        #expect(!composer.isPresented)
    }
}
