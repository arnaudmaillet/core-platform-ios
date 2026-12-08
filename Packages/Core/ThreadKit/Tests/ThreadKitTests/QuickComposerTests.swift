import DesignSystem
import EmoteKit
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

    /// A composer the app's keyboard never reaches: the suites run
    /// concurrently, and another test's window or field moves the one
    /// keyboard — its did-hide closed this one mid-send on a loaded runner
    /// (`develop`, 2026-12-06). `debugKeys` drives its keys.
    private static func composer() -> QuickComposer {
        QuickComposer(followsSystemKeyboard: false)
    }

    /// Waits for `condition`, a send's task landing; false after 30 s — a
    /// deadline, not a delay: it returns as soon as the task lands.
    private static func eventually(_ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(30)
        while ContinuousClock.now < deadline {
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
        let composer = Self.composer()
        var states: [Bool] = []
        composer.onPresentedChange = { states.append($0) }
        composer.present(for: "p1", commentCount: 12, in: window)
        let host = try #require(composer.debugHost)
        #expect(host.superview === window && window.subviews.last === host)
        #expect(host.frame == window.bounds)
        #expect(composer.bar.isDescendant(of: host))
        #expect(composer.debugViewCommentsTitle == "View comments" && composer.debugCountBadge == "12")
        #expect(composer.targetID == "p1" && states == [true])
        let below = UIView(frame: window.bounds)
        window.insertSubview(below, belowSubview: host)
        #expect(window.hitTest(CGPoint(x: 200, y: 200), with: nil) === host, "a touch reaches the page")
    }

    /// A touch outside the bar closes it, and only that.
    @Test func aTouchOutsideCloses() {
        let window = Self.window()
        defer { window.isHidden = true }
        let composer = Self.composer()
        composer.present(for: "p1", commentCount: 0, in: window)
        #expect(composer.debugViewCommentsTitle == "View comments" && composer.debugCountBadge == nil)
        composer.debugTouchOutside()
        #expect(!composer.isPresented && composer.debugHost == nil)
    }

    /// The draft survives a dismissal and comes back for its post only.
    @Test func theDraftIsKeptPerPost() {
        let window = Self.window()
        defer { window.isHidden = true }
        let composer = Self.composer()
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
        let composer = Self.composer()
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
        let composer = Self.composer()
        composer.send = { _, _ in throw Refused() }
        composer.present(for: "p1", commentCount: 3, in: window)
        composer.bar.draftText = "so good"
        composer.bar.send()
        #expect(await Self.eventually { composer.debugViewCommentsTitle == QuickComposer.failureText })
        #expect(composer.debugCountBadge == nil, "the count stayed beside the failure")
        #expect(composer.isPresented)
        #expect(composer.bar.draftText == "so good")
        #expect(!composer.bar.isSending)
    }

    /// It grows out of the field that opened it (the owner on the device,
    /// 2026-12-06): on that field's leading edge, a ghost of it riding to the
    /// composer's field as the keys rise and back as they go, the field
    /// hidden meanwhile and back once the composer has gone.
    @Test func itGrowsOutOfTheFieldThatOpenedIt() throws {
        let window = Self.window()
        defer { window.isHidden = true }
        let field = UIView(frame: CGRect(x: 16, y: 800, width: 180, height: 40))
        field.backgroundColor = UIColor(white: 1, alpha: 0.13)
        let words = UILabel(frame: CGRect(x: 14, y: 10, width: 120, height: 20))
        words.text = "Add a comment…"
        field.addSubview(words)
        window.addSubview(field)
        let composer = Self.composer()
        composer.present(for: "p1", commentCount: 3, in: window, from: field)
        let ghost = try #require(composer.debugGhost)
        #expect(ghost.frame == field.frame, "the ghost does not start on the field")
        #expect(composer.bar.alpha == 0)
        #expect(ghost.backgroundColor == field.backgroundColor)
        #expect(field.alpha == 0)
        #expect(abs(composer.bar.frame.minX - field.frame.minX) < 0.5, "the composer is off the field's leading edge")

        composer.debugKeys(up: true)
        #expect(ghost.frame.minX == composer.bar.frame.minX && ghost.frame.width > field.frame.width,
                "the ghost did not grow into the composer's field")
        #expect(composer.bar.alpha == 1 && ghost.alpha == 0)
        #expect(abs((window.bounds.width - composer.bar.frame.maxX) - field.frame.minX) < 0.5,
                "the composer's end is not at the same margin as its start")

        composer.debugKeys(up: false)
        #expect(ghost.frame == field.frame && ghost.alpha == 1 && composer.bar.alpha == 0)
        // Its own did-hide, never the app's: the other tests' composers are
        // up meanwhile.
        composer.debugKeysDidHide()
        #expect(!composer.isPresented && composer.debugGhost == nil)
        #expect(field.alpha == 1 && composer.bar.alpha == 1, "the field or the composer stayed hidden")
    }

    /// No rail slot over the post: the field runs to the end's button, the
    /// composer's end at the same margin as its start (the owner on the
    /// device, 2026-12-06).
    @Test func theFieldTakesTheWholeRow() {
        let window = Self.window()
        defer { window.isHidden = true }
        let composer = Self.composer()
        composer.present(for: "p1", commentCount: 0, in: window)
        #expect(composer.bar.railFace == .noSlot)
        #expect(!composer.bar.keepsRailSlot)
    }

    /// Without a field, it stands at the usual margin, no ghost.
    @Test func withoutAFieldItStandsAtTheMargin() {
        let window = Self.window()
        defer { window.isHidden = true }
        let composer = Self.composer()
        composer.present(for: "p1", commentCount: 0, in: window)
        #expect(composer.debugGhost == nil && composer.bar.alpha == 1)
        #expect(abs(composer.bar.frame.minX - Spacing.lg) < 0.5)
    }

    /// "View comments" closes the composer and hands the post to the sheet.
    @Test func viewCommentsOpensTheSheet() {
        let window = Self.window()
        defer { window.isHidden = true }
        let composer = Self.composer()
        var opened: [String] = []
        composer.onViewComments = { opened.append($0) }
        composer.present(for: "p1", commentCount: 3, in: window)
        composer.debugTapViewComments()
        #expect(opened == ["p1"])
        #expect(!composer.isPresented)
    }

    // MARK: - The tray (#2783)

    /// One dark surface from ~12 pt above "View comments" to the screen's
    /// bottom, behind the keys, its top corners rounded; a dark material, or
    /// opaque near black under Reduce Transparency.
    @Test func theTrayRunsFromAboveTheLineToTheScreensBottom() throws {
        let window = Self.window()
        let composer = Self.composer()
        composer.setEmotes([try #require(EmoteCatalog.shared.emote(id: "noto:1f525"))])
        composer.present(for: "p1", commentCount: 12, in: window)
        composer.debugKeys(up: true)
        let host = try #require(composer.debugHost)
        host.layoutIfNeeded()
        let tray = try #require(composer.debugTray)
        let row = composer.debugEmoteRow
        #expect(tray.frame.minX == 0 && tray.frame.width == host.bounds.width)
        #expect(abs(tray.frame.maxY - host.bounds.maxY) < 0.5, "the tray stops short of the screen's bottom")
        #expect(tray.frame.minY < row.frame.minY && row.frame.maxY <= composer.bar.frame.minY)
        #expect(tray.layer.maskedCorners == [.layerMinXMinYCorner, .layerMaxXMinYCorner])
        #expect(tray.layer.cornerRadius == QuickComposerTray.cornerRadius)
        tray.applyTransparency(reduced: true)
        #expect(tray.effect == nil && tray.backgroundColor == QuickComposerTray.opaqueGround)
        tray.applyTransparency(reduced: false)
        #expect(tray.effect != nil)
        // The keys going: the tray goes down with them, off the screen, then
        // it is gone — never left at the bottom to vanish at once.
        let restTop = tray.frame.minY
        composer.dismiss()
        composer.debugKeys(up: false)
        #expect(abs(tray.transform.ty - (host.bounds.height - restTop)) < 0.5, "the tray stayed at the bottom")
        #expect(composer.bar.transform.ty == tray.transform.ty, "the composer and its tray parted")
        composer.debugKeysDidHide()
        #expect(composer.debugTray == nil, "the tray outlived the composer")
        #expect(tray.transform.isIdentity, "the tray kept its way down for the next opening")
    }

    /// No glass left: the field a plain fill, no glass effect; the keys dark.
    @Test func theComposerWearsNoGlassOnTheTray() {
        let window = Self.window()
        let composer = Self.composer()
        composer.present(for: "p1", commentCount: 0, in: window)
        #expect(composer.bar.material == .tray)
        #expect(composer.bar.field.effect == nil && composer.bar.field.backgroundColor == CommentsInputBar.trayFieldFill)
        #expect(composer.bar.avatarBubble.effect == nil)
        #expect(composer.bar.textView.keyboardAppearance == .dark)
        // Light ink on the dark tray, whatever the system's appearance.
        #expect(composer.bar.overrideUserInterfaceStyle == .dark)
        #expect(composer.bar.traitCollection.userInterfaceStyle == .dark)
        composer.dismiss()
        // Any other composer keeps its glass and the system's keys.
        let glass = CommentsInputBar()
        window.addSubview(glass)
        #expect(glass.material == .glass && glass.field.effect != nil)
        #expect(glass.textView.keyboardAppearance == .default)
        glass.removeFromSuperview()
    }

    /// The row leads with "View comments 12", ONE bubble (`AppButton`, the
    /// count in its words), then the emotes (the owner, 2026-12-08); a drag
    /// that begins on any of them scrolls the row — the buttons give their
    /// touch back.
    @Test func theRowLeadsWithViewCommentsAndScrollsFromAButton() throws {
        let window = Self.window()
        let composer = Self.composer()
        let emotes = ["noto:1f525", "noto:1f44f", "noto:1f60a", "noto:26a1", "noto:1f606", "noto:1f633", "noto:1f923"]
            .compactMap { EmoteCatalog.shared.emote(id: $0) }
        composer.setEmotes(emotes)
        composer.present(for: "p1", commentCount: 12, in: window)
        let host = try #require(composer.debugHost)
        host.layoutIfNeeded()
        let row = composer.debugEmoteRow
        row.layoutIfNeeded()
        let lead = try #require(row.leadingItem)
        #expect(lead.frame.minX == 0 && lead.frame.width > 40, "View comments is not the row's first item")
        let bubble = try #require(lead as? AppButton, "View comments is not one bubble")
        #expect(bubble.content.title == "View comments" && bubble.content.count == 12)
        // The field's own fill, white ink: one family on the tray.
        #expect(bubble.prominentColor == CommentsInputBar.trayFieldFill && bubble.inkColor == .white)
        #expect(lead.frame.width >= bubble.intrinsicContentSize.width + 2 * QuickComposerEmoteRow.bubbleExtraPadding - 1)
        #expect(row.emotesStart == lead.frame.maxX + QuickComposerEmoteRow.leadingGap)
        #expect(lead.frame.height == QuickComposerEmoteRow.bubbleHeight && abs(lead.frame.midY - row.bounds.midY) < 0.5)
        #expect(composer.bar.frame.minY - row.frame.maxY >= 8, "the row presses on the field")
        #expect(row.debugTargetFrame(0).minX == row.emotesStart)
        #expect(composer.debugViewCommentsTitle == "View comments" && composer.debugCountBadge == "12")
        #expect(row.touchesShouldCancel(in: UIButton()), "a drag begun on a button would not scroll")
        #expect(row.canCancelContentTouches)
        composer.debugTapViewComments()
        composer.debugKeysDidHide()
        // Up again: the line is still the row's first item.
        composer.present(for: "p1", commentCount: 3, in: window)
        composer.debugHost?.layoutIfNeeded()
        #expect(row.leadingItem?.superview === row && composer.debugCountBadge == "3")
        composer.dismiss()
    }

    /// The row: the host's order, each once, no counts; a tap WRITES the
    /// emote (an emoji as itself, a house emote as `:name:`), never sends,
    /// and every target is 44 pt tall.
    @Test func anEmoteTapWritesItIntoTheComment() throws {
        let window = Self.window()
        let composer = Self.composer()
        let fire = try #require(EmoteCatalog.shared.emote(id: "noto:1f525"))
        let lol = try #require(EmoteCatalog.shared.emote(id: "lol"))
        composer.setEmotes([fire, lol])
        var sent: [String] = []
        composer.send = { text, _ in sent.append(text) }
        composer.present(for: "p1", commentCount: 0, in: window)
        composer.debugHost?.layoutIfNeeded()
        let row = composer.debugEmoteRow
        #expect(row.emotes == [fire, lol])
        #expect(row.debugTargetFrame(0).height >= 44)
        composer.bar.draftText = "Nice "
        row.debugTap(0)
        row.debugTap(1)
        #expect(composer.bar.draftText == "Nice 🔥:lol:")
        #expect(sent.isEmpty, "an emote tap sent the comment")
        #expect(composer.isPresented, "an emote tap closed the composer")
        composer.dismiss()
    }

    /// A tap on an emote with the field focused writes it AT THE CARET, not
    /// at the end (#2783's done-when): the caret mid-text, the emote lands
    /// there, the caret after it — so a second tap follows the first.
    @Test func anEmoteTapWritesAtTheCaretMidText() throws {
        let window = Self.window()
        let composer = Self.composer()
        let fire = try #require(EmoteCatalog.shared.emote(id: "noto:1f525"))
        let lol = try #require(EmoteCatalog.shared.emote(id: "lol"))
        composer.setEmotes([fire, lol])
        composer.present(for: "p1", commentCount: 0, in: window)
        composer.debugHost?.layoutIfNeeded()
        composer.bar.draftText = "Nice post"
        let field = composer.bar.debugTextView
        try #require(field.becomeFirstResponder(), "the field could not take the caret")
        field.selectedRange = NSRange(location: 4, length: 0)
        composer.debugEmoteRow.debugTap(0)
        composer.debugEmoteRow.debugTap(1)
        #expect(composer.bar.draftText == "Nice🔥:lol: post", "the emote went to the end, not the caret")
        // What follows the caret is the rest of the words: it sits after the
        // emotes (a house emote is one attachment in the field, `:lol:` in
        // the draft).
        let stored = field.attributedText.string as NSString
        #expect(field.selectedRange.length == 0)
        #expect(stored.substring(from: field.selectedRange.location) == " post", "the caret did not follow the emotes")
        field.resignFirstResponder()
        composer.dismiss()
    }
}
