import Foundation
@testable import MediaCore
@testable import MediaUI
import Testing
import UIKit
@testable import EmoteKit

/// The rail pulled into the full panel (#3078), over a window: the pull —
/// UP since #3088 — stretches the rail with the finger and gives back when
/// it goes back or lifts short; past the threshold the card — the emote
/// keyboard's own panel, the post's reactions first — grows with the rail's
/// row as its first row (#3086: the same scrolling row, scrolled as far),
/// fitting the screen, the preview making room; a tap in it reacts once and
/// closes; a tap outside closes; pulled down past its top it closes back
/// into the rail; the chevron opens it in one go; Reduce Motion cross-fades.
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

    /// An overlay offering the panel.
    private func makeOverlay(reducesMotion: Bool = false) -> ReactionRailOverlay {
        let overlay = ReactionRailOverlay(engine: Self.engine, recents: Self.scratchRecents())
        overlay.showsExpandButton = true
        overlay.heights = Self.scratchHeights()
        overlay.reducesMotion = { reducesMotion }
        return overlay
    }

    /// What the page lifts (#3086): a tall clip filling the page puts the
    /// rail low; a panorama (3:1) stands mid-screen, the rail under it with
    /// room below for the panel.
    private enum Lift {
        case tall, wide

        func content(in bounds: CGRect) -> ReactionPreviewContent {
            switch self {
            case .tall:
                let width = bounds.height * 9 / 16
                let whole = CGRect(x: bounds.midX - width / 2, y: 0, width: width, height: bounds.height)
                return ReactionPreviewContent(
                    view: UIView(), visibleFrame: bounds, pictureFrame: whole, restCornerRadius: 14
                )
            case .wide:
                let height = bounds.width / 3
                let picture = CGRect(x: 0, y: bounds.midY - height / 2, width: bounds.width, height: height)
                return ReactionPreviewContent(
                    view: UIView(), visibleFrame: picture, pictureFrame: picture, restCornerRadius: 14
                )
            }
        }
    }

    /// A 440 × 956 window, the rail of the post's `count` reactions opened
    /// under `lift`'s preview; taken down at the end.
    private func presenting(
        _ overlay: ReactionRailOverlay, lift: Lift = .tall, count: Int = 8,
        _ body: (UIWindow, UIView) async throws -> Void
    ) async rethrows {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        window.isHidden = false
        let source = UIView(frame: CGRect(x: 245, y: 760, width: 44, height: 44))
        window.addSubview(source)
        defer {
            overlay.dismiss(animated: false)
            window.subviews.forEach { $0.removeFromSuperview() }
            window.isHidden = true
        }
        let pressed = ReactionRailOverlay.Source(view: source, preview: lift.content(in: window.bounds))
        overlay.present(Self.reactions(count), from: pressed, in: window)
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

    /// The finger's travel up, both ways: the rail's top follows with the
    /// scroll view's resistance, its bottom kept; the chevron becomes a pill
    /// led by its glyph, the emotes stay centred; the preview above rises
    /// with it.
    @Test func aPullUpStretchesTheRailWithTheFingerBothWays() async throws {
        let overlay = makeOverlay()
        try await presenting(overlay) { window, _ in
            overlay.debugSettle()
            let rail = overlay.rail
            let bottom = rail.frame.maxY
            let top = rail.frame.minY
            let preview = try #require(overlay.debugPreviewFrame)
            let restHeight = rail.capsuleFrame.height
            let disc = rail.debugExpandDiscFrame
            let emote = rail.debugEmoteFrame(2)
            let model = ReactionPanelPull(dimension: window.bounds.height)
            overlay.debugPull(by: 24)
            let stretch = model.offset(forTravel: 24)
            #expect(abs(rail.stretch - stretch) < 0.001)
            #expect(abs(rail.frame.maxY - bottom) < 0.001, "the rail's bottom moved")
            #expect(abs(rail.frame.minY - (top - stretch)) < 0.001, "the rail's top did not rise with the finger")
            #expect(abs(rail.capsuleFrame.height - (restHeight + stretch)) < 0.001)
            let risen = try #require(overlay.debugPreviewFrame)
            #expect(abs(risen.minY - (preview.minY - stretch)) < 0.001, "the preview did not rise with the pull")
            #expect(abs(rail.debugExpandDiscFrame.height - (disc.height + stretch)) < 0.001)
            #expect(abs(rail.debugExpandGlyphFrame.minY - rail.debugExpandDiscFrame.minY) < 0.001,
                    "the glyph does not lead the pill")
            #expect(abs(rail.debugEmoteFrame(2).midY - (emote.midY + stretch / 2)) < 0.001)
            overlay.debugPull(by: 8)
            #expect(abs(rail.stretch - model.offset(forTravel: 8)) < 0.001, "going back did not give back")
            overlay.debugPull(by: -30)
            #expect(rail.stretch == 0)
            #expect(!overlay.isExpanded)
        }
    }

    /// Lifted short of the threshold: the rail springs back to rest.
    @Test func releasedShortOfTheThresholdItSpringsBack() async throws {
        let overlay = makeOverlay()
        try await presenting(overlay) { _, _ in
            overlay.debugPull(by: 30)
            #expect(overlay.rail.stretch > 0)
            overlay.debugEndPull(velocity: 0)
            #expect(await settle { overlay.rail.stretch == 0 }, "the rail did not spring back")
            #expect(!overlay.isExpanded && overlay.isPresented)
        }
    }

    /// The press's own finger, carrying on UP, is the pull; carrying on
    /// down, it is the way back to the post.
    @Test func theLongPresssFingerCarryingOnUpPullsAndDownGoesBack() async throws {
        let overlay = makeOverlay()
        try await presenting(overlay) { _, _ in
            overlay.debugSettle()
            let finger = HeldFinger(y: 500)
            overlay.follow(finger)
            finger.y = 480
            overlay.fingerChanged(finger)
            let expected = ReactionPanelPull(dimension: 956).offset(forTravel: 20)
            #expect(abs(overlay.rail.stretch - expected) < 0.001, "the finger did not pull")
            finger.y = 500 - overlay.debugThresholdTravel - 1
            overlay.fingerChanged(finger)
            #expect(overlay.isExpanded, "the finger past the threshold did not open the panel")
            #expect(overlay.debugExpansions == 1)
        }
        let back = makeOverlay()
        try await presenting(back) { _, _ in
            back.debugSettle()
            let finger = HeldFinger(y: 500)
            back.follow(finger)
            finger.y = 560
            back.fingerChanged(finger)
            #expect(back.debugIsSwipingBack && back.debugPresence < 1, "the finger down did not go back")
            #expect(back.rail.stretch == 0 && !back.isExpanded)
        }
    }

    // MARK: - The growth

    /// Past the threshold, with room below: the card keeps the rail's edge
    /// and width — the screen's — and its first row IS the rail's emotes,
    /// where they were; the capsule handed over in one frame.
    @Test func pastTheThresholdTheRailsEmotesStayAsTheFirstRow() async throws {
        let overlay = makeOverlay()
        try await presenting(overlay, lift: .wide) { window, _ in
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
            #expect(card.minX == 16 && card.maxX == 424, "the panel is not the screen's width")
            #expect(card.minY < capsule.minY, "the top did not grow up over the title")
            let after = panelEmotes(picker, count: before.count, in: window)
            #expect(after.count == before.count)
            // Within a pixel: the grid lays its tiles on the pixel grid.
            for (rail, panel) in zip(before, after) {
                let moved = max(abs(rail.midX - panel.midX), abs(rail.midY - panel.midY))
                #expect(moved < 0.34, "\(rail) → \(panel)")
                #expect(abs(rail.width - panel.width) < 0.01)
            }
        }
    }

    /// The panel's first row IS the rail's row (#3086): the same emotes in
    /// the same order, one row scrolling sideways, scrolled as far as the
    /// rail's was — the emotes the rail showed stay where they were.
    @Test func thePanelsFirstRowIsTheRailsScrollingRow() async throws {
        let overlay = makeOverlay()
        try await presenting(overlay, lift: .wide, count: 18) { window, _ in
            let rail = overlay.rail
            #expect(rail.layout.scrolls, "guard: the row scrolls")
            rail.debugScrollRow(to: 4 * rail.layout.pitch)
            let shown = (0..<rail.items.count).filter { index in
                let frame = rail.convert(rail.debugEmoteFrame(index), to: rail)
                return frame.minX >= rail.rowViewport.minX && frame.maxX <= rail.rowViewport.maxX
            }
            let before = shown.map { rail.convert(rail.debugEmoteFrame($0), to: window) }
            overlay.expand()
            let picker = try #require(overlay.debugPanel)
            #expect(picker.leading == rail.items, "the panel's first row is not the rail's")
            #expect(picker.collectionView.numberOfItems(inSection: 0) == 18)
            #expect(abs(picker.leadingRowOffset - rail.rowOffset) < 0.5, "the row's scroll was not carried over")
            for (index, frame) in zip(shown, before) {
                let cell = try #require(
                    picker.collectionView.cellForItem(at: IndexPath(item: index, section: 0)) as? ReactionPanelCell
                )
                let panel = cell.slot.tile.convert(cell.slot.tile.bounds, to: window)
                #expect(abs(panel.midX - frame.midX) < 0.5 && abs(panel.midY - frame.midY) < 0.5,
                        "emote \(index): \(frame) → \(panel)")
            }
            // One row: every tile of the section on one line.
            let rows = Set(picker.collectionView.indexPathsForVisibleItems.filter { $0.section == 0 }.compactMap {
                picker.collectionView.cellForItem(at: $0).map { Int($0.convert($0.bounds, to: window).midY.rounded()) }
            })
            #expect(rows.count == 1, "the first section is not one row: \(rows)")
            // Grown, the row stands on the grid's columns, as it did on the
            // rail (#3088, the owner: one start, nothing moves).
            overlay.debugSettle()
            #expect(abs(picker.leadingRowOffset - 4 * rail.layout.pitch) < 0.5, "the row's scroll moved")
            let grid = try #require((1..<picker.collectionView.numberOfSections).first {
                picker.collectionView.numberOfItems(inSection: $0) > 0
            })
            let column = try #require(picker.frameOfItem(at: IndexPath(item: 0, section: grid)))
            let first = try #require(picker.frameOfItem(at: IndexPath(item: 4, section: 0)))
            #expect(abs(first.midX - column.midX) < 0.5, "the grown row is off the grid: \(first) over \(column)")
        }
    }

    /// Low on the page (a tall clip lifted): the card grows down to the
    /// bottom safe area less 16 pt, then up, the first row moving up with
    /// it; the preview shrinks onto the card.
    @Test func lowOnThePageTheCardFitsByGrowingDownThenUp() async throws {
        let overlay = makeOverlay()
        try await presenting(overlay) { window, _ in
            let before = railEmotes(overlay, in: window)
            let rest = try #require(overlay.debugPreviewRest)
            overlay.expand()
            overlay.debugSettle()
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
            #expect(abs(first.midX - railFirst.midX) < 0.34)
            let preview = try #require(overlay.debugPreviewPoses.last?.visible)
            #expect(preview.maxY <= card.minY - ReactionPreviewLayout.panelGap + 0.01, "the preview is under the card")
            #expect(preview.height < rest.height && abs(preview.midX - rest.midX) < 0.01)
        }
    }

    // MARK: - The panel

    /// The keyboard's panel: the post's section first with its counts (the
    /// rail's emotes leading), then the keyboard's sections; no delete key
    /// and no magnifier, a section button for each section.
    @Test func thePanelIsTheKeyboardsWithThePostsReactionsFirst() async throws {
        let overlay = makeOverlay()
        try await presenting(overlay, lift: .wide) { _, _ in
            overlay.expand()
            let picker = try #require(overlay.debugPanel)
            let post = Self.reactions(8)
            #expect(picker.sections.first?.title == "This post")
            #expect(picker.sections.first?.emotes == post.map(\.emote))
            #expect(post.map(\.emote) == overlay.rail.items.map(\.emote))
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
        try await presenting(overlay, lift: .wide) { _, _ in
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

    /// A tap outside the card closes; a grid pulled down past its top in a
    /// scroll that began lower closes the panel back into the rail (#3088:
    /// the way down goes through the rail) — not one in the middle of the
    /// grid.
    @Test func aTapOutsideClosesAndAPullPastTheTopClosesThePanel() async throws {
        let overlay = makeOverlay()
        try await presenting(overlay, lift: .wide) { window, source in
            overlay.expand()
            overlay.debugTapOutside()
            #expect(!overlay.isPresented, "a tap outside did not close")
            overlay.debugSettle()
            let pressed = ReactionRailOverlay.Source(view: source, preview: Lift.wide.content(in: window.bounds))
            overlay.present(Array(Self.reactions(7)), from: pressed, in: window)
            overlay.debugSettle()
            overlay.expand()
            overlay.debugSettle()
            let picker = try #require(overlay.debugPanel)
            let grid = picker.collectionView
            grid.setContentOffset(CGPoint(x: 0, y: 300), animated: false)
            #expect(!picker.isScrolledToTop)
            picker.endDragging(velocity: CGPoint(x: 0, y: -3))
            #expect(overlay.isExpanded, "a swipe in the middle of the grid closed the panel")
            grid.setContentOffset(CGPoint(x: 0, y: -grid.adjustedContentInset.top - 60), animated: false)
            picker.endDragging(velocity: .zero)
            overlay.debugSettle()
            #expect(!overlay.isExpanded && overlay.isPresented, "the pull past the top did not close the panel")
            #expect(overlay.rail.debugDrawsCapsule)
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

    /// Reduce Motion: nothing stretches; past the threshold's travel the
    /// rail cross-fades into the panel, standing where it ends.
    @Test func reduceMotionCrossFadesWithNoStretch() async throws {
        let overlay = makeOverlay(reducesMotion: true)
        try await presenting(overlay, lift: .wide) { _, _ in
            let rest = overlay.debugPreviewFrame
            overlay.debugPull(by: 30)
            #expect(overlay.rail.stretch == 0 && overlay.debugPreviewFrame == rest, "it stretched")
            overlay.debugPull(by: overlay.debugThresholdTravel + 1)
            #expect(overlay.isExpanded)
            overlay.debugSettle()
            #expect(overlay.rail.debugDrawsCapsule, "the rail grew instead of fading")
            #expect(overlay.rail.alpha == 0, "the rail did not fade out")
            #expect(overlay.debugPanelCurrentFrame == overlay.debugPanelFrame, "the card grew")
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
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        window.isHidden = false
        let source = UIView(frame: CGRect(x: 245, y: 760, width: 44, height: 44))
        window.addSubview(source)
        defer {
            window.subviews.forEach { $0.removeFromSuperview() }
            window.isHidden = true
        }
        overlay.present(post, from: ReactionRailOverlay.Source(view: source), in: window)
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
    /// row IS the rail's, #3086), and a ❤️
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
        overlay.present([like] + Array(Self.reactions(8).prefix(7)), from: .init(view: source), in: window)
        let index = try #require(overlay.rail.likeIndex)
        #expect(index == 0, "❤️ does not lead the row")
        let row = overlay.leadingRow()
        #expect(row == overlay.rail.items, "the panel's first row is not the rail's")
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
