import Foundation
@testable import MediaCore
@testable import MediaUI
import Testing
import UIKit
@testable import EmoteKit

/// The rail pulled into the full panel (#3078), over a window: the pull
/// stretches the rail and moves the ♥ with the finger and gives back when
/// it goes back or lifts short; past the threshold the card — the emote
/// keyboard's own panel, the post's reactions first — grows with the rail's
/// emotes as its first row, fitting the screen; a tap in it reacts once and
/// closes; a tap outside or a downward swipe at its top closes; the chevron
/// opens it in one go; Reduce Motion cross-fades.
@MainActor
@Suite(.serialized, .sharesMainThread)
struct ReactionPanelTests {
    /// Art resident for every emote the panel can show, so tiles present at
    /// once and nothing bakes (tiny frames: the same art for each).
    private static let engine: EmoteEngine = {
        let engine = EmoteEngine(diskCache: nil)
        let art = EmoteStripTests.sheetArt(frames: 2, step: 0.1)
        for emote in engine.catalog.all {
            engine.insert(art, for: emote, pixelSide: EmoteTileView.pixelSide, motion: .loop)
            engine.insert(art, for: emote, pixelSide: EmoteTileView.pixelSide, motion: .still)
        }
        return engine
    }()

    private static func emotes(_ count: Int) -> [Emote] {
        Array(EmoteCatalog.shared.all.filter(\.isUnicodeEmoji).prefix(count))
    }

    /// The post's reactions: counted, then two without, the second the
    /// viewer's.
    private static func reactions(_ count: Int) -> [ReactionRailItem] {
        emotes(count).enumerated().map { index, emote in
            ReactionRailItem(emote: emote, count: index < count - 2 ? 900 - 100 * index : nil, isMine: index == 1)
        }
    }

    private static func scratchRecents() -> EmoteRecents {
        let suite = "reaction-panel-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        return EmoteRecents(defaults: defaults, key: suite)
    }

    private static func scratchHeights() -> EmoteKeyboardHeight {
        let suite = "reaction-panel-heights-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        return EmoteKeyboardHeight(defaults: defaults)
    }

    /// An overlay offering the panel, its first section the post's eight.
    private func makeOverlay(reducesMotion: Bool = false) -> ReactionRailOverlay {
        let overlay = ReactionRailOverlay(engine: Self.engine, recents: Self.scratchRecents())
        overlay.showsExpandButton = true
        overlay.heights = Self.scratchHeights()
        overlay.reducesMotion = { reducesMotion }
        overlay.panelReactions = { limit in Array(Self.reactions(8).prefix(limit)) }
        return overlay
    }

    /// A 440 × 956 window with a ♥-sized source at `y`, the rail opened
    /// over it; taken down at the end.
    private func presenting(
        _ overlay: ReactionRailOverlay, sourceY: CGFloat = 760, _ body: (UIWindow, UIView) async throws -> Void
    ) async rethrows {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        window.isHidden = false
        let source = UIView(frame: CGRect(x: 245, y: sourceY, width: 44, height: 44))
        window.addSubview(source)
        defer {
            overlay.dismiss(animated: false)
            window.subviews.forEach { $0.removeFromSuperview() }
            window.isHidden = true
        }
        let pressed = ReactionRailOverlay.Source(view: source, lift: source.bounds, anchor: source.bounds)
        overlay.present(Array(Self.reactions(8).prefix(7)), from: pressed, in: window)
        try await body(window, source)
    }

    /// The emotes' squares on the rail, in the window's space.
    private func railEmotes(_ overlay: ReactionRailOverlay, in window: UIWindow) -> [CGRect] {
        overlay.rail.items.indices.map { overlay.rail.convert(overlay.rail.debugEmoteFrame($0), to: window) }
    }

    /// The panel's first row's emote squares, in the window's space.
    private func panelEmotes(_ picker: EmotePickerView, count: Int, in window: UIWindow) -> [CGRect] {
        (0..<count).compactMap { item in
            let cell = picker.collectionView.cellForItem(at: IndexPath(item: item, section: 0)) as? ReactionPanelCell
            return cell.map { $0.slot.tile.convert($0.slot.tile.bounds, to: window) }
        }
    }

    // MARK: - The pull

