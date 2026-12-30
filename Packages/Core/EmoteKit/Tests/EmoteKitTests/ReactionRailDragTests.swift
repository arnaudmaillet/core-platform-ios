import Testing
import UIKit
@testable import EmoteKit

/// The rail over the ♥'s row and the finger on it (#3215), over a window: the
/// page stays as it is but for the caption the rail covers and the ♥ the bubble takes
/// in; a drag moves the bubble's edge both ways, whichever way the library opens, and
/// closes it past the rail (#3216); the long press's finger picks nothing; and the
/// rail's tap, as a finger's reaches it (#3088's
/// bug: the slots answered an event UIKit never sends a plain control).
@MainActor
@Suite(.serialized, .sharesMainThread)
struct ReactionRailDragTests {
    typealias Stage = ReactionOverlayStage

    private static func same(_ one: CGRect?, _ other: CGRect?, within tolerance: CGFloat = 0.01) -> Bool {
        guard let one, let other else { return false }
        return abs(one.minX - other.minX) < tolerance && abs(one.minY - other.minY) < tolerance
            && abs(one.width - other.width) < tolerance && abs(one.height - other.height) < tolerance
    }

    // MARK: - Over the row

    /// The rail right over the ♥'s row, which stays as it is but for its ♥, in the
    /// bubble meanwhile; what it covers gives way and comes back with the alpha
    /// it had; nothing else of the page touched.
    @Test(arguments: Stage.Page.allCases) func theRailStandsOverTheRowAndThePageStays(_ page: Stage.Page) async {
        let stage = Stage(page)
        defer { stage.close() }
        stage.caption.alpha = 0.8
        stage.row.alpha = 0.9
        stage.open()
        let rail = stage.railFrame
        #expect(abs(rail.minX - 16) < 0.01 && abs(rail.maxX - 424) < 0.01)
        #expect(abs(stage.row.frame.minY - rail.maxY - RailPlacement.gap) < 0.01, "the rail is not over the row")
        #expect(abs(stage.row.alpha - 0.9) < 0.001, "the ♥'s row gave way")
        #expect(stage.glyphShown == 0, "a second ♥ on the page")
        #expect(stage.caption.alpha == 0, "the caption shows round the rail")
        #expect(stage.field.alpha == 1 && stage.window.alpha == 1 && stage.overlay.debugHost.backgroundColor == nil)
        stage.overlay.debugTapOutside()
        #expect(await settle { stage.overlay.debugHost.superview == nil }, "the close never ended")
        #expect(abs(stage.caption.alpha - 0.8) < 0.001, "the caption did not come back as it was")
        #expect(await settle { stage.glyphShown == 1 }, "the ♥ did not come back")
    }

    /// A tap on the page's ♥, on its field, anywhere off the bubble, is one outside,
    /// from the opening's first frame, the library's edges once it is up; it wins
    /// over the page's own taps, and the page has them back with the close.
    @Test func aTapOffTheBubbleIsTheOverlays() throws {
        let stage = Stage()
        defer { stage.close() }
        let overlay = stage.overlay
        let heart = stage.frame(of: stage.heart), field = stage.frame(of: stage.field)
        #expect(!overlay.debugIsOutside(CGPoint(x: heart.midX, y: heart.midY)) && overlay.debugOutsideTap == nil)
        stage.open(settled: false)
        let tap = try #require(overlay.debugOutsideTap, "a tap as it opens reaches the page")
        #expect(tap.view === stage.window)
        for place in [heart, field] {
            #expect(overlay.debugIsOutside(CGPoint(x: place.midX, y: place.midY)))
        }
        let rail = stage.railFrame
        #expect(!overlay.debugIsOutside(CGPoint(x: rail.midX, y: rail.midY)))
        #expect(tap.delegate?.gestureRecognizer?(tap, shouldBeRequiredToFailBy: UITapGestureRecognizer()) == true)
        #expect(tap.delegate?.gestureRecognizer?(tap, shouldBeRequiredToFailBy: UIPanGestureRecognizer()) == false)
        let over = CGPoint(x: rail.midX, y: rail.minY - 60)
        #expect(overlay.debugIsOutside(over))
        overlay.expand()
        overlay.debugSettle()
        #expect(!overlay.debugIsOutside(over), "a tap on the library closes it")
        overlay.dismiss()
        #expect(overlay.debugOutsideTap == nil, "the page has no taps left")
    }

