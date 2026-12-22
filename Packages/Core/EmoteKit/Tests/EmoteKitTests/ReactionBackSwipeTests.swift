import Foundation
@testable import MediaCore
@testable import MediaUI
import Testing
import UIKit
@testable import EmoteKit

/// The preview's way back to the post by a swipe down (#3088), over a
/// window: in step with the finger — the copy, the rail, the backdrop on
/// one share — finished or sprung back at the release, taken over where it
/// stands; with the panel up, the panel closes first, in step too. And the
/// rail's tap, as a finger's reaches it (#3088's bug: the slots answered an
/// event UIKit never sends a plain control).
@MainActor
@Suite(.serialized, .sharesMainThread)
struct ReactionBackSwipeTests {
    private static let bounds = CGRect(x: 0, y: 0, width: 440, height: 956)

    private static let engine: EmoteEngine = {
        let engine = EmoteEngine(diskCache: nil)
        let art = EmoteStripTests.sheetArt(frames: 2, step: 0.1)
        for emote in engine.catalog.all {
            engine.insert(art, for: emote, pixelSide: EmoteTileView.pixelSide, motion: .loop)
            engine.insert(art, for: emote, pixelSide: EmoteTileView.pixelSide, motion: .still)
        }
        return engine
    }()

    private static func items(_ count: Int) -> [ReactionRailItem] {
        EmoteCatalog.shared.all.filter(\.isUnicodeEmoji).prefix(count).enumerated().map { index, emote in
            ReactionRailItem(emote: emote, count: 100 - index, isMine: index == 1)
        }
    }

    /// A 9:16 clip filling the page.
    private static func tallClip() -> ReactionPreviewContent {
        let width = bounds.height * 9 / 16
        return ReactionPreviewContent(
            view: UIView(), visibleFrame: bounds,
            pictureFrame: CGRect(x: (bounds.width - width) / 2, y: 0, width: width, height: bounds.height),
            restCornerRadius: 14
        )
    }

    private static func scratchHeights() -> EmoteKeyboardHeight {
        let suite = "reaction-back-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        return EmoteKeyboardHeight(defaults: defaults)
    }

    /// The overlay open and at rest over a window, the panel offered.
    private func presenting(
        count: Int = 12, _ body: (ReactionRailOverlay, UIWindow) async throws -> Void
    ) async rethrows {
        let window = UIWindow(frame: Self.bounds)
        window.isHidden = false
        let overlay = ReactionRailOverlay(engine: Self.engine)
        overlay.reducesMotion = { false }
        overlay.showsExpandButton = true
        overlay.heights = Self.scratchHeights()
        defer {
            overlay.dismiss(animated: false)
            window.subviews.forEach { $0.removeFromSuperview() }
            window.isHidden = true
        }
        overlay.present(Self.items(count), from: .init(view: window, preview: Self.tallClip()), in: window)
        overlay.debugSettle()
        try await body(overlay, window)
    }

    private static func same(_ one: CGRect?, _ other: CGRect?, within tolerance: CGFloat = 0.01) -> Bool {
        guard let one, let other else { return false }
        return abs(one.minX - other.minX) < tolerance && abs(one.minY - other.minY) < tolerance
            && abs(one.width - other.width) < tolerance && abs(one.height - other.height) < tolerance
    }

    // MARK: - In step with the finger

    /// The finger sets the share: a quarter of the way down, the copy a
    /// quarter of the way home, the backdrop at three quarters; back up,
    /// back at rest; the rail drops and fades with it.
    @Test func theSwipeDownFollowsTheFingerBothWays() async throws {
        try await presenting { overlay, window in
            let rest = try #require(overlay.debugPreviewRest)
            let railRest = overlay.rail.frame
            let travel = window.bounds.height * ReactionBackSwipe.postShare
            overlay.debugSwipeBack(by: travel / 4)
            #expect(abs(overlay.debugPresence - 0.75) < 0.001)
            let expected = ReactionPresence.mix(Self.tallClip().visibleFrame, rest, 0.75)
            #expect(Self.same(overlay.debugPreviewFrame, expected), "the copy is not where the finger says")
            #expect(overlay.rail.frame.minY > railRest.minY, "the rail did not drop away")
            overlay.debugSwipeBack(by: 0)
            #expect(overlay.debugPresence == 1 && Self.same(overlay.debugPreviewFrame, rest))
            #expect(Self.same(overlay.rail.frame, railRest) && overlay.rail.alpha == 1)
            overlay.debugSwipeBack(by: travel * 0.97)
            #expect(overlay.rail.alpha == 0, "the rail is still there near home")
            #expect(overlay.debugPreviewAlpha < 1, "the copy hides the page's interface near home")
        }
    }