    /// The finger's travel, both ways: the ♥ and the rail's bottom follow
    /// with the scroll view's resistance; the rail keeps its top, the
    /// chevron becomes a pill, the emotes stay centred.
    @Test func aPullStretchesTheRailAndMovesTheHeartWithTheFingerBothWays() async throws {
        let overlay = makeOverlay()
        try await presenting(overlay) { window, _ in
            let rail = overlay.rail
            let top = rail.frame.minY
            let rest = overlay.debugLiftedFrame
            let restHeight = rail.capsuleFrame.height
            let disc = rail.debugExpandDiscFrame
            let emote = rail.debugEmoteFrame(2)
            let model = ReactionPanelPull(dimension: window.bounds.height)
            overlay.debugPull(by: 24)
            let stretch = model.offset(forTravel: 24)
            #expect(abs(rail.stretch - stretch) < 0.001)
            #expect(rail.frame.minY == top, "the rail's top moved")
            #expect(abs(rail.capsuleFrame.height - (restHeight + stretch)) < 0.001)
            #expect(abs(overlay.debugLiftedFrame.minY - (rest.minY + stretch)) < 0.001, "the ♥ did not follow")
            #expect(abs(rail.debugExpandDiscFrame.height - (disc.height + stretch)) < 0.001)
            #expect(abs(rail.debugExpandDiscFrame.minY - disc.minY) < 0.001, "the pill did not keep its top")
            #expect(abs(rail.debugExpandGlyphFrame.maxY - rail.debugExpandDiscFrame.maxY) < 0.001)
            #expect(abs(rail.debugEmoteFrame(2).midY - (emote.midY + stretch / 2)) < 0.001)
            overlay.debugPull(by: 8)
            #expect(abs(rail.stretch - model.offset(forTravel: 8)) < 0.001, "going back did not give back")
            overlay.debugPull(by: -30)
            #expect(rail.stretch == 0 && overlay.debugLiftedFrame == rest)
            #expect(!overlay.isExpanded)
        }
    }

    /// Lifted short of the threshold: everything springs back to rest.
    @Test func releasedShortOfTheThresholdItSpringsBack() async throws {
        let overlay = makeOverlay()
        try await presenting(overlay) { _, _ in
            let rest = overlay.debugLiftedFrame
            overlay.debugPull(by: 30)
            #expect(overlay.rail.stretch > 0)
            overlay.debugEndPull(velocity: 0)
            #expect(await settle { overlay.rail.stretch == 0 }, "the rail did not spring back")
            #expect(overlay.debugLiftedFrame == rest)
            #expect(!overlay.isExpanded && overlay.isPresented)
        }
    }

    /// The press's own finger, carrying on downward, is the pull.
    @Test func theLongPresssFingerCarryingOnPulls() async throws {
        let overlay = makeOverlay()
        try await presenting(overlay) { _, _ in
            let finger = HeldFinger(y: 500)
            overlay.follow(finger)
            finger.y = 520
            overlay.fingerChanged(finger)
            let expected = ReactionPanelPull(dimension: 956).offset(forTravel: 20)
            #expect(abs(overlay.rail.stretch - expected) < 0.001, "the finger did not pull")
            finger.y = 500 + overlay.debugThresholdTravel + 1
            overlay.fingerChanged(finger)
            #expect(overlay.isExpanded, "the finger past the threshold did not open the panel")
            #expect(overlay.debugExpansions == 1)
        }
    }

    // MARK: - The growth

    /// Past the threshold, with room below: the card keeps the rail's edge
    /// and width and its first row IS the rail's emotes, where they were;
    /// the capsule handed over in one frame.
    @Test func pastTheThresholdTheRailsEmotesStayAsTheFirstRow() async throws {
        let overlay = makeOverlay()
        try await presenting(overlay, sourceY: 300) { window, _ in
            let travel = overlay.debugThresholdTravel
            overlay.debugPull(by: travel - 1)
            let capsule = overlay.rail.convert(overlay.rail.capsuleFrame, to: window)
            let before = railEmotes(overlay, in: window)
            overlay.debugPull(by: travel + 1)
            #expect(overlay.isExpanded)
            #expect(!overlay.rail.debugDrawsCapsule, "the rail still draws under the card")
            let picker = try #require(overlay.debugPanel)
            let card = try #require(overlay.debugPanelFrame)
            #expect(card.minX == capsule.minX && card.width == capsule.width)
            #expect(card.minY < capsule.minY, "the top did not grow up over the title")
            let after = panelEmotes(picker, count: before.count, in: window)
            #expect(after.count == before.count)
            for (rail, panel) in zip(before, after) {
                let moved = abs(rail.midX - panel.midX) + abs(rail.midY - panel.midY)
                #expect(moved < 0.02, "\(rail) → \(panel)")
                #expect(abs(rail.width - panel.width) < 0.01)
            }
        }
    }