    // MARK: - The long press's own finger

    /// Lifted where it rests, or after less than the slop, it picks and opens
    /// nothing.
    @Test(arguments: [CGFloat(0), 3, 5.9, -5.9]) func liftedWithoutMovingItPicksNothing(_ wobble: CGFloat) {
        for page in Stage.Page.allCases {
            let stage = Stage(page)
            defer { stage.close() }
            var picked = 0
            stage.overlay.onSelect = { _ in picked += 1 }
            stage.open()
            let finger = HeldFinger(y: stage.railFrame.midY)
            stage.overlay.follow(finger)
            finger.y += wobble
            stage.overlay.fingerChanged(finger)
            #expect(stage.overlay.drag == nil && !stage.overlay.isExpanded, "\(wobble) pt is read as a drag")
            finger.isDown = false
            stage.overlay.fingerChanged(finger)
            stage.overlay.debugSettle()
            #expect(picked == 0 && stage.overlay.isPresented && !stage.overlay.isExpanded, "\(page), \(wobble) pt")
            #expect(stage.overlay.debugPresence == 1 && stage.overlay.drag == nil)
        }
    }

    /// Carrying on toward the library it opens it in step, and back into the rail.
    @Test(arguments: Stage.Page.allCases) func carryingOnItDrivesTheLibrary(_ page: Stage.Page) throws {
        let stage = Stage(page)
        defer { stage.close() }
        stage.open()
        let finger = HeldFinger(y: 500)
        stage.overlay.follow(finger)
        finger.y += 40 * page.opening
        stage.overlay.fingerChanged(finger)
        let travel = try #require(stage.overlay.growth?.travel)
        #expect(stage.overlay.isExpanded)
        #expect(abs(stage.overlay.panelShare.value - 40 / travel) < 0.001, "not in step with the finger")
        finger.y = 500 - 20 * page.opening
        stage.overlay.fingerChanged(finger)
        #expect(stage.overlay.grown == 0 && stage.overlay.isPresented, "it did not come back")
        finger.y = 500 + 200 * page.opening
        stage.overlay.fingerChanged(finger)
        finger.isDown = false
        stage.overlay.fingerChanged(finger)
        stage.overlay.debugSettle()
        #expect(stage.overlay.isExpanded && stage.overlay.panelShare.value == 1)
    }

    /// Moving while the rail is still opening, the finger has the library at
    /// once and the rail goes on opening.
    @Test func draggingAsTheRailOpensDoesNotHoldTheOpening() {
        let stage = Stage()
        defer { stage.close() }
        var now = CACurrentMediaTime()
        stage.overlay.debugHoldClock { now }
        stage.open(settled: false)
        now += 0.03
        stage.overlay.debugTick()
        let opening = stage.overlay.debugPresence
        #expect(opening > 0 && opening < 1, "guard: mid-opening")
        stage.overlay.debugDrag(by: -60)
        #expect(stage.overlay.panelShare.value > 0)
        now += 0.05
        stage.overlay.debugTick()
        #expect(stage.overlay.debugPresence > opening, "the drag stopped the opening")
    }

    // MARK: - In step, both ways

