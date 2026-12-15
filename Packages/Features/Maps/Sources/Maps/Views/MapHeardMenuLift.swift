import UIKit

/// The heard face's menu opens downward out of its pill (#2948, the owner
/// 2026-12-15: "force it to open downward, even if the annotation has to
/// move up — opened upward it hides the whole post").
///
/// The pill attaches its menu under itself (`MapHeardPillView.MenuSurface`),
/// so UIKit opens it downward, its top on the pill's. Where the room under
/// the pill is short of the menu, UIKit slides the whole menu up to the
/// window's safe-area bottom — over the pill, then over the face. So a pill
/// that low first rises with its face: the map glides up by the shortfall in
/// one calm pan (`MapboxCanvas.riseForMenu`), then the menu opens. Never
/// past the free map's top: the face keeps its margin there (#2811's edge
/// shift would push it back down), and a lift too small to see is none.
/// When the menu closes the map stays: a second move the viewer never asked
/// for would undo the one they just watched (#2923: the camera moves only
/// for you).
///
/// Pure: the screen gives the frames, in one space.
enum MapHeardMenuLift {
    /// The pill's gap under its face (`MapsViewController.pillFrame`).
    static let pillGap: CGFloat = 8
    /// A lift smaller than this is none: the menu's slide covers less.
    static let least: CGFloat = 4

    /// How far the map rises so a menu `menuHeight` tall, opening down from
    /// the top of the pill under `face`, ends above `bottom` (the window's
    /// safe-area bottom). The pill stands under the face once the map has
    /// risen (`pillFrame` puts it above only near the row). `edgeShift`: how
    /// far #2811 already lifts the face off the free map's bottom edge — the
    /// map rises that much more, since the shift melts as it goes. Capped so
    /// the face's top stays `margin` under `freeTop`. Zero when the menu fits.
    static func lift(
        face: CGRect, menuHeight: CGFloat, bottom: CGFloat, freeTop: CGFloat, margin: CGFloat,
        edgeShift: CGFloat = 0
    ) -> CGFloat {
        let shortfall = face.maxY + pillGap + menuHeight - bottom
        guard shortfall >= least else { return 0 }
        let room = max(0, face.minY - freeTop - margin)
        let lift = min(shortfall, room)
        guard lift >= least else { return 0 }
        return lift + max(0, edgeShift)
    }

    // MARK: - The menu's height

    /// The system menu's metrics at one text size: its padding and title
    /// together, a row, the gap between two inline groups.
    struct Metrics: Equatable {
        let head: CGFloat
        let row: CGFloat
        let gap: CGFloat
    }

    /// The system menu's height for `rows` actions in `groups` inline
    /// groups, under a title: UIKit says it nowhere before it is shown, so
    /// it is the one measured (`metrics(for:)`).
    static func menuHeight(rows: Int, groups: Int, metrics: Metrics) -> CGFloat {
        metrics.head + CGFloat(rows) * metrics.row + CGFloat(max(groups - 1, 0)) * metrics.gap
    }

    /// The face menu's height for its rows and groups, at the viewer's text
    /// size.
    static func menuHeight(of menu: UIMenu, size: UIContentSizeCategory) -> CGFloat {
        let groups = menu.children.compactMap { $0 as? UIMenu }
        let rows = groups.isEmpty ? menu.children.count : groups.reduce(0) { $0 + $1.children.count }
        return menuHeight(rows: rows, groups: max(groups.count, 1), metrics: metrics(for: size))
    }

    /// ⚠️ MEASURED, NOT DERIVED (iOS 27 simulator, 2026-12-15): the system
    /// menu's frame with a title and five rows in two groups, five in one,
    /// three in one, at each of the twelve text sizes. The gap is 21 pt at
    /// every size; the rows do not follow `UIFontMetrics` (+18 % of text at
    /// XXL gives +20 % of row; the rows stop at 56⅔ pt from XXXL, the title
    /// keeps growing). An untitled menu (an author not known yet) is shorter
    /// by its title: the rise is then a little more than needed. A size
    /// measured wrong only makes UIKit slide the menu by the error.
    static func metrics(for size: UIContentSizeCategory) -> Metrics {
        let (head, row): (CGFloat, CGFloat) = switch size {
        case .extraSmall: (56, 35.67)
        case .small: (56, 38)
        case .medium: (56, 40)
        case .extraLarge: (65.67, 46.33)
        case .extraExtraLarge: (94.33, 50.33)
        case .extraExtraExtraLarge: (129.33, 56.67)
        case .accessibilityMedium: (137.33, 56.67)
        case .accessibilityLarge: (143.33, 56.67)
        case .accessibilityExtraLarge: (154, 56.67)
        case .accessibilityExtraExtraLarge: (163.33, 56.67)
        case .accessibilityExtraExtraExtraLarge: (172.67, 56.67)
        default: (60.33, 42) // .large, the default
        }
        return Metrics(head: head, row: row, gap: 21)
    }
}
