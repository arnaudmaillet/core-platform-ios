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

    /// Looks until `condition` holds. ⚠️ A budget of looks, never a clock: on a
    /// starved runner three looks took 25 s (#2392).
    private static func eventually(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<3_000 {
            await Task.yield()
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
        composer.present(for: "p1", in: window)
        let host = try #require(composer.debugHost)
        #expect(host.superview === window && window.subviews.last === host)
        #expect(host.frame == window.bounds)
        #expect(composer.bar.isDescendant(of: host))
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
        composer.present(for: "p1", in: window)
        composer.debugTouchOutside()
        #expect(!composer.isPresented && composer.debugHost == nil)
    }

    /// VoiceOver's escape does what the swipe down does (#2843).
    @Test func theEscapeCloses() throws {
        let window = Self.window()
        defer { window.isHidden = true }
        let composer = Self.composer()
        composer.present(for: "p1", in: window)
        let host = try #require(composer.debugHost)
        let answered = host.accessibilityPerformEscape()
        #expect(answered && !composer.isPresented)
    }

    /// The draft survives a dismissal and comes back for its post only.
    @Test func theDraftIsKeptPerPost() {
        let window = Self.window()
        defer { window.isHidden = true }
        let composer = Self.composer()
        composer.present(for: "p1", in: window)
        composer.bar.draftText = "half a thought"
        composer.dismiss()
        #expect(composer.debugDraft(for: "p1") == "half a thought")
        composer.present(for: "p2", in: window)
        #expect(composer.bar.draftText.isEmpty)
        composer.dismiss()
        composer.present(for: "p1", in: window)
        #expect(composer.bar.draftText == "half a thought")
    }

    /// A send that lands closes the composer and drops the draft.
    @Test func aSendThatLandsCloses() async {
        let window = Self.window()
        defer { window.isHidden = true }
        let composer = Self.composer()
        var sent: [(String, String)] = []
        composer.send = { text, id in sent.append((text, id)) }
        composer.present(for: "p1", in: window)
        composer.bar.draftText = "so good"
        composer.bar.send()
        #expect(composer.debugAccessoryRow.isShown, "the rail leaves while it sends")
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
        composer.present(for: "p1", in: window)
        composer.bar.draftText = "so good"
        composer.bar.send()
        let row = composer.debugAccessoryRow
        #expect(row.isShown && !row.rail.isHidden, "the rail leaves what is written")
        #expect(await Self.eventually { row.failure == QuickComposer.failureText })
        #expect(composer.isPresented && row.isShown && row.rail.isHidden, "the failure is not said over the field")
        #expect(composer.bar.draftText == "so good")
        #expect(!composer.bar.isSending)
        composer.bar.draftText = "so good!"
        #expect(row.failure == nil && row.isShown && !row.rail.isHidden, "it is still said over the next try")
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
        composer.present(for: "p1", in: window, from: field)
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
        composer.present(for: "p1", in: window, from: field)
        #expect(abs(composer.bar.field.convert(composer.bar.field.bounds, to: window).minX - 88) < 0.5)
        composer.debugKeys(up: true)
        #expect(abs(composer.bar.frame.minX - ComposerBlock.margin) < 0.5)
        #expect(abs(window.bounds.width - composer.bar.frame.maxX - ComposerBlock.margin) < 0.5)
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
        composer.present(for: "p1", in: window, from: field)
        #expect(!composer.accessoryRow.isShown, "it is open before its keys")
        composer.debugNoKeysCame()
        let standing = composer.bar.convert(composer.bar.bounds, to: window)
        #expect(composer.accessoryRow.isShown && field.alpha == 0, "two fields")
        #expect(standing.maxY <= field.frame.minY - Spacing.md + 0.5, "it covers the bar")
        #expect(abs(window.bounds.width - standing.maxX - ComposerBlock.margin) < 0.5)
        composer.dismiss()
        #expect(!composer.isPresented && field.alpha == 1)

        composer.present(for: "p1", in: window, from: field)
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
        composer.present(for: "p1", in: window)
        composer.relayVoiceHold(.began)
        composer.voiceTakeEnded()
        #expect(heard.isEmpty && composer.isPresented && !composer.isUpForHold)
        composer.dismiss()

        let field = UIView(frame: CGRect(x: 28, y: 780, width: 260, height: 48))
        window.addSubview(field)
        composer.present(for: "p1", in: window, from: field, raisesKeys: false)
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
        composer.present(for: "p1", in: window)
        #expect(composer.bar.railFace == .noSlot)
        #expect(!composer.bar.keepsRailSlot)
    }

    /// Without a field, it stands at the block's margin.
    @Test func withoutAFieldItStandsAtTheMargin() {
        let window = Self.window()
        defer { window.isHidden = true }
        let composer = Self.composer()
        composer.present(for: "p1", in: window)
        #expect(composer.source == nil && composer.bar.alpha == 1)
        #expect(abs(composer.bar.frame.minX - ComposerBlock.margin) < 0.5)
    }

    // MARK: - The accessory row (#2913)

    private static let sevenEmotes = ["noto:1f525", "noto:1f44f", "noto:1f60a", "noto:26a1", "noto:1f606", "noto:1f633", "noto:1f923"]
    private static let fourMore = ["noto:1f44d", "noto:1f602", "noto:1f440", "noto:1f60d"]

    /// The rail alone, the composer's width, over the block with its own gap,
    /// written in or not, and riding on its lines (the owner, 2026-12-26). No tray.
    @Test func theRailStandsOverTheBlockWhateverIsWritten() throws {
        let window = Self.window()
        defer { window.isHidden = true }
        let composer = Self.composer()
        composer.setEmotes(Self.sevenEmotes.compactMap { EmoteCatalog.shared.emote(id: $0) })
        composer.present(for: "p1", in: window)
        composer.debugKeys(up: true)
        let host = try #require(composer.debugHost)
        host.layoutIfNeeded()
        let row = composer.debugAccessoryRow, rail = row.rail
        row.layoutIfNeeded()
        #expect(!host.subviews.contains { $0 is UIVisualEffectView }, "a tray behind the keys")
        #expect(abs(row.frame.height - CommentsInputBar.Metrics.controlSize) < 0.5)
        #expect(abs(row.frame.minX - composer.bar.frame.minX) < 0.5 && abs(row.frame.maxX - composer.bar.frame.maxX) < 0.5,
                "the row is not the composer's width")
        func field() -> CGRect { composer.bar.field.convert(composer.bar.field.bounds, to: composer.rider) }
        func standsOnTheField() -> Bool { abs(field().minY - ComposerAccessoryRow.gap - row.frame.maxY) < 0.5 }
        #expect(standsOnTheField(), "\(row.frame) over \(field())")
        #expect(rail.frame == row.bounds && rail.effect is UIGlassEffect)
        #expect(rail.strip.emotes.count == 7)
        // 44 pt under a finger round the 40 pt it draws.
        let emote = rail.strip.convert(rail.strip.debugTargetFrame(0), to: row)
        for y in [emote.midY, row.bounds.minY - 1.5, row.bounds.maxY + 1.5] {
            #expect(row.hitTest(CGPoint(x: emote.midX, y: y), with: nil) is UIButton, "no emote under a finger at \(y)")
        }
        #expect(rail.strip.touchesShouldCancel(in: UIButton()), "a drag begun on an emote would not scroll")

        let empty = field()
        composer.bar.draftText = "S"
        host.layoutIfNeeded()
        #expect(row.isShown && row.isUserInteractionEnabled && field() == empty, "it leaves at the first letter")
        composer.bar.draftText = "One\nTwo\nThree"
        host.layoutIfNeeded()
        #expect(field().height > empty.height + 20 && standsOnTheField(), "the lines cover it: \(row.frame) over \(field())")
        composer.bar.draftText = ""
        host.layoutIfNeeded()
        #expect(row.isShown && field() == empty && standsOnTheField())
        composer.dismiss()
    }

    /// The rail scrolls inside its capsule with soft edges: cut at its end,
    /// it fades there (`StripEdgeFade`).
    @Test func theRailScrollsWithSoftEdges() throws {
        let window = Self.window()
        defer { window.isHidden = true }
        let composer = Self.composer()
        composer.setEmotes((Self.sevenEmotes + Self.fourMore).compactMap { EmoteCatalog.shared.emote(id: $0) })
        composer.present(for: "p1", in: window)
        composer.debugHost?.layoutIfNeeded()
        let strip = composer.debugAccessoryRow.rail.strip
        strip.layoutIfNeeded()
        try #require(strip.contentSize.width > strip.bounds.width, "the emotes fit: nothing to fade")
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
        composer.present(for: "p1", in: window)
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
        media.present(for: "p1", in: window, from: field)
        media.debugKeys(up: true)
        let host = try #require(media.debugHost)
        #expect(host.subviews == [media.rider], "a view other than the composer: \(host.subviews)")
        #expect(media.rider.subviews == [media.bar, media.debugAccessoryRow], "\(media.rider.subviews)")
        #expect(host.backgroundColor == nil || host.backgroundColor == .clear, "the host paints the page")
        #expect(media.rider.backgroundColor == nil)
        #expect(media.bar.textView.keyboardAppearance == .dark)
        #expect(media.bar.debugLook == CommentsInputBar.debugBlockLook(on: .media), "\(media.bar.debugLook)")
        #expect(media.bar.debugShowsInputRow && media.bar.leadingContent.alpha == 1, "no avatar over the post")
        media.dismiss()

        let page = Self.composer()
        page.standsOverMedia = false
        page.present(for: "p2", in: window)
        page.debugKeys(up: true)
        let pageHost = try #require(page.debugHost)
        #expect(pageHost.subviews == [page.rider] && page.rider.subviews == [page.bar, page.debugAccessoryRow])
        #expect(page.bar.textView.keyboardAppearance == .default)
        #expect(page.bar.debugLook == CommentsInputBar.debugBlockLook(on: .page))
        page.dismiss()
    }
}