    /// Let go past halfway, it goes home and closes; short of it, it springs
    /// back up and stays.
    @Test func theReleaseFinishesPastHalfwayAndSpringsBackShortOfIt() async throws {
        var dismissed = 0
        try await presenting { overlay, window in
            overlay.onDismiss = { dismissed += 1 }
            let travel = window.bounds.height * ReactionBackSwipe.postShare
            overlay.debugSwipeBack(by: travel * 0.3)
            overlay.debugEndSwipeBack(velocity: 0)
            #expect(overlay.isPresented && !overlay.debugIsSwipingBack)
            #expect(await settle { overlay.debugPresence == 1 }, "it did not spring back")
            overlay.debugSwipeBack(by: travel * 0.6)
            overlay.debugEndSwipeBack(velocity: 0)
            #expect(!overlay.isPresented, "past halfway it did not go home")
            #expect(await settle { dismissed == 1 }, "the way home never ended")
            let home = try #require(overlay.debugPreviewPoses.last)
            #expect(Self.same(home.visible, Self.tallClip().visibleFrame, within: 1) && home.corner < 0.5)
        }
    }

    /// A flick down finishes it from anywhere, and the way home it starts
    /// can be caught by the next swipe and brought back up.
    @Test func aFlickFinishesItAndTheNextSwipeCatchesTheWayHome() async throws {
        var dismissed = 0
        try await presenting { overlay, _ in
            overlay.onDismiss = { dismissed += 1 }
            var now = CACurrentMediaTime()
            overlay.debugHoldClock { now }
            overlay.debugSwipeBack(by: 30)
            overlay.debugEndSwipeBack(velocity: 1_200)
            #expect(!overlay.isPresented, "a flick down did not go home")
            now += 0.03
            overlay.debugTick()
            let caught = overlay.debugPresence
            #expect(caught > 0 && caught < 0.85, "guard: on its way home, \(caught)")
            overlay.debugSwipeBack(by: 0)
            #expect(overlay.isPresented, "the swipe did not catch the way home")
            #expect(abs(overlay.debugPresence - caught) < 0.001, "the catch jumped")
            overlay.debugSwipeBack(by: -200)
            overlay.debugEndSwipeBack(velocity: -800)
            overlay.debugSettle()
            #expect(overlay.isPresented && overlay.debugPresence == 1 && dismissed == 0)
        }
    }

    /// With the panel up, the swipe closes the panel first — the card coming
    /// down onto the rail with the finger — and the rail takes its row back;
    /// only then does the finger take the preview home.
    @Test func withThePanelUpTheSwipeClosesThePanelFirst() async throws {
        try await presenting { overlay, _ in
            overlay.expand()
            overlay.debugSettle()
            let grown = try #require(overlay.debugPanelCurrentFrame)
            overlay.debugSwipeBack(by: 40)
            #expect(overlay.isExpanded && overlay.debugPresence == 1, "the swipe went home with the panel up")
            let closing = try #require(overlay.debugPanelCurrentFrame)
            #expect(closing.minY > grown.minY, "the card's top did not come down with the finger")
            overlay.debugSwipeBack(by: 600)
            #expect(!overlay.isExpanded && overlay.rail.debugDrawsCapsule, "the rail did not take the row back")
            #expect(overlay.debugPresence < 1, "past the panel, the finger did not go home")
            overlay.debugSwipeBack(by: 0)
            #expect(!overlay.isExpanded, "a finger back up opened the panel again")
            overlay.debugEndSwipeBack(velocity: 0)
            overlay.debugSettle()
            #expect(overlay.isPresented && overlay.debugPresence == 1)
        }
    }

    /// Let go short of the panel's halfway, the panel grows back; past it,
    /// it closes into the rail and the preview stays up.
    @Test func thePanelsReleaseClosesItOrGrowsItBack() async throws {
        try await presenting { overlay, _ in
            overlay.expand()
            overlay.debugSettle()
            overlay.debugSwipeBack(by: 20)
            overlay.debugEndSwipeBack(velocity: 0)
            overlay.debugSettle()
            #expect(overlay.isExpanded, "a short swipe closed the panel")
            overlay.debugSwipeBack(by: 20)
            overlay.debugEndSwipeBack(velocity: 900)
            overlay.debugSettle()
            #expect(!overlay.isExpanded && overlay.isPresented && overlay.debugPresence == 1)
            #expect(overlay.rail.debugDrawsCapsule && overlay.rail.alpha == 1)
        }
    }

