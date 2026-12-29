import CoreGraphics

/// Where a rail opened from a pressed control stands, the panel it grows
/// into, with the way it grows, and where the control goes meanwhile
/// (#3215). One rule for every page, pure, so the tests read it without a
/// window.
///
/// ```
///   the panel fits over the row          it does not
///   ┌ room ──────────────────┐           ┌ room ──────────────────┐
///   │                        │           │ ╭ the rail ──────────╮ │
///   │   the panel: its foot  │           │ ╰────────────────────╯ │
///   │   stays, it grows up   │           │ … the row …      ♡ 493 │
///   │ ╭ the rail ──────────╮ │           │   the panel: its top   │
///   │ ╰────────────────────╯ │           │   stays, it grows down │
///   │ … the row …  ♡ 493 …   │           │               ( ♡ 493 )│ ← the control,
///   └────────────────────────┘           └────────────────────────┘   under its foot
/// ```
///
/// - **The rail** stands right over the control's row, never on it: the row,
///   the control included, stays as it is. Only a row too near the top of the
///   room has it right under instead.
/// - **The direction** is settled here, before anything moves: up when the
///   panel fits over the row, else down when it fits with the control under its
///   foot, else the larger side, the panel cut to it.
/// - **The edge that does not grow does not move**: the panel's foot is the
///   rail's when it grows up, its top the rail's when it grows down.
/// - **The control** — its symbol and count, as one piece — leaves its row only
///   for a panel that grows down over it (`carried`), and ends on the panel's
///   trailing edge.
public struct RailPlacement: Equatable, Sendable {
    /// The way the panel grows out of the rail.
    public enum Direction: Equatable, Sendable {
        case up, down

        /// The sign of a finger's travel (down positive) that opens it.
        public var sign: CGFloat { self == .down ? 1 : -1 }
    }

    /// The control's way under a panel that grows down: from its row, `home`,
    /// to right under the panel's foot, on its trailing edge, `end`.
    public struct Carried: Equatable, Sendable {
        public let home: CGRect
        public let end: CGRect
        /// Right to left: the trailing edge is the left one.
        let isMirrored: Bool

        /// Where it stands `share` of the panel's way: as far as the foot has
        /// gone.
        public func frame(_ share: CGFloat) -> CGRect { ReactionPresence.mix(home, end, share) }

        /// The same way at another width, its count having changed: it grows
        /// from its symbol in its row, from the panel's edge under it.
        func sized(_ width: CGFloat) -> Carried {
            var home = home, end = end
            if isMirrored { home.origin.x = home.maxX - width } else { end.origin.x = end.maxX - width }
            home.size.width = width
            end.size.width = width
            return Carried(home: home, end: end, isMirrored: isMirrored)
        }
    }

    /// From the rail to the row, and from the panel's foot to the control.
    public static let gap: CGFloat = 8

    public let rail: CGRect
    public let panel: CGRect
    public let direction: Direction
    public private(set) var carried: Carried?

    /// - Parameters:
    ///   - carried: the control in its row, its container included, for a
    ///     panel that takes it along; nil when the page hands none.
    ///   - isMirrored: right to left.
    ///   - row: the row it stands in, left free.
    ///   - railSize: the rail's own size, its text's size included.
    ///   - panelHeight: the panel's, before the room caps it.
    ///   - room: the free room, margins taken; the rail is centred across it.
    public init(
        carried home: CGRect?, isMirrored: Bool = false, row: CGRect, railSize: CGSize, panelHeight: CGFloat,
        room: CGRect
    ) {
        let over = row.minY - Self.gap - railSize.height
        let isOver = over >= room.minY
        // The room's floor has the last word.
        let top = min(isOver ? over : max(room.minY, row.maxY + Self.gap), room.maxY - railSize.height)
        let rail = CGRect(
            x: room.midX - railSize.width / 2, y: top, width: railSize.width, height: railSize.height
        )
        self.rail = rail

        let above = isOver ? rail.maxY - room.minY : 0
        let below = room.maxY - rail.minY - (home.map { Self.gap + $0.height } ?? 0)
        direction = panelHeight <= above || (panelHeight > below && above >= below) ? .up : .down
        let height = max(railSize.height, min(panelHeight, direction == .up ? above : below))
        let panel = CGRect(
            x: rail.minX, y: direction == .up ? rail.maxY - height : rail.minY, width: rail.width, height: height
        )
        self.panel = panel

        guard direction == .down, let home else { return }
        let end = CGRect(
            x: isMirrored ? panel.minX : panel.maxX - home.width, y: panel.maxY + Self.gap,
            width: home.width, height: home.height
        )
        carried = Carried(home: home, end: end, isMirrored: isMirrored)
    }

    /// The carried control is `width` wide now.
    mutating func carry(width: CGFloat) { carried = carried?.sized(width) }
}