    /// The card's growing edge under the finger, the other still, the arrow
    /// folding with it; turned round halfway, everything goes back the way it
    /// came.
    @Test(arguments: Stage.Page.allCases) func theLibraryFollowsTheFingerBothWays(_ page: Stage.Page) throws {
        let stage = Stage(page)
        defer { stage.close() }
        stage.open()
        let overlay = stage.overlay
        #expect(overlay.debugPlacement?.direction == (page == .low ? .up : .down))
        let rest = stage.railFrame
        let arrowRest = stage.arrowFrame
        #expect(overlay.debugArrowApex == -page.opening, "the arrow does not point where the library opens")
        let travel = try #require(overlay.growth?.travel)
        var apexes: [CGFloat] = []
        for step in Array(1...10) + Array((1...9).reversed()) {
            let moved = travel * CGFloat(step) / 10
            overlay.debugDrag(by: moved * page.opening)
            let card = try #require(overlay.debugPanelCurrentFrame)
            #expect(abs(card.height - rest.height - moved) < 0.01, "the edge left the finger")
            let still = page == .low ? card.maxY - rest.maxY : card.minY - rest.minY
            #expect(abs(still) < 0.01, "the other edge moved")
            apexes.append(overlay.debugArrowApex * page.opening)
        }
        let out = apexes.prefix(10)
        #expect(zip(out, out.dropFirst()).allSatisfy { $0 < $1 } && abs(out[4]) < 0.001 && out[9] == 1)
        for step in 0..<9 { #expect(abs(apexes[18 - step] - apexes[step]) < 0.001, "it came back another way") }
        overlay.debugEndDrag(velocity: -900 * page.opening)
        overlay.debugSettle()
        #expect(!overlay.isExpanded && overlay.rail.debugDrawsRow)
        #expect(Self.same(stage.arrowFrame, arrowRest) && overlay.debugArrowApex == -page.opening)
    }

    /// Away from the library the rail stays where it is under the finger, and 32 pt
    /// on it closes, the finger still down; what is left of the drag moves nothing.
    @Test(arguments: Stage.Page.allCases) func pastTheRailItClosesByItself(_ page: Stage.Page) async {
        let stage = Stage(page)
        defer { stage.close() }
        var dismissed = 0
        stage.overlay.onDismiss = { dismissed += 1 }
        stage.open()
        let overlay = stage.overlay
        let rest = stage.railFrame
        overlay.debugDrag(by: -31 * page.opening)
        #expect(overlay.isPresented && !overlay.isExpanded && Self.same(stage.railFrame, rest))
        overlay.debugEndDrag(velocity: -900 * page.opening)
        #expect(overlay.isPresented, "a flick on the rail closed it")
        overlay.debugDrag(by: -33 * page.opening)
        #expect(!overlay.isPresented && overlay.drag == nil)
        overlay.debugDrag(by: -200 * page.opening)
        overlay.debugEndDrag()
        #expect(await settle { dismissed == 1 }, "the way home never ended")
        // The page's own ♥ takes its picture's place once that is home, a little later.
        #expect(await settle { stage.glyphShown == 1 }, "the ♥ never came back")
        #expect(stage.caption.alpha == 1)
    }

    /// From the library, one drag folds it into the rail, and further on closes the
    /// rail.
    @Test(arguments: Stage.Page.allCases)
    func fromTheLibraryOneDragGoesThroughTheRailAndHome(_ page: Stage.Page) throws {
        let stage = Stage(page)
        defer { stage.close() }
        stage.open()
        let overlay = stage.overlay
        let rest = stage.railFrame
        overlay.expand()
        overlay.debugSettle()
        let travel = try #require(overlay.growth?.travel)
        overlay.debugDrag(by: -40 * page.opening)
        #expect(overlay.isExpanded && abs(overlay.grown - (1 - 40 / travel)) < 0.001)
        overlay.debugDrag(by: -(travel + 20) * page.opening)
        #expect(overlay.isPresented && overlay.grown == 0 && Self.same(overlay.debugPanelCurrentFrame, rest))
        overlay.debugDrag(by: -(travel + 33) * page.opening)
        #expect(!overlay.isPresented && !overlay.isExpanded && Self.same(stage.railFrame, rest), "not from the rail")
    }

    /// Every way back into the rail gives it its margin back (#3088, the
    /// owner on the device: after the panel closed, ❤️ stood at the grid's
    /// 2 pt, the row scrolled one margin too far) — even with the panel's row
    /// pulled back from its negative offset on the way, as UIKit may.
    @Test func everyWayBackIntoTheRailRestoresItsMargin() throws {
        let stage = Stage()
        defer { stage.close() }
        stage.open(Stage.reactions(14))
        let overlay = stage.overlay
        let rail = overlay.rail
        let rest = rail.debugEmoteFrame(0)
        func atRest(_ path: String) {
            overlay.debugSettle()
            #expect(!overlay.isExpanded && rail.debugDrawsRow, "\(path): the library did not close")
            #expect(abs(rail.rowOffset) < 0.01, "\(path): the row came back scrolled \(rail.rowOffset)")
            #expect(abs(rail.debugEmoteFrame(0).midX - rest.midX) < 0.01, "\(path): ❤️ left its start")
        }
        func grown() throws -> EmotePickerView {
            overlay.expand()
            overlay.debugSettle()
            return try #require(overlay.debugPanel)
        }
        for velocity: CGFloat in [0, 900] {
            let picker = try grown()
            overlay.debugDrag(by: velocity == 0 ? 200 : 20)
            picker.setLeadingRowOffset(max(0, picker.shownLeadingRowOffset ?? 0))
            overlay.debugEndDrag(velocity: velocity)
            atRest("the drag at \(velocity)")
        }
        _ = try grown()
        overlay.debugTapArrow()
        atRest("the arrow")
        rail.debugScrollRow(to: 2 * rail.layout.pitch)
        _ = try grown()
        overlay.debugTapArrow()
        overlay.debugSettle()
        #expect(abs(rail.rowOffset - 2 * rail.layout.pitch) < 0.5, "the row's scroll was lost")
    }

    // MARK: - The rail's tap (#3088's bug)

    /// A finger on a rail emote lands on its slot, not on the arrow, and the slot answers the event UIKit sends a plain control
    /// at the finger's lift, `.touchUpInside`: the emote given, and on the
    /// next opening taken back.
    @Test func aFingersTapOnARailEmoteGivesItAndASecondTakesItBack() async throws {
        let stage = Stage()
        defer { stage.close() }
        let overlay = stage.overlay
        overlay.togglesReactions = true
        var told: [ReactionRailItem] = []
        overlay.onSelect = { told.append($0) }
        var items = Stage.reactions(12)
        stage.open(items)
        let rail = overlay.rail
        for index in [0, 3, rail.layout.visibleEmoteSlots - 1] {
            let centre = stage.railEmotes[index]
            let hit = stage.hit(centre.midX, centre.midY)
            #expect(hit === rail.debugSlot(index), "emote \(index): the finger lands on \(String(describing: hit))")
        }
        // The arrow's whole column is the arrow's.
        let column = rail.layout.expandColumn
        let frame = stage.railFrame
        for y in [frame.minY + 1, frame.midY, frame.maxY - 1] {
            #expect(stage.hit(frame.minX + column.minX + 2, y) === overlay.arrow.button)
        }
        let slot = try #require(rail.debugSlot(3) as? UIControl)
        var events: UIControl.Event = []
        slot.enumerateEventHandlers { _, _, event, _ in events.insert(event) }
        #expect(events.contains(.touchUpInside), "the slot does not answer a finger's lift")
        slot.sendActions(for: .touchUpInside)
        #expect(told == [items[3].toggled()], "the tap did not give the emote")
        #expect(await settle { overlay.debugHost.superview == nil }, "the reaction did not close the rail")
        items[3] = items[3].toggled()
        stage.open(items)
        let again = try #require(overlay.rail.debugSlot(3) as? UIControl)
        again.sendActions(for: .touchUpInside)
        #expect(told.last == items[3].toggled() && told.last?.isMine == false, "a second tap did not take it back")
    }
}