    /// Low on the page: the card grows down to the bottom safe area less
    /// 16 pt, then up, the first row moving up with it; the ♥ pushed below.
    @Test func lowOnThePageTheCardFitsByGrowingDownThenUp() async throws {
        let overlay = makeOverlay()
        try await presenting(overlay, sourceY: 800) { window, _ in
            let before = railEmotes(overlay, in: window)
            overlay.expand()
            let card = try #require(overlay.debugPanelFrame)
            let bottom = window.bounds.maxY - window.safeAreaInsets.bottom - ReactionPanelGrowth.bottomMargin
            #expect(abs(card.maxY - bottom) < 0.01, "\(card.maxY) against \(bottom)")
            let height = overlay.heights.height(
                screenSize: window.screen.bounds.size, bottomInset: window.safeAreaInsets.bottom
            )
            #expect(card.height == min(height, bottom - window.safeAreaInsets.top - ReactionPanelGrowth.topMargin))
            let picker = try #require(overlay.debugPanel)
            let after = panelEmotes(picker, count: before.count, in: window)
            let first = try #require(after.first)
            let railFirst = try #require(before.first)
            #expect(first.midY < railFirst.midY, "the first row did not move up with the card")
            #expect(abs(first.midX - railFirst.midX) < 0.01)
            #expect(overlay.debugLiftedFrame.minY >= card.maxY, "the ♥ is under the card")
        }
    }

    // MARK: - The panel

