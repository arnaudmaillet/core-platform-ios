import DesignSystem
import Foundation
@testable import MediaCore
@testable import MediaUI
import Testing
import UIKit
@testable import EmoteKit

/// The reaction rail and its overlay (#3077): what a slot shows (its emote,
/// its compact count, the reacted tint), the tap that reacts once, and the
/// three ways it closes — a tap outside, VoiceOver's escape, a reaction.
@MainActor
@Suite(.serialized, .sharesMainThread)
struct ReactionRailViewTests {
    /// An engine with art resident for the emotes the rail shows, so tiles
    /// present at once and nothing bakes.
    private func warmEngine(_ emotes: [Emote]) -> EmoteEngine {
        let engine = EmoteEngine(diskCache: nil)
        let art = EmoteLabelTests.syntheticArt(side: EmoteTileView.pixelSide)
        for emote in emotes {
            engine.insert(art, for: emote, pixelSide: EmoteTileView.pixelSide, motion: .loop)
            engine.insert(art, for: emote, pixelSide: EmoteTileView.pixelSide, motion: .still)
        }
        return engine
    }

    private func emotes(_ count: Int) -> [Emote] {
        Array(EmoteCatalog.shared.all.filter(\.isUnicodeEmoji).prefix(count))
    }

    private func items(_ emotes: [Emote]) -> [ReactionRailItem] {
        emotes.enumerated().map { index, emote in
            let count: Int? = index == 0 ? 1_240 : (index < 4 ? 12 * index : nil)
            return ReactionRailItem(emote: emote, count: count, isMine: index == 1)
        }
    }

    /// A window with a ♥-sized source near its bottom right; taken down at
    /// the end.
    private func hosting(_ body: (UIWindow, UIView) async throws -> Void) async rethrows {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        window.isHidden = false
        let source = UIView(frame: CGRect(x: 245, y: 760, width: 44, height: 44))
        window.addSubview(source)
        defer {
            window.subviews.forEach { $0.removeFromSuperview() }
            window.isHidden = true
        }
        try await body(window, source)
    }

    @Test func aSlotShowsItsEmoteItsCompactCountAndTheReactedTint() throws {
        let emotes = self.emotes(6)
        let rail = ReactionRailView(engine: warmEngine(emotes))
        rail.configure(items: items(emotes), showsExpand: false, availableWidth: 408)
        rail.frame = CGRect(origin: .zero, size: rail.railSize)
        rail.layoutIfNeeded()
        #expect(rail.slots.count == 6)
        #expect(rail.debugCountText(0) == "1.2K")
        #expect(rail.debugCountText(2) == "24")
        #expect(rail.debugCountText(4) == nil, "a filling emote shows a count")
        #expect(rail.slots[0].tile.emote == emotes[0], "the slot is not the panel's tile of its emote")
        #expect(rail.slots[1].accessibilityTraits.contains(.selected), "the viewer's emote is not marked")
        #expect(!rail.slots[0].accessibilityTraits.contains(.selected))
        #expect(rail.slots[0].accessibilityLabel == emotes[0].name)
        #expect(rail.slots[0].accessibilityValue == "1.2K")
        #expect(!rail.debugExpandShown, "the chevron shows on a rail with no panel")
        #expect(rail.layout.size.height > ReactionRailLayout.height, "the counts did not grow the capsule")
        let emote = rail.debugEmoteFrame(3)
        // The art's square, a little past the emote's 30 pt (Noto's margin).
        #expect(abs(emote.midX - rail.layout.slotCentreX(3)) < 0.01 && emote.width == ReactionRailLayout.artSide)
        // Under the tail (#3086), on Telegram's line.
        #expect(abs(emote.midY - (ReactionRailLayout.tailDepth + rail.layout.emoteCentreY)) < 0.01)
    }

    @Test func aRailOfNoCountsIsTelegramsHeightAndTheScreensWidth() {
        let emotes = self.emotes(7)
        let rail = ReactionRailView(engine: warmEngine(emotes))
        let bare = emotes.map { ReactionRailItem(emote: $0, count: nil) }
        rail.configure(items: bare, showsExpand: true, availableWidth: 408)
        #expect(rail.layout.size == CGSize(width: 408, height: 45))
        #expect(rail.accessibilityElements?.count == 8, "the chevron is not read")
    }