    /// Every way back into the rail gives it its margin back (#3088, the
    /// owner on the device: after the panel closed, ❤️ stood at the grid's
    /// 2 pt, the row scrolled one margin too far): the finger closing the
    /// panel in step, its release springing the panel shut, a grid pulled
    /// past its top — even with the panel's row pulled back from its
    /// negative offset on the way, as UIKit may.
    @Test func everyWayBackIntoTheRailRestoresItsMargin() async throws {
        try await presenting { overlay, _ in
            let rail = overlay.rail
            let rest = rail.debugEmoteFrame(0)
            #expect(abs(rest.midX - rail.layout.slotCentreX(0)) < 0.01)
            @MainActor func atRest(_ path: String) {
                #expect(!overlay.isExpanded && rail.debugDrawsCapsule, "\(path): the panel did not close")
                #expect(abs(rail.rowOffset) < 0.01, "\(path): the row came back scrolled \(rail.rowOffset)")
                #expect(abs(rail.debugEmoteFrame(0).midX - rest.midX) < 0.01, "\(path): ❤️ left its start")
            }
            @MainActor func open() throws -> EmotePickerView {
                overlay.expand()
                overlay.debugSettle()
                return try #require(overlay.debugPanel)
            }
            // The finger closing the panel in step, then back up.
            var picker = try open()
            overlay.debugSwipeBack(by: 20)
            picker.setLeadingRowOffset(max(0, picker.leadingRowOffset))
            overlay.debugSwipeBack(by: 600)
            atRest("the swipe")
            overlay.debugSwipeBack(by: 0)
            overlay.debugEndSwipeBack(velocity: -800)
            overlay.debugSettle()
            atRest("the swipe's way back up")
            // Let go past the panel's halfway: the spring shuts it.
            picker = try open()
            overlay.debugSwipeBack(by: 20)
            picker.setLeadingRowOffset(max(0, picker.leadingRowOffset))
            overlay.debugEndSwipeBack(velocity: 900)
            overlay.debugSettle()
            atRest("the release")
            // A grid pulled down past its top.
            picker = try open()
            let grid = picker.collectionView
            grid.setContentOffset(CGPoint(x: 0, y: -grid.adjustedContentInset.top - 60), animated: false)
            picker.endDragging(velocity: .zero)
            overlay.debugSettle()
            atRest("the pull past the top")
            // Scrolled on the rail, the row comes back as far.
            rail.debugScrollRow(to: 2 * rail.layout.pitch)
            _ = try open()
            overlay.debugSwipeBack(by: 600)
            #expect(abs(rail.rowOffset - 2 * rail.layout.pitch) < 0.5, "the row's scroll was lost")
        }
    }

    // MARK: - The rail's tap (#3088's bug)

    /// A finger on a rail emote lands on its slot — nothing over the row, not
    /// the preview, not the chevron's glass — and the slot answers the event
    /// UIKit sends a plain control at the finger's lift, `.touchUpInside`:
    /// the emote given, and on the next opening taken back.
    @Test func aFingersTapOnARailEmoteGivesItAndASecondTakesItBack() async throws {
        let window = UIWindow(frame: Self.bounds)
        window.isHidden = false
        let overlay = ReactionRailOverlay(engine: Self.engine)
        overlay.reducesMotion = { false }
        overlay.showsExpandButton = true
        overlay.togglesReactions = true
        var told: [ReactionRailItem] = []
        overlay.onSelect = { told.append($0) }
        defer {
            overlay.dismiss(animated: false)
            window.subviews.forEach { $0.removeFromSuperview() }
            window.isHidden = true
        }
        var items = Self.items(12)
        overlay.present(items, from: .init(view: window, preview: Self.tallClip()), in: window)
        overlay.debugSettle()
        let rail = overlay.rail
        for index in [0, 3, rail.layout.visibleEmoteSlots - 1] {
            let centre = rail.convert(rail.debugEmoteFrame(index), to: window)
            let hit = window.hitTest(CGPoint(x: centre.midX, y: centre.midY), with: nil)
            #expect(hit === rail.debugSlot(index), "emote \(index): the finger lands on \(String(describing: hit))")
        }
        let chevron = rail.convert(rail.debugExpandDiscFrame, to: window)
        #expect(window.hitTest(CGPoint(x: chevron.midX, y: chevron.midY), with: nil) === rail.expandButton)
        let slot = try #require(rail.debugSlot(3) as? UIControl)
        var events: UIControl.Event = []
        slot.enumerateEventHandlers { _, _, event, _ in events.insert(event) }
        #expect(events.contains(.touchUpInside), "the slot does not answer a finger's lift")
        // The finger's lift, as UIKit sends it.
        slot.sendActions(for: .touchUpInside)
        #expect(told == [items[3].toggled()], "the tap did not give the emote")
        #expect(await settle { overlay.debugHost.superview == nil }, "the reaction did not close the rail")
        items[3] = items[3].toggled()
        overlay.present(items, from: .init(view: window, preview: Self.tallClip()), in: window)
        overlay.debugSettle()
        let again = try #require(overlay.rail.debugSlot(3) as? UIControl)
        again.sendActions(for: .touchUpInside)
        #expect(told.last == items[3].toggled() && told.last?.isMine == false, "a second tap did not take it back")
    }
}
