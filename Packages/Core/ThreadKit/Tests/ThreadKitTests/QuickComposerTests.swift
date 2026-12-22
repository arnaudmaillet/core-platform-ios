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
        // It lands on the composer's field, after its avatar (#2913).
        let landing = composer.bar.convert(composer.bar.field.frame, to: composer.debugHost)
        #expect(abs(ghost.frame.minX - landing.minX) < 0.5 && abs(ghost.frame.width - landing.width) < 0.5,
                "the ghost did not grow into the composer's field: \(ghost.frame) vs \(landing)")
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

    /// A field further in than the composer's margin — a bar's, #3090 — is
    /// where the ghost starts, never where the composer stands.
    @Test func aBarsFieldLeavesTheComposerItsMargins() throws {
        let window = Self.window()
        defer { window.isHidden = true }
        let field = UIView(frame: CGRect(x: 88, y: 790, width: 200, height: 48))
        window.addSubview(field)
        let composer = Self.composer()
        composer.present(for: "p1", commentCount: 3, in: window, from: field)
        #expect(composer.debugGhost?.frame == field.frame)
        composer.debugKeys(up: true)
        #expect(abs(composer.bar.frame.minX - Spacing.lg) < 0.5)
        #expect(abs(window.bounds.width - composer.bar.frame.maxX - Spacing.lg) < 0.5)
    }

    /// ⚠️ NO KEYS CAME (a hardware keyboard): grown out of a field, it does
    /// not wait for them unseen — it shows, over the field, which gets its
    /// words back. Keys that came change nothing.
    @Test func withNoKeysItShowsOverTheField() {
        let window = Self.window()
        defer { window.isHidden = true }
        let field = UIView(frame: CGRect(x: 28, y: 780, width: 260, height: 48))
        window.addSubview(field)
        let composer = Self.composer()
        composer.present(for: "p1", commentCount: 3, in: window, from: field)
        #expect(composer.bar.alpha == 0, "it does not grow out of the field")
        composer.debugNoKeysCame()
        #expect(composer.bar.alpha == 1 && composer.debugGhost?.alpha == 0 && field.alpha == 1)
        #expect(composer.bar.frame.maxY <= field.frame.minY - Spacing.md + 0.5, "it covers the field")
        #expect(abs(window.bounds.width - composer.bar.frame.maxX - Spacing.lg) < 0.5)
        composer.dismiss()
        #expect(!composer.isPresented && field.alpha == 1)

        composer.present(for: "p1", commentCount: 3, in: window, from: field)
        composer.debugKeys(up: true)
        composer.debugNoKeysCame()
        #expect(field.alpha == 0, "the field came back under the keys")
        composer.dismiss()
        composer.debugKeysDidHide()
    }

    /// Up without its keys for a voice hold begun elsewhere (#2844, #3090): the
    /// finger's events reach the field's recorder, and the composer goes with
    /// the take. Opened to write, it takes no relayed hold.
    @Test func aRelayedHoldComesAndGoesWithItsTake() {
        let window = Self.window()
        defer { window.isHidden = true }
        let composer = Self.composer()
        var heard: [CommentsInputBar.VoiceHoldEvent] = []
        composer.bar.onVoiceHold = { heard.append($0) }
        composer.present(for: "p1", commentCount: 3, in: window)
        composer.relayVoiceHold(.began)
        composer.voiceTakeEnded()
        #expect(heard.isEmpty && composer.isPresented && !composer.isUpForHold)
        composer.dismiss()

        // Over the field held, which stays in place under the finger.
        let field = UIView(frame: CGRect(x: 28, y: 780, width: 260, height: 48))
        window.addSubview(field)
        composer.present(for: "p1", commentCount: 3, in: window, from: field, raisesKeys: false)
        #expect(composer.isUpForHold)
        #expect(composer.debugGhost == nil && field.alpha == 1 && composer.bar.alpha == 1)
        #expect(composer.bar.frame.maxY <= field.frame.minY - Spacing.md + 0.5, "it covers the field held")
        composer.relayVoiceHold(.began)
        #expect(heard == [.began])
        composer.voiceTakeEnded()
        #expect(!composer.isPresented && !composer.isUpForHold)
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

    // MARK: - The accessory row (#2913)

    private static let sevenEmotes = ["noto:1f525", "noto:1f44f", "noto:1f60a", "noto:26a1", "noto:1f606", "noto:1f633", "noto:1f923"]

    /// The media page's slot: "View comments 12" in its own glass capsule,
    /// then the rail in a second one taking the rest of the width, the row
    /// on the one-line field's top with the composer's own gap; the text
    /// page's: the rail alone, full width; none: nothing. No tray.
    @Test(arguments: [QuickComposer.Accessory.viewCommentsAndRail, .rail, .none])
    func theSlotHoldsWhatTheHostDeclares(accessory: QuickComposer.Accessory) throws {
        let window = Self.window()
        defer { window.isHidden = true }
        let composer = Self.composer()
        composer.accessory = accessory
        composer.setEmotes(Self.sevenEmotes.compactMap { EmoteCatalog.shared.emote(id: $0) })
        composer.present(for: "p1", commentCount: 12, in: window)
        composer.debugKeys(up: true)
        let host = try #require(composer.debugHost)
        host.layoutIfNeeded()
        let row = composer.debugAccessoryRow
        row.layoutIfNeeded()
        #expect(row.isHidden == (accessory == .none))
        #expect(!host.subviews.contains { $0 is UIVisualEffectView }, "a tray behind the keys")
        guard accessory != .none else { return composer.dismiss() }
        let side = CommentsInputBar.Metrics.controlSize
        #expect(abs(row.frame.height - side) < 0.5)
        #expect(abs(row.frame.minX - composer.bar.frame.minX) < 0.5 && abs(row.frame.maxX - composer.bar.frame.maxX) < 0.5,
                "the row is not the composer's width")
        #expect(abs((composer.bar.frame.maxY - side - ComposerAccessoryRow.gap) - row.frame.maxY) < 0.5,
                "the row is not on the one-line field's top")
        let rail = row.rail
        if accessory == .viewCommentsAndRail {
            let lead = row.viewComments
            #expect(!row.viewCommentsGlass.isHidden && row.viewCommentsGlass.frame.minX == 0 && lead.frame.minX == 0 && lead.frame.width > side, "View comments does not lead: \(lead.frame)")
            #expect(abs(rail.frame.minX - (lead.frame.maxX + ComposerAccessoryRow.gap)) < 0.5)
            #expect(composer.debugViewCommentsTitle == "View comments" && composer.debugCountBadge == "12")
        } else {
            #expect(row.viewCommentsGlass.isHidden)
            #expect(rail.frame.minX == 0, "the rail alone does not take the whole width")
        }
        #expect(abs(rail.frame.maxX - row.bounds.maxX) < 0.5)
        #expect(rail.effect is UIGlassEffect, "the rail is not glass")
        #expect(rail.strip.emotes.count == 7 && rail.strip.debugTargetFrame(0).height >= 44)
        #expect(rail.strip.touchesShouldCancel(in: UIButton()), "a drag begun on an emote would not scroll")
        composer.dismiss()
    }

    /// The rail scrolls inside its capsule with soft edges: cut at its end,
    /// it fades there (`StripEdgeFade`).
    @Test func theRailScrollsWithSoftEdges() throws {
        let window = Self.window()
        defer { window.isHidden = true }
        let composer = Self.composer()
        composer.setEmotes(Self.sevenEmotes.compactMap { EmoteCatalog.shared.emote(id: $0) })
        composer.present(for: "p1", commentCount: 3, in: window)
        composer.debugHost?.layoutIfNeeded()
        let strip = composer.debugAccessoryRow.rail.strip
        strip.layoutIfNeeded()
        try #require(strip.contentSize.width > strip.bounds.width, "seven emotes fit: nothing to fade")
        let mask = try #require(strip.layer.mask as? CAGradientLayer, "no soft edge on a cut rail")
        let colors = try #require(mask.colors as? [CGColor])
        #expect(colors.last?.alpha ?? 1 < 0.5, "the cut end does not fade")
        #expect(colors.first?.alpha ?? 0 > 0.5, "the start fades with nothing cut there")
        composer.dismiss()
    }

    /// ⚠️ A TAP ON THE RAIL REACTS (the owner, 2026-12-13: « Il réagit »;
    /// reverses #2783's insert): the post's reaction goes to the host with
    /// the emote and the post, the draft and its caret are untouched, the
    /// keys stay up and the composer stays open.
    @Test func aTapOnTheRailReactsAndNeverWrites() throws {
        let window = Self.window()
        defer { window.isHidden = true }
        let composer = Self.composer()
        let fire = try #require(EmoteCatalog.shared.emote(id: "noto:1f525"))
        let lol = try #require(EmoteCatalog.shared.emote(id: "lol"))
        composer.setEmotes([fire, lol])
        var reactions: [(String, String)] = []
        var sent: [String] = []
        composer.onReact = { emote, id in reactions.append((emote.id, id)) }
        composer.send = { text, _ in sent.append(text) }
        composer.present(for: "p1", commentCount: 0, in: window)
        composer.debugHost?.layoutIfNeeded()
        composer.bar.draftText = "Nice post"
        let field = composer.bar.debugTextView
        field.inputView = UIView(frame: .zero)
        defer { field.resignFirstResponder() }
        try #require(field.becomeFirstResponder(), "the field could not take the caret")
        field.selectedRange = NSRange(location: 4, length: 0)
        let strip = composer.debugAccessoryRow.rail.strip
        strip.debugTap(0)
        strip.debugTap(1)
        #expect(reactions.map(\.0) == [fire.id, lol.id] && reactions.allSatisfy { $0.1 == "p1" })
        #expect(composer.bar.draftText == "Nice post", "a reaction wrote into the field")
        #expect(field.selectedRange == NSRange(location: 4, length: 0), "the caret moved")
        #expect(field.isFirstResponder, "the keys went with a reaction")
        #expect(sent.isEmpty && composer.isPresented)
        composer.dismiss()
    }

    /// The composer wears the one look over the post too (#2913): the
    /// avatar leads, the field is glass and, over media, the keys and the
    /// glass wear the dark look (#3008) — a text page's follow the device.
    /// And NOTHING darkens the page while the keys are up (#3040, the owner
    /// 2026-12-19: no veil, on any host): the host is transparent and holds
    /// only the composer, its row and the field's ghost.
    @Test func noViewDarkensThePageWhileTheKeysAreUpAndTheKeysStayDarkOverMedia() throws {
        let window = Self.window()
        defer { window.isHidden = true }
        let field = UIView(frame: CGRect(x: 16, y: 800, width: 180, height: 40))
        window.addSubview(field)
        let media = Self.composer()
        media.present(for: "p1", commentCount: 0, in: window, from: field)
        media.debugKeys(up: true)
        let host = try #require(media.debugHost)
        let ghost = try #require(media.debugGhost)
        let allowed: [UIView] = [media.bar, media.debugAccessoryRow, ghost]
        #expect(host.subviews.count == allowed.count && host.subviews.allSatisfy { view in
            allowed.contains { $0 === view }
        }, "a view other than the composer stands over the page: \(host.subviews)")
        #expect(host.backgroundColor == nil || host.backgroundColor == .clear, "the host paints the page")
        #expect(ghost.alpha < 0.01, "the field's ghost stays over the page with the keys up")
        #expect(media.bar.textView.keyboardAppearance == .dark)
        #expect(media.bar.debugLook == CommentsInputBar.debugOneLook(on: .media), "\(media.bar.debugLook)")
        #expect(media.bar.debugShowsInputRow && media.bar.avatarBubble.alpha == 1, "no avatar over the post")
        media.dismiss()

        let page = Self.composer()
        page.accessory = .rail
        page.standsOverMedia = false
        page.present(for: "p2", commentCount: 0, in: window)
        page.debugKeys(up: true)
        let pageHost = try #require(page.debugHost)
        #expect(pageHost.subviews.count == 2 && pageHost.subviews.allSatisfy {
            $0 === page.bar || $0 === page.debugAccessoryRow
        }, "a view other than the composer stands over the text page: \(pageHost.subviews)")
        #expect(page.bar.textView.keyboardAppearance == .default)
        #expect(page.bar.debugLook == CommentsInputBar.debugOneLook(on: .page))
        page.dismiss()
    }

    /// "View comments 12" is the owner's open-comments glyph and the count
    /// (#3008): `commentaire-ouvrir` in OUTLINE — a control that opens a
    /// sheet (#2777) — then the count, in one glass capsule; with no
    /// comments the glyph alone, in a circle. No words on screen; VoiceOver
    /// keeps them: "View comments, 12". A failure still says so in words.
    @Test func viewCommentsIsTheOpenCommentsGlyphAndTheCount() async throws {
        #expect(ComposerAccessoryRow.viewCommentsSymbol == .commentOpen, "not the outline: \(ComposerAccessoryRow.viewCommentsSymbol)")
        let window = Self.window()
        defer { window.isHidden = true }
        let side = CommentsInputBar.Metrics.controlSize
        for count in [12, 0] {
            let composer = Self.composer()
            composer.present(for: "p\(count)", commentCount: count, in: window)
            composer.debugKeys(up: true)
            try #require(composer.debugHost).layoutIfNeeded()
            let row = composer.debugAccessoryRow
            row.layoutIfNeeded()
            let button = row.viewComments
            let face = try #require(button.configuration)
            #expect(face.image != nil, "\(count): no glyph")
            #expect(button.accessibilityLabel == "View comments")
            let glass = row.viewCommentsGlass.bounds
            if count > 0 {
                #expect((face.attributedTitle.map { String($0.characters) } ?? "") == "12", "the count: \(String(describing: face.attributedTitle))")
                #expect(button.accessibilityValue == "12")
                #expect(glass.width > side + 4, "the count does not follow the glyph: \(glass)")
            } else {
                #expect(face.attributedTitle == nil, "a count with no comments")
                #expect(button.accessibilityValue == nil)
                #expect(abs(glass.width - glass.height) < 0.5 && abs(glass.height - side) < 0.5, "the glyph alone is not a circle: \(glass)")
            }
            composer.dismiss()
        }
        let failing = Self.composer()
        failing.send = { _, _ in throw Refused() }
        failing.present(for: "pf", commentCount: 3, in: window)
        failing.bar.draftText = "so good"
        failing.bar.send()
        #expect(await Self.eventually { failing.debugViewCommentsTitle == QuickComposer.failureText })
        let face = try #require(failing.debugAccessoryRow.viewComments.configuration)
        #expect(face.image == nil && (face.attributedTitle.map { String($0.characters) } ?? "") == QuickComposer.failureText)
        failing.dismiss()
    }
}
