import Testing
import UIKit
@testable import Maps

// The heard face's menu opens downward out of its pill (#2948, the owner
// 2026-12-15): attached under the pill, and the map rising first under a
// pill too low for the menu — by the shortfall, never past the free map's
// top. Numbers from the iPhone 17 Pro Max simulator: a 956 pt window, its
// safe-area bottom at 922, the five-row face menu 291⅓ pt at Large text.

@MainActor
struct MapHeardMenuLiftTests {
    private let bottom: CGFloat = 922
    private let freeTop: CGFloat = 70
    private let margin: CGFloat = 16
    private let menu: CGFloat = 291

    /// A heard media face (~134 × 168) whose top sits at `top`.
    private func face(top: CGFloat) -> CGRect { CGRect(x: 153, y: top, width: 134, height: 168) }

    private func lift(_ face: CGRect, edgeShift: CGFloat = 0) -> CGFloat {
        MapHeardMenuLift.lift(
            face: face, menuHeight: menu, bottom: bottom, freeTop: freeTop, margin: margin, edgeShift: edgeShift
        )
    }

    /// The owner's recording: the pill a bit below the middle. Attached
    /// under the pill the menu fits there: no map move at all.
    @Test func aPillWithRoomForTheMenuLeavesTheMapStill() {
        let face = face(top: 330) // pill 506…538, the menu down to 797
        #expect(lift(face) == 0)
        let room: CGFloat = bottom - face.maxY - MapHeardMenuLift.pillGap - menu
        let justFits = face.offsetBy(dx: 0, dy: room)
        #expect(lift(justFits) == 0)
    }

    /// A pill too low: the map rises by the shortfall exactly, so the
    /// menu's bottom lands on the safe area's.
    @Test func aPillTooLowRisesByTheShortfall() {
        let face = face(top: 560) // pill at 736: the menu would end at 1035
        let rise = lift(face)
        let menuEnd: CGFloat = face.maxY + MapHeardMenuLift.pillGap + menu
        #expect(abs(rise - (menuEnd - bottom)) < 0.001)
        #expect(abs(menuEnd - rise - bottom) < 0.001, "the menu ends on the safe area's bottom")
    }

    /// Never past the free map's top: the face keeps its margin under it
    /// (#2811's edge shift would push it back down).
    @Test func theRiseStopsWhereTheFaceKeepsItsMarginUnderTheTop() {
        let tall = CGRect(x: 100, y: 160, width: 240, height: 640)
        #expect(lift(tall) == tall.minY - freeTop - margin)
        let atTheTop = CGRect(x: 100, y: freeTop + margin, width: 240, height: 700)
        #expect(lift(atTheTop) == 0, "no room left: no move")
    }

    /// A shortfall too small to see moves nothing: UIKit's slide covers
    /// less than the move would show.
    @Test func aTinyShortfallMovesNothing() {
        let top: CGFloat = bottom - menu - MapHeardMenuLift.pillGap - 168 + 3
        let face = face(top: top)
        #expect(lift(face) == 0)
    }

    /// A face #2811 already lifts off the free map's bottom edge comes up
    /// that much less as the map rises: the map rises that much more.
    @Test func theEdgeShiftIsAddedSinceItMeltsAsTheMapRises() {
        let face = face(top: 560)
        let shifted = lift(face, edgeShift: 24), plain = lift(face)
        #expect(abs(shifted - plain - 24) < 0.001)
        #expect(lift(self.face(top: 330), edgeShift: 24) == 0, "a menu that fits ignores it")
    }

    /// The mirror (#2948): a pill above its face opens its menu upward;
    /// short of room under the safe area's top, the map lowers by the
    /// shortfall, never past the free map's bottom.
    @Test func aPillAboveItsFaceShortOfRoomLowersTheMapByTheShortfall() {
        let top: CGFloat = 62, freeBottom: CGFloat = 780
        func lower(_ face: CGRect) -> CGFloat {
            MapHeardMenuLift.lower(face: face, menuHeight: menu, top: top, freeBottom: freeBottom, margin: margin)
        }
        #expect(lower(face(top: 520)) == 0, "the menu from 512 up to 221: it fits")
        let high = face(top: 300) // the menu up to 1: 61 short
        #expect(abs(lower(high) - (top - (high.minY - MapHeardMenuLift.pillGap - menu))) < 0.001)
        let atTheBottom = CGRect(x: 100, y: 200, width: 240, height: freeBottom - margin - 200)
        #expect(lower(atTheBottom) == 0, "no room under the face: no move")
    }

    /// The face menu's height: measured at Large text, 291⅓ pt for a title
    /// and five rows in two groups; taller with the text.
    @Test func theMenusHeightIsTheMeasuredOneAndGrowsWithTheText() {
        let row = { UIAction(title: "Row") { _ in } }
        let menu = UIMenu(title: "Olu · Friend", children: [
            UIMenu(options: .displayInline, children: [row(), row(), row()]),
            UIMenu(options: .displayInline, children: [row(), row()])
        ])
        let large = MapHeardMenuLift.menuHeight(of: menu, size: .large)
        #expect(abs(large - 291.33) < 0.5)
        let sizes: [UIContentSizeCategory] = [
            .large, .extraLarge, .extraExtraLarge, .extraExtraExtraLarge, .accessibilityMedium,
            .accessibilityLarge, .accessibilityExtraLarge, .accessibilityExtraExtraLarge,
            .accessibilityExtraExtraExtraLarge
        ]
        let heights = sizes.map { MapHeardMenuLift.menuHeight(of: menu, size: $0) }
        #expect(heights == heights.sorted(), "never shorter with larger text")
        let shorter = UIMenu(title: "Olu", children: [UIMenu(options: .displayInline, children: [row(), row(), row()])])
        #expect(MapHeardMenuLift.menuHeight(of: shorter, size: .large) < large)
    }

    /// The table holds the menus measured on the simulator at every text
    /// size (title + five rows in two groups; title + three in one).
    @Test func theMetricsGiveTheMeasuredMenus() {
        let measured: [(UIContentSizeCategory, CGFloat, CGFloat)] = [
            (.extraSmall, 255.33, 163), (.small, 267, 170), (.medium, 277, 176), (.large, 291.33, 186.33),
            (.extraLarge, 318.33, 204.67), (.extraExtraLarge, 367, 245.33), (.extraExtraExtraLarge, 433.67, 299.33),
            (.accessibilityMedium, 441.67, 307.33), (.accessibilityLarge, 447.67, 313.33),
            (.accessibilityExtraLarge, 458.33, 324), (.accessibilityExtraExtraLarge, 467.67, 333.33),
            (.accessibilityExtraExtraExtraLarge, 477, 342.67)
        ]
        for (size, five, three) in measured {
            let metrics = MapHeardMenuLift.metrics(for: size)
            #expect(abs(MapHeardMenuLift.menuHeight(rows: 5, groups: 2, metrics: metrics) - five) < 0.5, "\(size)")
            #expect(abs(MapHeardMenuLift.menuHeight(rows: 3, groups: 1, metrics: metrics) - three) < 0.5, "\(size)")
        }
    }
}