    /// Every emote handed is in one row that scrolls sideways (#3086): its
    /// window ends at the chevron, which stays put while the row scrolls;
    /// the row runs on behind the chevron, whose glass button (#3088) stands
    /// over it.
    @Test func theRowScrollsSidewaysUnderAFixedChevron() throws {
        let emotes = self.emotes(16)
        let rail = ReactionRailView(engine: warmEngine(emotes))
        rail.configure(items: items(emotes), showsExpand: true, availableWidth: 408)
        rail.frame = CGRect(origin: .zero, size: rail.railSize)
        rail.layoutIfNeeded()
        #expect(rail.slots.count == 16, "the row lost emotes")
        #expect(rail.layout.scrolls && rail.row.alwaysBounceHorizontal)
        #expect(abs(rail.rowViewport.maxX - (rail.capsuleFrame.maxX - 2 - rail.layout.pitch)) < 0.01)
        let chevron = rail.debugExpandDiscFrame
        let first = rail.debugEmoteFrame(0)
        // The pitch is fractional (the columns fill the width, #3088): the
        // scroll view rounds its offset to its own grid, a tenth of a point.
        rail.debugScrollRow(to: 3 * rail.layout.pitch)
        #expect(abs(rail.rowOffset - 3 * rail.layout.pitch) < 0.1)
        #expect(abs(rail.debugEmoteFrame(3).midX - first.midX) < 0.1, "the row did not scroll by three slots")
        #expect(rail.debugExpandDiscFrame == chevron, "the chevron scrolled with the row")
        rail.debugScrollRow(to: .greatestFiniteMagnitude)
        let end = rail.debugEmoteFrame(15).maxX
        #expect(abs(end - rail.rowViewport.maxX) < rail.layout.pitch, "the end is out of reach")
        // A drag on an emote is the row's: its touch gives way.
        #expect(rail.row.touchesShouldCancel(in: rail.slots[2]))
        #expect(rail.row.frame == rail.capsuleFrame, "the row stops short of the chevron")
    }

