import DesignSystem
import Foundation
@testable import MediaCore
@testable import MediaUI
import Testing
import UIKit
@testable import EmoteKit

/// The rail grown into the full panel (#3078, #3215), over a window: the
/// emote keyboard's own panel, the post's reactions first; the rail's row its
/// first row (#3086: the same scrolling row, scrolled as far), in one
/// movement; its bar and the arrow in its corner; a tap in it reacts once and
/// closes; a tap outside closes; the arrow and a pull past the grid's end fold
/// it back into the rail; Reduce Motion cross-fades.
@MainActor
@Suite(.serialized, .sharesMainThread)
struct ReactionPanelTests {
    typealias Stage = ReactionOverlayStage

    // MARK: - The growth

    /// The rail's emotes ARE the first row from the first point of the drag,
    /// scrolled as far; the capsule handed over in one frame.
    @Test(arguments: Stage.Page.allCases) func theRailsRowIsTheFirstRow(_ page: Stage.Page) throws {
        let stage = Stage(page)
        defer { stage.close() }
        stage.open(Stage.reactions(18))
        let overlay = stage.overlay
        let rail = overlay.rail
        #expect(rail.layout.scrolls, "guard: the row scrolls")
        rail.debugScrollRow(to: 4 * rail.layout.pitch)
        let before = stage.railEmotes
        let shown = before.indices.filter {
            before[$0].minX >= rail.frame.minX && before[$0].maxX <= rail.frame.minX + rail.rowViewport.maxX
        }
        overlay.debugDrag(by: 0.01 * page.opening)
        #expect(overlay.isExpanded && !rail.debugDrawsRow, "the rail still draws under the card")
        let picker = try #require(overlay.debugPanel)
        #expect(picker.leading == rail.items, "the first row is not the rail's")
        for index in shown {
            let panel = try #require(stage.panelEmote(index))
            let moved = max(abs(panel.midX - before[index].midX), abs(panel.midY - before[index].midY))
            #expect(moved < 0.5, "emote \(index): \(before[index]) → \(panel)")
        }
        // Grown, the row stands on the grid's columns, as it did on the rail
        // (#3088, the owner: one start, nothing moves).
        overlay.debugEndDrag(velocity: 0)
        overlay.expand()
        overlay.debugSettle()
        #expect(abs((picker.shownLeadingRowOffset ?? 0) - 4 * rail.layout.pitch) < 0.5, "the row's scroll moved")
        let grid = try #require((1..<picker.collectionView.numberOfSections).first {
            picker.collectionView.numberOfItems(inSection: $0) > 0
        })
        let column = try #require(picker.frameOfItem(at: IndexPath(item: 0, section: grid)))
        let first = try #require(picker.frameOfItem(at: IndexPath(item: 4, section: 0)))
        #expect(abs(first.midX - column.midX) < 0.5, "the grown row is off the grid: \(first) over \(column)")
    }

    /// Grown: 8 pt left of the bar, between it and the arrow, on the arrow's
    /// right and under both, on one line; the round ends concentric with the
    /// card's corners.
    @Test(arguments: Stage.Page.allCases) func theBarAndTheArrowStandConcentricInTheCard(_ page: Stage.Page) throws {
        let stage = Stage(page)
        defer { stage.close() }
        stage.open()
        stage.overlay.expand()
        stage.overlay.debugSettle()
        let card = try #require(stage.overlay.debugPanelCurrentFrame)
        #expect(card == stage.overlay.debugPanelFrame)
        let glass = try #require(stage.overlay.debugPanel?.sectionBarGlass)
        let bar = glass.convert(glass.bounds, to: stage.window)
        let arrow = stage.overlay.debugArrow.frame
        #expect(arrow.size == CGSize(width: 44, height: 44) && abs(bar.height - 44) < 0.01)
        let gaps = [
            bar.minX - card.minX, arrow.minX - bar.maxX, card.maxX - arrow.maxX, card.maxY - arrow.maxY,
            card.maxY - bar.maxY
        ]
        #expect(gaps.allSatisfy { abs($0 - 8) < 0.01 }, "the gaps are \(gaps)")
        #expect(ReactionPanelGrowth.cornerRadius == CGFloat(30))
    }

    /// The bar comes last, wears no glass before, and goes on the way back.
    @Test func theBarComesLast() throws {
        let stage = Stage()
        defer { stage.close() }
        stage.open()
        let overlay = stage.overlay
        let travel = try #require(overlay.growth?.travel)
        overlay.debugDrag(by: -travel * 0.6)
        let picker = try #require(overlay.debugPanel)
        #expect(!picker.showsBar && picker.sectionBarGlass.effect == nil)
        #expect(!picker.sectionBarGlass.isUserInteractionEnabled, "a bar not shown takes the touch")
        overlay.debugDrag(by: -travel * 0.9)
        #expect(picker.showsBar && picker.sectionBarGlass.effect is UIGlassEffect)
        // It rides the card's foot meanwhile.
        let card = try #require(overlay.debugPanelCurrentFrame)
        let bar = picker.sectionBarGlass.convert(picker.sectionBarGlass.bounds, to: stage.window)
        #expect(abs(card.maxY - bar.maxY - 8) < 0.01)
        overlay.debugDrag(by: -travel * 0.6)
        #expect(!picker.showsBar)
    }

    /// The library folds by itself faster than the bar's glass leaves: the
    /// bar goes from the first frame, and never lies on the counts (filmed).
    @Test func theBarLeavesFirstWhenTheLibraryFolds() throws {
        let stage = Stage()
        defer { stage.close() }
        stage.open()
        let overlay = stage.overlay
        overlay.expand()
        overlay.debugSettle()
        let picker = try #require(overlay.debugPanel)
        #expect(picker.showsBar && !picker.sectionBarGlass.isHidden)
        var now: CFTimeInterval = CACurrentMediaTime()
        overlay.debugHoldClock { now }
        overlay.debugTapArrow()
        now += 0.01
        overlay.debugTick()
        #expect(overlay.panelShare.value > ReactionPanelGrowth.barHides, "guard: still nearly grown")
        #expect(!picker.showsBar, "the bar waits for the fold")
        overlay.panelShare.set(ReactionPanelGrowth.barGone - 0.01)
        #expect(picker.sectionBarGlass.isHidden, "the bar lies on the counts")
        overlay.debugSettle()
        overlay.expand()
        overlay.debugSettle()
        #expect(picker.showsBar && !picker.sectionBarGlass.isHidden, "the bar did not come back")
    }

    /// The bar's icons keep their size and their pitch, in a row that scrolls,
    /// the section on show brought in view.
    @Test func theBarsIconsScrollAndTheSectionOnShowIsInView() throws {
        let stage = Stage()
        defer { stage.close() }
        stage.open()
        stage.overlay.expand()
        stage.overlay.debugSettle()
        let picker = try #require(stage.overlay.debugPanel)
        let strip = picker.sectionStrip
        let buttons = picker.sectionButtons
        #expect(buttons.count == picker.sections.count, "a delete key or a magnifier")
        #expect(buttons.allSatisfy { $0.isDescendant(of: strip) && $0.frame.width == EmoteSectionStrip.pitch })
        #expect(strip.contentSize.width > strip.bounds.width, "guard: the icons do not all fit")
        #expect(strip.layer.mask != nil, "the row's cut end does not fade")
        let last = buttons.count - 1
        strip.reveal(last, animated: false)
        #expect(strip.bounds.contains(buttons[last].frame), "the last section is out of view")
        strip.reveal(0, animated: false)
        #expect(strip.contentOffset.x == 0)
    }

    // MARK: - The panel

    /// The keyboard's panel: the post's section first with its counts (the
    /// rail's emotes leading), then the keyboard's sections.
    @Test func thePanelIsTheKeyboardsWithThePostsReactionsFirst() throws {
        let stage = Stage()
        defer { stage.close() }
        stage.open()
        stage.overlay.expand()
        let picker = try #require(stage.overlay.debugPanel)
        let post = Stage.reactions(8)
        #expect(picker.sections.first?.title == "This post")
        #expect(picker.sections.first?.emotes == post.map(\.emote))
        let keyboard = EmoteComposing.sections(catalog: Stage.engine.catalog, recents: [])
        #expect(Array(picker.sections.dropFirst()) == keyboard, "not the keyboard's sections after the post's")
        func cell(_ item: Int) -> ReactionPanelCell? {
            picker.collectionView.cellForItem(at: IndexPath(item: item, section: 0)) as? ReactionPanelCell
        }
        let first = try #require(cell(0))
        #expect(first.slot.countLabel.text == "900" && first.accessibilityValue == "900")
        #expect(first.accessibilityLabel == post[0].emote.name)
        #expect(cell(1)?.accessibilityTraits.contains(.selected) == true, "the viewer's own is not marked")
        let tile = try #require(picker.collectionView.cellForItem(at: IndexPath(item: 0, section: 1)))
        #expect(tile is EmoteTileCell, "the keyboard's sections are not its tiles")
    }

    /// The keyboard keeps its delete key, its magnifier and its bar.
    @Test func theKeyboardsPanelIsUnchanged() {
        let panel = EmotePickerView(engine: Stage.engine)
        panel.reload(recents: [])
        let bar = panel.sectionBarGlass.contentView.subviews.first as? UIStackView
        #expect(bar?.arrangedSubviews.count == panel.sections.count + 2)
        #expect(panel.sectionStrip.superview == nil, "the keyboard's bar scrolls")
        #expect(panel.sections == EmoteComposing.sections(catalog: Stage.engine.catalog, recents: []))
        #expect(panel.inputViewStyle == .keyboard)
    }

    /// A tap in the panel reacts ONCE, as on the rail — the post's emote
    /// counted one more and the viewer's — lands in the recents, then
    /// closes.
    @Test func aTapInThePanelReactsOnceAndCloses() async {
        let stage = Stage()
        defer { stage.close() }
        let overlay = stage.overlay
        var reactions: [ReactionRailItem] = []
        var dismissed = 0
        overlay.onSelect = { reactions.append($0) }
        overlay.onDismiss = { dismissed += 1 }
        stage.open()
        overlay.expand()
        for path in [IndexPath(item: 2, section: 0), IndexPath(item: 2, section: 0), IndexPath(item: 0, section: 1)] {
            overlay.debugPick(at: path)
        }
        let post = Stage.reactions(8)
        #expect(reactions.map(\.emote) == [post[2].emote], "the tap reacted more than once")
        #expect(reactions.first?.count == 821 && reactions.first?.isMine == true)
        #expect(overlay.recents.ids.first == post[2].emote.id, "the pick is not among the recents")
        #expect(await settle { dismissed == 1 }, "the reaction did not close the panel")
        #expect(!overlay.isPresented && !overlay.isExpanded && stage.caption.alpha == 1)
    }

    /// A tap outside the library closes everything; on the library or the
    /// arrow, it is theirs.
    @Test func aTapOutsideClosesEverything() {
        let stage = Stage()
        defer { stage.close() }
        stage.open()
        stage.overlay.expand()
        stage.overlay.debugSettle()
        let card = stage.overlay.debugPanelFrame ?? .zero
        #expect(stage.hit(card.midX, card.minY - 20) === stage.overlay.debugHost)
        #expect(stage.hit(card.midX, card.midY)?.isDescendant(of: stage.overlay.debugPanel ?? UIView()) == true)
        #expect(stage.hit(card.maxX - 30, card.maxY - 30) === stage.overlay.arrow.button)
        stage.overlay.debugTapOutside()
        #expect(!stage.overlay.isPresented, "a tap outside did not close")
    }

    /// The grid scrolls first: a drag on it folds the library only from the
    /// end it goes back from — its top when it opened up, its foot when it
    /// opened down — as a pull past that end does.
    @Test(arguments: Stage.Page.allCases) func theGridScrollsBeforeTheLibraryFolds(_ page: Stage.Page) throws {
        let stage = Stage(page)
        defer { stage.close() }
        stage.open()
        let overlay = stage.overlay
        overlay.expand()
        overlay.debugSettle()
        let picker = try #require(overlay.debugPanel)
        let grid = picker.collectionView
        let down = page == .low
        grid.layoutIfNeeded()
        let top = -grid.adjustedContentInset.top
        let foot = grid.contentSize.height + grid.adjustedContentInset.bottom - grid.bounds.height
        #expect(foot > top + 400, "guard: the grid scrolls")
        let (near, past) = down ? (top, top - 60) : (foot, foot + 60)
        grid.setContentOffset(CGPoint(x: 0, y: (top + foot) / 2), animated: false)
        #expect(!overlay.canDrag(down: down, onCard: true), "the library folds from the middle of its grid")
        #expect(overlay.canDrag(down: down), "outside the grid it does not fold")
        picker.endDragging(velocity: CGPoint(x: 0, y: down ? -3 : 3))
        #expect(overlay.panelShare.target == nil && overlay.isExpanded, "a flick in the middle folded it")
        grid.setContentOffset(CGPoint(x: 0, y: near), animated: false)
        #expect(overlay.canDrag(down: down, onCard: true) && !overlay.canDrag(down: !down, onCard: true))
        grid.setContentOffset(CGPoint(x: 0, y: past), animated: false)
        picker.endDragging(velocity: .zero)
        overlay.debugSettle()
        #expect(!overlay.isExpanded && overlay.isPresented, "the pull past the end did not fold the library")
        #expect(overlay.rail.debugDrawsRow)
    }

    /// Folded from a scrolled grid: what the viewer saw fades over the rail's
    /// row, never an empty card; grown back, the grid is where it was.
    @Test func aScrolledGridFadesIntoTheRailsRow() throws {
        let stage = Stage()
        defer { stage.close() }
        stage.open()
        let overlay = stage.overlay
        overlay.expand()
        overlay.debugSettle()
        let picker = try #require(overlay.debugPanel)
        let grid = picker.collectionView
        grid.setContentOffset(CGPoint(x: 0, y: 400), animated: false)
        grid.layoutIfNeeded()
        let views = picker.subviews.count
        let travel = try #require(overlay.growth?.travel)
        for step in 1...9 {
            overlay.debugDrag(by: travel * CGFloat(step) / 10)
            let still = picker.subviews.first { $0 !== grid && $0.frame == grid.frame }
            #expect((still?.alpha ?? 0) + grid.alpha > 0.99, "\(step): neither the still nor the row")
            let first = try #require(grid.cellForItem(at: IndexPath(item: 0, section: 0)) as? ReactionPanelCell)
            #expect(first.slot.tile.emote != nil, "\(step): an empty square")
        }
        #expect(grid.alpha == 1, "the rail's row is not whole near the rail")
        overlay.debugDrag(by: 0)
        #expect(grid.contentOffset.y == 400 && grid.alpha == 1 && picker.subviews.count == views)
        // Grown back and folded again by the same finger: as the first time.
        overlay.debugDrag(by: travel * 0.6)
        #expect(picker.subviews.count == views + 1, "no still of what the viewer saw")
        #expect(picker.isScrolled(to: .top), "it folds from where it was scrolled")
        overlay.debugDrag(by: 0)
        #expect(grid.contentOffset.y == 400 && grid.alpha == 1 && picker.subviews.count == views)
        overlay.debugEndDrag()
        overlay.debugTapArrow()
        overlay.debugSettle()
        #expect(!overlay.isExpanded && grid.alpha == 1 && picker.subviews.count == views)
    }

    // MARK: - The arrow

    /// One button both ways, read for what it does; VoiceOver reads the rail
    /// or the library, never both.
    @Test func theArrowOpensItAndFoldsItBack() {
        let stage = Stage()
        defer { stage.close() }
        stage.open()
        let overlay = stage.overlay
        let arrow = overlay.arrow.button
        #expect(!overlay.debugArrow.isHidden && overlay.arrow.wearsGlass == false, "guard: at the opening's end")
        #expect(arrow.accessibilityLabel == "All emotes" && arrow.accessibilityTraits.contains(.button))
        overlay.debugTapArrow()
        #expect(overlay.isExpanded && overlay.debugExpansions == 1)
        overlay.debugSettle()
        #expect(arrow.accessibilityLabel == "Back to reactions" && overlay.rail.accessibilityElementsHidden)
        overlay.debugTapArrow()
        overlay.debugSettle()
        #expect(!overlay.isExpanded && overlay.isPresented && !overlay.rail.accessibilityElementsHidden)
        #expect(arrow.accessibilityLabel == "All emotes" && overlay.debugHost.accessibilityViewIsModal)
        overlay.expand()
        overlay.debugSettle()
        #expect(overlay.debugEscape() && !overlay.isPresented, "the escape did not close")
    }

    /// Reduce Motion: nothing travels. The rail cross-fades into the library
    /// where it ends, and the arrow is at one place or the other, never
    /// between, out of sight as it changes.
    @Test func reduceMotionCrossFadesInPlace() throws {
        let stage = Stage(reducesMotion: true)
        defer { stage.close() }
        stage.open()
        let overlay = stage.overlay
        let growth = try #require(overlay.growth)
        let rest = overlay.debugArrow.frame
        for share: CGFloat in [0.2, 0.49, 0.51, 0.8] {
            overlay.debugDrag(by: -growth.travel * share)
            #expect(overlay.debugPanelCurrentFrame == overlay.debugPanelFrame, "the card grew")
            #expect(abs(overlay.rail.alpha - (1 - share)) < 0.001 && overlay.rail.debugDrawsRow)
            #expect(overlay.debugArrow.frame == (share < 0.5 ? rest : growth.arrow(1)), "\(share): the arrow travelled")
            #expect(overlay.debugArrowApex == (share < 0.5 ? 1 : -1))
            if abs(share - 0.5) < 0.02 { #expect(overlay.debugArrow.alpha < 0.05, "it jumped in sight") }
        }
        overlay.debugEndDrag()
        overlay.debugSettle()
        #expect(overlay.rail.alpha == 0 && overlay.debugArrow.alpha == 1)
    }

    /// The rail's opening asks for the panel's first screen of art at once
    /// (a reaction is coming: Telegram's panel opens drawn); what is drawn
    /// already is not asked again, and closing lets the rest go.
    @Test func theRailOpeningWarmsThePanelsFirstScreen() throws {
        let engine = EmoteEngine(diskCache: nil)
        let post = Stage.reactions(8)
        let art = EmoteStripTests.sheetArt(frames: 2, step: 0.1)
        for item in post.prefix(7) {
            engine.insert(art, for: item.emote, pixelSide: EmoteTileView.pixelSide, motion: .loop)
            engine.insert(art, for: item.emote, pixelSide: EmoteTileView.pixelSide, motion: .still)
        }
        let stage = Stage(reducesMotion: true, engine: engine)
        defer { stage.close() }
        let overlay = stage.overlay
        stage.open(post)
        let pending = overlay.panelPrefetch.pendingKeys
        #expect(pending.contains { $0.hasPrefix(post[7].emote.id + "|") }, "the panel's first row is not warmed")
        #expect(!pending.contains { $0.hasPrefix(post[0].emote.id + "|") }, "drawn art asked for again")
        #expect(pending.count > 8, "only the first row warmed")
        overlay.dismiss(animated: false)
        #expect(overlay.panelPrefetch.pendingKeys.isEmpty, "closing kept the warm going")
    }

    /// No panel offered (a host without it): no arrow, and a drag its way does
    /// nothing.
    @Test func withoutThePanelADragOpensNothing() {
        let stage = Stage()
        defer { stage.close() }
        stage.overlay.showsExpandButton = false
        stage.open()
        #expect(stage.overlay.debugArrow.isHidden)
        #expect(!stage.overlay.canDrag(down: false) && stage.overlay.canDrag(down: true))
        stage.overlay.debugDrag(by: -200)
        #expect(!stage.overlay.isExpanded && !stage.overlay.debugIsDragging)
    }

    // MARK: - ❤️, the page's like (#3077)

    /// ❤️ handed to the rail keeps its place in the panel's first row (the
    /// row IS the rail's, #3086), and a ❤️
    /// wherever the panel shows it — that row, or the Noto section — is the
    /// like: told once, as the like, its count one more, no recent kept,
    /// read "Like"; then the close.
    @Test func theHeartKeepsItsPlaceInThePanelAndAnyHeartThereLikes() async throws {
        let stage = Stage()
        defer { stage.close() }
        let overlay = stage.overlay
        var told: [ReactionRailItem] = []
        var dismissed = 0
        overlay.onSelect = { told.append($0) }
        overlay.onDismiss = { dismissed += 1 }
        let heart = try #require(Stage.engine.catalog.emote(id: "noto:2764_fe0f"))
        let like = ReactionRailItem(emote: heart, count: 41, isMine: false, isLike: true)
        stage.open([like] + Array(Stage.reactions(8).prefix(7)))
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

    /// In Dark Mode the platter stands out of what the pressed ♥ stands on:
    /// a page, or a sheet, whose own ground is the page's platter's grey.
    @Test(arguments: [ScreenGround.content, .media, nil]) func thePlatterStandsOutOfItsGround(_ ground: ScreenGround?) {
        let stage = Stage()
        defer { stage.close() }
        stage.window.overrideUserInterfaceStyle = .dark
        if let ground { ScreenGroundRule.current.dress(stage.row, as: ground) }
        stage.row.updateTraitsIfNeeded()
        stage.open()
        stage.overlay.debugHost.updateTraitsIfNeeded()
        let page = ground == nil ? Surface.sheet(.systemBackground) : .systemBackground
        let under = Self.lightness(page.resolvedColor(with: stage.heart.traitCollection))
        let shown = stage.overlay.rail.traitCollection
        let platter = Self.lightness(ReactionRailView.platterFill.resolvedColor(with: shown))
        #expect(platter - under > 0.04, "a platter of \(platter) on \(under)")
    }

    /// A grey's lightness, 0 to 1 (its green, whatever its colour space).
    private static func lightness(_ grey: UIColor) -> CGFloat {
        var green: CGFloat = 0
        return grey.getRed(nil, green: &green, blue: nil, alpha: nil) ? green : .nan
    }
}
