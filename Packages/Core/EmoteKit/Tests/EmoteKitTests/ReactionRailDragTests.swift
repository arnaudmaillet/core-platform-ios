import Testing
import UIKit
@testable import EmoteKit

/// The rail over the ♥'s row and the finger on it (#3215), over a window: the
/// page stays as it is but for the caption the rail covers; a drag runs along
/// one line, both ways, whichever way the library opens; the long press's
/// finger picks nothing; and the rail's tap, as a finger's reaches it (#3088's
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

    /// The rail right over the ♥'s row, which stays as it is, its ♥ and its
    /// alpha included; what it covers gives way and comes back with the alpha
    /// it had; nothing else of the page touched.
    @Test(arguments: Stage.Page.allCases) func theRailStandsOverTheRowAndThePageStays(_ page: Stage.Page) async {
        let stage = Stage(page)
        defer { stage.close() }
        stage.caption.alpha = 0.8
        stage.row.alpha = 0.9
        stage.open()
        let rail = stage.overlay.rail
        #expect(rail.frame.minX == 16 && rail.frame.maxX == 424 && rail.alpha == 1)
        #expect(abs(stage.row.frame.minY - rail.frame.maxY - RailPlacement.gap) < 0.01, "the rail is not over the row")
        #expect(abs(stage.row.alpha - 0.9) < 0.001 && stage.glyphShown == 1, "the ♥'s row gave way")
        #expect(stage.overlay.debugCarried.isHidden, "a second ♥ over the page")
        #expect(stage.caption.alpha == 0, "the caption shows round the rail")
        #expect(stage.field.alpha == 1 && stage.window.alpha == 1 && stage.overlay.debugHost.backgroundColor == nil)
        #expect(!stage.overlay.debugHost.subviews.contains { $0 is UIVisualEffectView }, "a blur over the page")
        stage.overlay.debugTapOutside()
        #expect(await settle { stage.overlay.debugHost.superview == nil }, "the close never ended")
        #expect(abs(stage.caption.alpha - 0.8) < 0.001, "the caption did not come back as it was")
    }

    /// Opened again over a close cut short, the page still comes back whole.
    @Test func aCloseCutShortByAnOpeningLeavesThePageWhole() {
        let stage = Stage()
        defer { stage.close() }
        stage.open()
        stage.overlay.dismiss()
        stage.open()
        #expect(stage.caption.alpha == 0)
        stage.overlay.dismiss(animated: false)
        #expect(stage.caption.alpha == 1)
    }

    /// A tap on the page's ♥ while the rail or the library is up is a tap
    /// outside: it only closes.
    @Test func aTapOnThePagesHeartIsTheOverlays() {
        let stage = Stage()
        defer { stage.close() }
        let heart = stage.heart.convert(stage.heart.bounds, to: nil)
        #expect(stage.hit(heart.midX, heart.midY) === stage.heart, "guard: the ♥ is reachable")
        stage.open()
        #expect(stage.hit(heart.midX, heart.midY) === stage.overlay.debugHost)
    }

    /// A tap on the page's field while the rail is up is the overlay's: it
    /// closes, and the field hears nothing.
    @Test func theFieldUnderTheOverlayTakesNoTouch() {
        let stage = Stage()
        defer { stage.close() }
        #expect(stage.hit(100, 890) === stage.field, "guard: the field is reachable")
        stage.open()
        #expect(stage.hit(100, 890) === stage.overlay.debugHost)
        stage.overlay.expand()
        stage.overlay.debugSettle()
        #expect(stage.hit(100, 890) === stage.overlay.debugHost)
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
            let finger = HeldFinger(y: stage.overlay.rail.frame.midY)
            stage.overlay.follow(finger)
            finger.y += wobble
            stage.overlay.fingerChanged(finger)
            #expect(!stage.overlay.debugIsDragging && !stage.overlay.isExpanded, "\(wobble) pt is read as a drag")
            finger.isDown = false
            stage.overlay.fingerChanged(finger)
            stage.overlay.debugSettle()
            #expect(picked == 0 && stage.overlay.isPresented && !stage.overlay.isExpanded, "\(page), \(wobble) pt")
            #expect(stage.overlay.debugPresence == 1 && !stage.overlay.debugIsDragging)
        }
    }

    /// Carrying on toward the library it opens it in step; the other way it
    /// takes the rail home.
    @Test(arguments: Stage.Page.allCases) func carryingOnItDrivesTheLine(_ page: Stage.Page) throws {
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
        finger.y = 500 - 60 * page.opening
        stage.overlay.fingerChanged(finger)
        #expect(stage.overlay.panelShare.value == 0 && stage.overlay.debugPresence < 1, "it did not go home")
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
        let rest = overlay.rail.frame
        let arrowRest = overlay.debugArrow.frame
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
        #expect(Self.same(overlay.debugArrow.frame, arrowRest) && overlay.debugArrowApex == -page.opening)
    }

    /// Away from the library, the rail goes home with the finger, sliding its
    /// way; short of halfway it comes back, past it, it closes.
    @Test(arguments: Stage.Page.allCases) func awayFromTheLibraryItGoesHome(_ page: Stage.Page) async {
        let stage = Stage(page)
        defer { stage.close() }
        var dismissed = 0
        stage.overlay.onDismiss = { dismissed += 1 }
        stage.open()
        let overlay = stage.overlay
        let rest = overlay.rail.frame
        let home = stage.window.bounds.height * ReactionDrag.postShare
        overlay.debugDrag(by: -home / 4 * page.opening)
        #expect(abs(overlay.debugPresence - 0.75) < 0.001 && !overlay.isExpanded)
        #expect((overlay.rail.frame.minY - rest.minY) * page.opening < 0, "the rail did not go the finger's way")
        overlay.debugDrag(by: 0)
        #expect(overlay.debugPresence == 1 && Self.same(overlay.rail.frame, rest) && overlay.rail.alpha == 1)
        overlay.debugDrag(by: -home * 0.3 * page.opening)
        overlay.debugEndDrag()
        #expect(await settle { overlay.debugPresence == 1 }, "it did not come back")
        #expect(overlay.isPresented && Self.same(overlay.rail.frame, rest))
        overlay.debugDrag(by: -home * 0.6 * page.opening)
        overlay.debugEndDrag()
        #expect(!overlay.isPresented, "past halfway it did not go home")
        #expect(await settle { dismissed == 1 }, "the way home never ended")
        #expect(stage.caption.alpha == 1)
    }

    /// A drag that took the rail away and brought it back leaves nothing of its
    /// slide: closed by a tap after it, the rail, or the library that same drag
    /// went on to, leaves from where it stands.
    @Test(arguments: Stage.Page.allCases, [false, true])
    func afterADragAwayAndBackTheCloseSlidesNothing(_ page: Stage.Page, _ onToTheLibrary: Bool) throws {
        let stage = Stage(page)
        defer { stage.close() }
        var now = CACurrentMediaTime()
        stage.overlay.debugHoldClock { now }
        stage.open()
        let overlay = stage.overlay
        let rest = overlay.rail.frame
        overlay.debugDrag(by: -60 * page.opening)
        #expect(!Self.same(overlay.rail.frame, rest), "guard: the rail follows the finger")
        overlay.debugDrag(by: onToTheLibrary ? (overlay.growth?.travel ?? 0) * page.opening : 0)
        overlay.debugEndDrag()
        overlay.debugSettle()
        #expect(overlay.isExpanded == onToTheLibrary && overlay.debugPresence == 1, "guard: at rest")
        overlay.debugTapOutside()
        var leaving = 0
        for _ in 0..<60 where overlay.debugHost.superview != nil {
            now += 1 / 120
            overlay.debugTick()
            guard overlay.debugPresence > 0, overlay.debugPresence < 1 else { continue }
            leaving += 1
            #expect(Self.same(overlay.rail.frame, rest), "it slid to \(overlay.rail.frame.minY - rest.minY)")
        }
        #expect(leaving > 2, "guard: seen on its way home")
    }

    /// A flick finishes it from anywhere, and the next drag catches the way
    /// home without a jump.
    @Test func theNextDragCatchesTheWayHome() {
        let stage = Stage()
        defer { stage.close() }
        var dismissed = 0
        stage.overlay.onDismiss = { dismissed += 1 }
        stage.open()
        let overlay = stage.overlay
        var now = CACurrentMediaTime()
        overlay.debugHoldClock { now }
        overlay.debugDrag(by: 30)
        overlay.debugEndDrag(velocity: 1_200)
        #expect(!overlay.isPresented, "a flick did not go home")
        now += 0.03
        overlay.debugTick()
        let caught = overlay.debugPresence
        let frame = overlay.rail.frame
        #expect(caught > 0 && caught < 0.9, "guard: on its way home, \(caught)")
        overlay.debugDrag(by: 0.01)
        #expect(overlay.isPresented, "the drag did not catch the way home")
        #expect(abs(overlay.debugPresence - caught) < 0.001 && Self.same(overlay.rail.frame, frame, within: 0.1))
        overlay.debugDrag(by: -300)
        overlay.debugEndDrag(velocity: 0)
        overlay.debugSettle()
        #expect(overlay.isPresented && overlay.debugPresence == 1 && dismissed == 0)
    }

    /// From the library, one drag folds it into the rail and then takes the
    /// rail home.
    @Test(arguments: Stage.Page.allCases) func fromTheLibraryOneDragGoesThroughTheRailAndHome(_ page: Stage.Page) {
        let stage = Stage(page)
        defer { stage.close() }
        stage.open()
        let overlay = stage.overlay
        overlay.expand()
        overlay.debugSettle()
        overlay.debugDrag(by: -40 * page.opening)
        #expect(overlay.isExpanded && overlay.debugPresence == 1 && overlay.panelShare.value < 1)
        overlay.debugDrag(by: -(overlay.growth?.travel ?? 0) * page.opening - 80 * page.opening)
        #expect(overlay.panelShare.value == 0 && overlay.debugPresence < 1, "past the rail it did not go on home")
        overlay.debugEndDrag(velocity: -900 * page.opening)
        #expect(!overlay.isPresented)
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
        for y in [rail.frame.minY + 1, rail.frame.midY, rail.frame.maxY - 1] {
            #expect(stage.hit(rail.frame.minX + column.minX + 2, y) === overlay.arrow.button)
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
