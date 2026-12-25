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

    /// It rises from any view that opened it (#3170; a bar's own field:
    /// `QuickComposerRiseTests`): its field on that view's frame, which is
    /// hidden meanwhile and back once the composer has gone.
    @Test func itRisesFromTheViewThatOpenedIt() {
        let window = Self.window()
        defer { window.isHidden = true }
        let field = UIView(frame: CGRect(x: 16, y: 800, width: 180, height: 40))
        field.alpha = 0.9
        window.addSubview(field)
        let composer = Self.composer()
        composer.present(for: "p1", commentCount: 3, in: window, from: field)
        func standing() -> CGRect { composer.bar.field.convert(composer.bar.field.bounds, to: window) }
        #expect(standing().insetBy(dx: -0.5, dy: -0.5).contains(field.frame) && standing().height < 41)
        #expect(field.alpha == 0 && composer.bar.alpha == 1)
        composer.debugKeys(up: true)
        #expect(field.alpha == 0)
        composer.debugKeys(up: false)
        #expect(abs(standing().minX - field.frame.minX) < 0.5 && abs(standing().maxX - field.frame.maxX) < 0.5)
        // Its own did-hide, never the app's: the other tests' composers are
        // up meanwhile.
        composer.debugKeysDidHide()
        #expect(!composer.isPresented && abs(field.alpha - 0.9) < 0.01, "the field stayed hidden")
    }

    /// A field further in than the composer's margin — a bar's, #3090 — is
    /// where its field starts, never where the composer stands.
    @Test func aBarsFieldLeavesTheComposerItsMargins() throws {
        let window = Self.window()
        defer { window.isHidden = true }
        let field = UIView(frame: CGRect(x: 88, y: 790, width: 200, height: 48))
        window.addSubview(field)
        let composer = Self.composer()
        composer.present(for: "p1", commentCount: 3, in: window, from: field)
        #expect(abs(composer.bar.field.convert(composer.bar.field.bounds, to: window).minX - 88) < 0.5)
        composer.debugKeys(up: true)
        #expect(abs(composer.bar.frame.minX - Spacing.lg) < 0.5)
        #expect(abs(window.bounds.width - composer.bar.frame.maxX - Spacing.lg) < 0.5)
    }

    /// ⚠️ NO KEYS CAME (a hardware keyboard): risen from a field, it does not
    /// wait for them in the bar — it opens up over its place there, still the
    /// one field. Keys that came change nothing.
    @Test func withNoKeysItOpensUpOverTheBar() {
        let window = Self.window()
        defer { window.isHidden = true }
        let field = UIView(frame: CGRect(x: 28, y: 780, width: 260, height: 48))
        window.addSubview(field)
        let composer = Self.composer()
        composer.present(for: "p1", commentCount: 3, in: window, from: field)
        #expect(!composer.accessoryRow.isShown, "it is open before its keys")
        composer.debugNoKeysCame()
        let standing = composer.bar.convert(composer.bar.bounds, to: window)
        #expect(composer.accessoryRow.isShown && field.alpha == 0, "two fields")
        #expect(standing.maxY <= field.frame.minY - Spacing.md + 0.5, "it covers the bar")
        #expect(abs(window.bounds.width - standing.maxX - Spacing.lg) < 0.5)
        composer.dismiss()
        #expect(!composer.isPresented && field.alpha == 1)

        composer.present(for: "p1", commentCount: 3, in: window, from: field)
        composer.debugKeys(up: true)
        composer.debugNoKeysCame()
        #expect(composer.rider.transform == .identity, "it left its keys")
        composer.dismiss()
        composer.debugKeysDidHide()
        #expect(!composer.isPresented)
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

        let field = UIView(frame: CGRect(x: 28, y: 780, width: 260, height: 48))
        window.addSubview(field)
        composer.present(for: "p1", commentCount: 3, in: window, from: field, raisesKeys: false)
        #expect(composer.isUpForHold && field.alpha == 1)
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

    /// Without a field, it stands at the usual margin.
    @Test func withoutAFieldItStandsAtTheMargin() {
        let window = Self.window()
        defer { window.isHidden = true }
        let composer = Self.composer()
        composer.present(for: "p1", commentCount: 0, in: window)
        #expect(composer.source == nil && composer.bar.alpha == 1)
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
    /// only the composer and its row, in the view the keys carry.
    @Test func noViewDarkensThePageWhileTheKeysAreUpAndTheKeysStayDarkOverMedia() throws {
        let window = Self.window()
        defer { window.isHidden = true }
        let field = UIView(frame: CGRect(x: 16, y: 800, width: 180, height: 40))
        window.addSubview(field)
        let media = Self.composer()
        media.present(for: "p1", commentCount: 0, in: window, from: field)
        media.debugKeys(up: true)
        let host = try #require(media.debugHost)
        #expect(host.subviews == [media.rider], "a view other than the composer: \(host.subviews)")
        #expect(media.rider.subviews == [media.bar, media.debugAccessoryRow], "\(media.rider.subviews)")
        #expect(host.backgroundColor == nil || host.backgroundColor == .clear, "the host paints the page")
        #expect(media.rider.backgroundColor == nil)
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
        #expect(pageHost.subviews == [page.rider] && page.rider.subviews == [page.bar, page.debugAccessoryRow])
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
