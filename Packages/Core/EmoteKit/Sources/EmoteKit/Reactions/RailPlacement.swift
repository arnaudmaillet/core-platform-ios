import CoreGraphics

/// Where a rail opened from a pressed control stands, and the panel it grows
/// into, with the way it grows (#3215). One rule for every page, pure, so the
/// tests read it without a window.
///
/// ```
///   the panel fits over the row          it does not
///   ┌ room ──────────────────┐           ┌ room ──────────────────┐
///   │                        │           │ ╭ the rail ──────────╮ │
///   │   the panel: its foot  │           │ ╰────────────────────╯ │
///   │   stays, it grows up   │           │ … the row …      ♡ 493 │
///   │ ╭ the rail ──────────╮ │           │   the panel: its top   │
///   │ ╰────────────────────╯ │           │   stays, it grows down │
///   │ … the row …  ♡ 493 …   │           │                        │
///   └────────────────────────┘           └────────────────────────┘
/// ```
///
/// - **The rail** stands right over the control's row, never on it: the row,
///   the control included, stays where it is. Only a row too near the top of the
///   room has it right under instead.
/// - **The direction** is settled here, before anything moves: up when the
///   panel fits over the row, else down when it fits there, else the larger
///   side, the panel cut to it.
/// - **The edge that does not grow does not move**: the panel's foot is the
///   rail's when it grows up, its top the rail's when it grows down.
public struct RailPlacement: Equatable, Sendable {
    /// The way the panel grows out of the rail.
    public enum Direction: Equatable, Sendable {
        case up, down

        /// The sign of a finger's travel (down positive) that opens it.
        public var sign: CGFloat { self == .down ? 1 : -1 }
    }

    /// From the rail to the row.
    public static let gap: CGFloat = 8

    public let rail: CGRect
    public let panel: CGRect
    public let direction: Direction

    /// - Parameters:
    ///   - row: the row the pressed control stands in, left free.
    ///   - railSize: the rail's own size, its text's size included.
    ///   - panelHeight: the panel's, before the room caps it.
    ///   - room: the free room, margins taken; the rail is centred across it.
    public init(row: CGRect, railSize: CGSize, panelHeight: CGFloat, room: CGRect) {
        let over = row.minY - Self.gap - railSize.height
        let isOver = over >= room.minY
        // The room's floor has the last word.
        let top = min(isOver ? over : max(room.minY, row.maxY + Self.gap), room.maxY - railSize.height)
        let rail = CGRect(
            x: room.midX - railSize.width / 2, y: top, width: railSize.width, height: railSize.height
        )
        self.rail = rail

        let above = isOver ? rail.maxY - room.minY : 0
        let below = room.maxY - rail.minY
        direction = panelHeight <= above || (panelHeight > below && above >= below) ? .up : .down
        let height = max(railSize.height, min(panelHeight, direction == .up ? above : below))
        panel = CGRect(
            x: rail.minX, y: direction == .up ? rail.maxY - height : rail.minY, width: rail.width, height: height
        )
    }
}