    /// The emotes pass behind the chevron in a Liquid Glass button (#3088,
    /// the owner: no blur, then « part of the glass »): UIKit's own glass
    /// button, the glyph its configuration's image in the system's ink, in
    /// front of the row in an unclipped holder; its whole column its touch;
    /// plain and empty off the window, its glass materialising at the
    /// chevron's moment of the unfurl and when the panel gives the row back.
    @Test func theChevronIsTheSystemsGlassButtonAboveTheEmoteRow() throws {
        let emotes = self.emotes(16)
        let rail = ReactionRailView(engine: warmEngine(emotes))
        rail.configure(items: items(emotes), showsExpand: true, availableWidth: 408)
        rail.frame = CGRect(origin: .zero, size: rail.railSize)
        rail.layoutIfNeeded()
        let order = rail.subviews
        let rowIndex = try #require(order.firstIndex { $0.subviews.contains { $0 === rail.row } })
        let glassIndex = try #require(order.firstIndex { $0 === rail.expandBubble })
        #expect(rowIndex < glassIndex, "the chevron is under the emotes")
        #expect(rail.expandButton.superview === rail.expandBubble && !rail.expandBubble.clipsToBounds)
        let glass = rail.debugExpandDiscFrame
        #expect(glass.size == CGSize(width: ReactionRailLayout.artSide, height: ReactionRailLayout.artSide))
        #expect(rail.expandButton.frame.size == glass.size)
        #expect(rail.capsuleFrame.insetBy(dx: 4, dy: 4).contains(glass), "the button is not inside the end")
        // At rest the emote past the window stands under the glass; scrolled
        // to its end, the last one comes out from under it.
        #expect(rail.debugEmoteFrame(rail.layout.visibleEmoteSlots).intersects(glass), "no emote behind the chevron")
        rail.debugScrollRow(to: .greatestFiniteMagnitude)
        #expect(!rail.debugEmoteFrame(15).intersects(glass), "the last emote is out of reach")
        #expect(rail.debugHit(at: CGPoint(x: glass.midX, y: glass.midY)) === rail.expandButton)
        // Beside the glass, in its column: still the button.
        let column = rail.rowViewport.maxX + 1
        #expect(rail.debugHit(at: CGPoint(x: column, y: rail.capsuleFrame.minY + 2)) === rail.expandButton)
        #expect(rail.debugHit(at: CGPoint(x: rail.rowViewport.maxX - 4, y: glass.midY)) !== rail.expandButton)
        // The glass's face: the glyph its own image, no ink of ours.
        let face = ReactionRailView.expandFace(glass: true)
        #expect(face.image != nil && face.baseForegroundColor == nil && face.cornerStyle == .capsule)
        #expect(face.contentInsets.bottom > face.contentInsets.top, "the glyph is not lifted to the eye's centre")
        #expect(ReactionRailView.expandFace(glass: false).image == nil, "a glyph shows before its glass")
        // Centred in the circle at rest (the owner on the device: laid from
        // the top, it sat high); leading the pill from its top under a pull.
        #expect(rail.expandButton.contentVerticalAlignment == .center, "the glyph is not centred at rest")
        rail.setStretch(20)
        #expect(rail.expandButton.contentVerticalAlignment == .top, "the glyph does not lead the pill")
        rail.setStretch(0)
        #expect(rail.expandButton.contentVerticalAlignment == .center, "the glyph stayed at the top")
        #expect(!rail.expandWearsGlass && rail.expandButton.configuration?.image == nil, "glass built off screen")
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 400))
        window.addSubview(rail)
        #expect(!rail.expandWearsGlass, "the glass came before the unfurl")
        // The unfurl: the glass waits for the chevron's moment (a delayed
        // animation would show it at once), then materialises, its
        // configuration set in an animation block.
        rail.clock = { 1000 }
        rail.playUnfurl(reducesMotion: false)
        #expect(!rail.expandWearsGlass, "the glass came before the chevron's moment")
        let moment = try #require(rail.pendingGlassChange, "no materialising at the chevron's moment")
        // Run at once, its queued run called off.
        moment.perform()
        moment.cancel()
        #expect(rail.expandWearsGlass && rail.expandButton.configuration?.image != nil, "no glass on the unfurl")
        // Yielded to the panel, it goes; given the row back, it materialises
        // again at once.
        rail.yieldToPanel()
        #expect(!rail.expandWearsGlass && !rail.debugExpandShown)
        rail.reclaimFromPanel(animated: true)
        #expect(rail.expandWearsGlass && rail.debugExpandShown, "the glass did not come back")
        rail.removeFromSuperview()
        #expect(!rail.expandWearsGlass, "the glass stayed off the window")
        #expect(rail.pendingGlassChange == nil)
    }

    @Test func aTapCountsOneMoreAndTintsTheEmote() {
        let emotes = self.emotes(4)
        let rail = ReactionRailView(engine: warmEngine(emotes))
        rail.configure(items: items(emotes), showsExpand: false, availableWidth: 408)
        let reacted = rail.react(at: 2, reducesMotion: true)
        #expect(reacted?.count == 25 && reacted?.isMine == true)
        #expect(rail.items[2].count == 25)
        #expect(rail.debugCountText(2) == "25")
        #expect(rail.slots[2].accessibilityTraits.contains(.selected))
        #expect(rail.react(at: 9, reducesMotion: true) == nil)
    }

    /// Up over the window: the rail the screen's width, centred with nothing
    /// lifted; a tap on an emote reacts ONCE, counted, then the overlay
    /// closes.
    @Test func aTapReactsOnceAndCloses() async throws {
        let emotes = self.emotes(5)
        let overlay = ReactionRailOverlay(engine: warmEngine(emotes))
        overlay.reducesMotion = { true }
        var reactions: [ReactionRailItem] = []
        var dismissed = 0
        overlay.onSelect = { reactions.append($0) }
        overlay.onDismiss = { dismissed += 1 }
        try await hosting { window, source in
            overlay.present(items(emotes), from: .init(view: source), in: window)
            #expect(overlay.isPresented)
            #expect(overlay.debugHost.superview === window)
            #expect(overlay.debugPreviewFrame == nil, "a preview with nothing lifted")
            let rail = overlay.rail.frame
            #expect(rail.minX == 16 && rail.maxX == 424, "the rail is not the screen's width")
            overlay.rail.debugTap(1)
            overlay.rail.debugTap(1)
            overlay.rail.debugTap(3)
            #expect(reactions.map(\.emote) == [emotes[1]], "the tap reacted more than once")
            #expect(reactions.first?.count == 13 && reactions.first?.isMine == true)
            // Then it closes on its own, once the pop has played.
            #expect(await settle { dismissed == 1 }, "the reaction did not close the rail")
            #expect(!overlay.isPresented && overlay.debugHost.superview == nil)
        }
    }

    @Test func aTapOutsideOrTheEscapeCloses() async throws {
        let emotes = self.emotes(3)
        let overlay = ReactionRailOverlay(engine: warmEngine(emotes))
        overlay.reducesMotion = { true }
        var selected = 0
        overlay.onSelect = { _ in selected += 1 }
        try await hosting { window, source in
            let pressed = ReactionRailOverlay.Source(view: source)
            overlay.present(items(emotes), from: pressed, in: window)
            overlay.debugTapOutside()
            #expect(!overlay.isPresented, "a tap outside did not close")
            overlay.present(items(emotes), from: pressed, in: window)
            #expect(overlay.isPresented, "it did not open again")
            #expect(overlay.debugEscape())
            #expect(!overlay.isPresented, "the escape did not close")
            #expect(selected == 0)
            #expect(overlay.debugHost.accessibilityViewIsModal)
        }
    }

    /// Its look is the pressed control's: dark over the media page, the
    /// text page's own appearance.
    @Test func theOverlayTakesThePressedControlsAppearance() async throws {
        let emotes = self.emotes(2)
        let overlay = ReactionRailOverlay(engine: warmEngine(emotes))
        overlay.reducesMotion = { true }
        try await hosting { window, source in
            source.overrideUserInterfaceStyle = .dark
            let pressed = ReactionRailOverlay.Source(view: source)
            overlay.present(items(emotes), from: pressed, in: window)
            #expect(overlay.debugHost.overrideUserInterfaceStyle == .dark)
            overlay.dismiss(animated: false)
            source.overrideUserInterfaceStyle = .light
            overlay.present(items(emotes), from: pressed, in: window)
            #expect(overlay.debugHost.overrideUserInterfaceStyle == .light)
            overlay.dismiss(animated: false)
        }
    }

    // MARK: - ❤️, the page's like

    /// ❤️ in the rail is the page's ♥ (the owner, 2026-12-21): read "Like"
    /// with the post's like count, selected while the viewer likes it, and
    /// following the page's like (`setLike`); a tap counts one more at once,
    /// as the page's ♥ answers.
    @Test func theLikeIsReadAsThePagesLikeWithItsCountAndFollowsIt() throws {
        let emotes = self.emotes(4)
        let rail = ReactionRailView(engine: warmEngine(emotes))
        let like = ReactionRailItem(emote: emotes[0], count: 309, isMine: true, isLike: true)
        rail.configure(items: [like] + items(Array(emotes.dropFirst())), showsExpand: false, availableWidth: 408)
        let index = try #require(rail.likeIndex)
        let slot = rail.slots[index]
        #expect(slot.accessibilityLabel == "Like", "❤️ is not read as the like")
        #expect(slot.accessibilityValue == "309" && slot.accessibilityTraits.contains(.selected))
        rail.setLike(count: 1_250, isMine: false)
        #expect(rail.debugCountText(index) == "1.2K")
        #expect(!slot.accessibilityTraits.contains(.selected), "the tint stayed after the like went")
        let tapped = rail.react(at: index, reducesMotion: true)
        #expect(tapped?.isLike == true && tapped?.count == 1_251 && tapped?.isMine == true)
        #expect(rail.items.filter(\.isLike).count == 1)
    }

    /// Up over the window, ❤️ leads the row as handed — the other emotes in
    /// their order after it; a tap on it is the like (`onSelect`, once), and
    /// the rail closes as after any reaction. The page's like then moves ❤️.
    @Test func theLikeLeadsTheRowAndItsTapIsTheLike() async throws {
        let emotes = self.emotes(7)
        let overlay = ReactionRailOverlay(engine: warmEngine(emotes))
        overlay.reducesMotion = { true }
        var selected: [ReactionRailItem] = []
        var dismissed = 0
        overlay.onSelect = { selected.append($0) }
        overlay.onDismiss = { dismissed += 1 }
        try await hosting { window, source in
            let like = ReactionRailItem(emote: emotes[0], count: 14, isMine: false, isLike: true)
            let others = items(Array(emotes.dropFirst()))
            overlay.present([like] + others, from: .init(view: source), in: window)
            let rail = overlay.rail
            #expect(rail.likeIndex == 0, "❤️ does not lead the row")
            #expect(Array(rail.items.dropFirst()) == others, "the emotes lost their order")
            overlay.setLike(count: 15, isMine: true)
            #expect(rail.debugCountText(0) == "15")
            rail.debugTap(0)
            rail.debugTap(0)
            #expect(selected.count == 1 && selected.first?.isLike == true, "the like was not told once")
            #expect(await settle { dismissed == 1 }, "the like did not close the rail")
        }
    }
}