    /// The keyboard's panel: the post's section first with its counts (the
    /// rail's emotes leading), then the keyboard's sections; no delete key
    /// and no magnifier, a section button for each section.
    @Test func thePanelIsTheKeyboardsWithThePostsReactionsFirst() async throws {
        let overlay = makeOverlay()
        try await presenting(overlay, sourceY: 300) { _, _ in
            overlay.expand()
            let picker = try #require(overlay.debugPanel)
            let post = Self.reactions(8)
            #expect(picker.sections.first?.title == "This post")
            #expect(picker.sections.first?.emotes == post.map(\.emote))
            #expect(Array(post.prefix(7).map(\.emote)) == overlay.rail.items.map(\.emote))
            let keyboard = EmoteComposing.sections(catalog: Self.engine.catalog, recents: [])
            #expect(Array(picker.sections.dropFirst()) == keyboard, "not the keyboard's sections after the post's")
            let cell = try #require(
                picker.collectionView.cellForItem(at: IndexPath(item: 0, section: 0)) as? ReactionPanelCell
            )
            #expect(cell.slot.countLabel.text == "900" && cell.accessibilityValue == "900")
            #expect(cell.accessibilityLabel == post[0].emote.name)
            let mine = try #require(
                picker.collectionView.cellForItem(at: IndexPath(item: 1, section: 0)) as? ReactionPanelCell
            )
            #expect(mine.accessibilityTraits.contains(.selected), "the viewer's own is not marked")
            let tile = try #require(picker.collectionView.cellForItem(at: IndexPath(item: 0, section: 1)))
            #expect(tile is EmoteTileCell, "the keyboard's sections are not its tiles")
            let bar = try #require(picker.sectionBarGlass.contentView.subviews.first as? UIStackView)
            #expect(bar.arrangedSubviews.count == picker.sections.count, "a delete key or a magnifier")
        }
    }

    /// The keyboard keeps its delete key and its magnifier.
    @Test func theKeyboardsPanelIsUnchanged() {
        let panel = EmotePickerView(engine: Self.engine)
        panel.reload(recents: [])
        let bar = panel.sectionBarGlass.contentView.subviews.first as? UIStackView
        #expect(bar?.arrangedSubviews.count == panel.sections.count + 2)
        #expect(panel.sections == EmoteComposing.sections(catalog: Self.engine.catalog, recents: []))
        #expect(panel.inputViewStyle == .keyboard)
    }

    /// A tap in the panel reacts ONCE, as on the rail — the post's emote
    /// counted one more and the viewer's — lands in the recents, then
    /// closes.
    @Test func aTapInThePanelReactsOnceAndCloses() async throws {
        let overlay = makeOverlay()
        var reactions: [ReactionRailItem] = []
        var dismissed = 0
        overlay.onSelect = { reactions.append($0) }
        overlay.onDismiss = { dismissed += 1 }
        try await presenting(overlay, sourceY: 300) { _, _ in
            overlay.expand()
            overlay.debugPick(at: IndexPath(item: 2, section: 0))
            overlay.debugPick(at: IndexPath(item: 2, section: 0))
            overlay.debugPick(at: IndexPath(item: 0, section: 1))
            let post = Self.reactions(8)
            #expect(reactions.map(\.emote) == [post[2].emote], "the tap reacted more than once")
            #expect(reactions.first?.count == 701 && reactions.first?.isMine == true)
            #expect(overlay.recents.ids.first == post[2].emote.id, "the pick is not among the recents")
            #expect(await settle { dismissed == 1 }, "the reaction did not close the panel")
            #expect(!overlay.isPresented && !overlay.isExpanded)
        }
    }

    /// A tap outside the card closes; so does a downward swipe once the
    /// grid is at its top — not one in the middle of the grid.
    @Test func aTapOutsideOrADownwardSwipeAtTheTopCloses() async throws {
        let overlay = makeOverlay()
        try await presenting(overlay, sourceY: 300) { window, source in
            overlay.expand()
            overlay.debugTapOutside()
            #expect(!overlay.isPresented, "a tap outside did not close")
            let pressed = ReactionRailOverlay.Source(view: source, lift: source.bounds, anchor: source.bounds)
            overlay.present(Array(Self.reactions(7)), from: pressed, in: window)
            overlay.expand()
            let picker = try #require(overlay.debugPanel)
            let grid = picker.collectionView
            grid.setContentOffset(CGPoint(x: 0, y: 300), animated: false)
            picker.endDragging(velocity: CGPoint(x: 0, y: -3))
            #expect(overlay.isPresented, "a swipe in the middle of the grid closed it")
            grid.setContentOffset(CGPoint(x: 0, y: -grid.adjustedContentInset.top - 60), animated: false)
            picker.endDragging(velocity: .zero)
            #expect(!overlay.isPresented || overlay.debugPanel == nil, "the swipe at the top did not close")
            #expect(await settle { !overlay.isPresented })
        }
    }

    /// The chevron is a button, "All emotes", that opens the panel in one go.
    @Test func theChevronOpensItInOneGoForVoiceOverToo() async throws {
        let overlay = makeOverlay()
        try await presenting(overlay) { _, _ in
            let chevron = overlay.rail.expandButton
            #expect(overlay.rail.debugExpandShown)
            #expect(chevron.accessibilityLabel == "All emotes" && chevron.accessibilityTraits.contains(.button))
            chevron.sendActions(for: .primaryActionTriggered)
            #expect(overlay.isExpanded && overlay.debugExpansions == 1)
            #expect(overlay.rail.stretch == 0)
            #expect(overlay.debugHost.accessibilityViewIsModal)
        }
    }

    /// Reduce Motion: nothing stretches, nothing moves; past the threshold's
    /// travel the rail cross-fades into the panel, standing where it ends.
    @Test func reduceMotionCrossFadesWithNoStretch() async throws {
        let overlay = makeOverlay(reducesMotion: true)
        try await presenting(overlay, sourceY: 300) { _, _ in
            let rest = overlay.debugLiftedFrame
            overlay.debugPull(by: 30)
            #expect(overlay.rail.stretch == 0 && overlay.debugLiftedFrame == rest, "it stretched")
            overlay.debugPull(by: overlay.debugThresholdTravel + 1)
            #expect(overlay.isExpanded)
            #expect(overlay.rail.debugDrawsCapsule, "the rail grew instead of fading")
            #expect(overlay.rail.alpha == 0, "the rail did not fade out")
            #expect(overlay.debugLiftedFrame == rest, "the ♥ moved")
        }
    }

    /// The rail's opening asks for the panel's first screen of art at once
    /// (a reaction is coming: Telegram's panel opens drawn); what is drawn
    /// already is not asked again, and closing lets the rest go.
    @Test func theRailOpeningWarmsThePanelsFirstScreen() async throws {
        let engine = EmoteEngine(diskCache: nil)
        let post = Self.reactions(8)
        let art = EmoteStripTests.sheetArt(frames: 2, step: 0.1)
        for item in post.prefix(7) {
            engine.insert(art, for: item.emote, pixelSide: EmoteTileView.pixelSide, motion: .loop)
            engine.insert(art, for: item.emote, pixelSide: EmoteTileView.pixelSide, motion: .still)
        }
        let overlay = ReactionRailOverlay(engine: engine, recents: Self.scratchRecents())
        overlay.showsExpandButton = true
        overlay.heights = Self.scratchHeights()
        overlay.reducesMotion = { true }
        overlay.panelReactions = { limit in Array(post.prefix(limit)) }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        window.isHidden = false
        let source = UIView(frame: CGRect(x: 245, y: 760, width: 44, height: 44))
        window.addSubview(source)
        defer {
            window.subviews.forEach { $0.removeFromSuperview() }
            window.isHidden = true
        }
        let pressed = ReactionRailOverlay.Source(view: source, lift: source.bounds, anchor: source.bounds)
        overlay.present(Array(post.prefix(7)), from: pressed, in: window)
        let pending = overlay.panelPrefetch.pendingKeys
        #expect(pending.contains { $0.hasPrefix(post[7].emote.id + "|") }, "the panel's first row is not warmed")
        #expect(!pending.contains { $0.hasPrefix(post[0].emote.id + "|") }, "drawn art asked for again")
        #expect(pending.count > 8, "only the first row warmed")
        overlay.dismiss(animated: false)
        #expect(overlay.panelPrefetch.pendingKeys.isEmpty, "closing kept the warm going")
    }

    /// No panel offered (a host without it): no chevron, and a pull does
    /// nothing.
    @Test func withoutThePanelAPullDoesNothing() async throws {
        let overlay = makeOverlay()
        overlay.showsExpandButton = false
        try await presenting(overlay) { _, _ in
            #expect(!overlay.rail.debugExpandShown)
            overlay.debugPull(by: 200)
            #expect(overlay.rail.stretch == 0 && !overlay.isExpanded)
        }
    }

    // MARK: - ❤️, the page's like (#3077)

    /// ❤️ handed to the rail keeps its place in the panel's first row (the
    /// row is the rail's, so it stays on the rail's emotes), and a ❤️
    /// wherever the panel shows it — that row, or the Noto section — is the
    /// like: told once, as the like, its count one more, no recent kept,
    /// read "Like"; then the close.
    @Test func theHeartKeepsItsPlaceInThePanelAndAnyHeartThereLikes() async throws {
        let overlay = makeOverlay()
        var told: [ReactionRailItem] = []
        var dismissed = 0
        overlay.onSelect = { told.append($0) }
        overlay.onDismiss = { dismissed += 1 }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        window.isHidden = false
        let source = UIView(frame: CGRect(x: 245, y: 300, width: 44, height: 44))
        window.addSubview(source)
        defer {
            overlay.dismiss(animated: false)
            window.subviews.forEach { $0.removeFromSuperview() }
            window.isHidden = true
        }
        let heart = try #require(Self.engine.catalog.emote(id: "noto:2764_fe0f"))
        let like = ReactionRailItem(emote: heart, count: 41, isMine: false, isLike: true)
        let pressed = ReactionRailOverlay.Source(view: source, lift: source.bounds, anchor: source.bounds)
        overlay.present([like] + Array(Self.reactions(8).prefix(6)), from: pressed, in: window)
        let index = try #require(overlay.rail.likeIndex)
        let row = overlay.leadingRow(limit: 8)
        #expect(Array(row.prefix(7)) == overlay.rail.items, "the panel's first row is not the rail's")
        #expect(row.count == 8 && row[index].isLike && row.filter(\.isLike).count == 1)
        overlay.expand()
        let picker = try #require(overlay.debugPanel)
        let first = picker.collectionView.cellForItem(at: IndexPath(item: index, section: 0)) as? ReactionPanelCell
        #expect(first?.accessibilityLabel == "Like" && first?.accessibilityValue == "41")
        let noto = try #require(picker.sections.indices.dropFirst().lazy.compactMap { section in
            picker.sections[section].emotes.firstIndex(of: heart).map { IndexPath(item: $0, section: section) }
        }.first, "no ❤️ in the panel's sections")
        overlay.debugPick(at: noto)
        overlay.debugPick(at: IndexPath(item: index, section: 0))
        #expect(told.count == 1 && told.first?.isLike == true, "❤️ in the panel is not the like, once")
        #expect(told.first?.count == 42 && told.first?.isMine == true)
        #expect(!overlay.recents.ids.contains(heart.id), "the like was kept as a recent")
        #expect(await settle { dismissed == 1 }, "the like did not close the panel")
    }
}

/// A press's recogniser, its finger held where a test says.
@MainActor
private final class HeldFinger: UIGestureRecognizer {
    var y: CGFloat

    init(y: CGFloat) {
        self.y = y
        super.init(target: nil, action: nil)
    }

    /// Down and moving, whatever UIKit sets.
    override var state: UIGestureRecognizer.State {
        get { .changed }
        set { _ = newValue }
    }

    override func location(in view: UIView?) -> CGPoint { CGPoint(x: 100, y: y) }
}
