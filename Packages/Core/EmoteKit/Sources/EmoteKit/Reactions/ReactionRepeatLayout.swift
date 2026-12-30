import CoreGraphics
import DesignSystem

/// Where the repeats a long press offers stand, and which one the finger is on
/// (#3216): pure, so the tests read it without a view.
///
/// ```
///        ╭─────────────╮
///        │ 😆😆 │ 😆😆😆 │   the one already chosen right over the emote,
///        ╰─────────────╯   the others towards the row's end
///   ❤️   😆   🔥   👏
/// ```
///
/// - **Over the emote**, under it with no room above, always whole on screen.
/// - **A finger that has not moved** is on the one already chosen (`next`),
///   wherever the screen's edge pushed the bubble.
/// - **Then the nearest one across**, while the finger is on the bubble, on the
///   emote or near them; past `reach`, none: lifting there changes nothing.
struct ReactionRepeatLayout: Equatable {
    /// Wide enough for the lens on one, wider than it, to stay off the next.
    static let cell = CGSize(width: 80, height: 40)
    /// Between the bubble's edge and a choice's pill.
    static let padding = LensChoiceBar.padding
    /// Between the bubble and the emote.
    static let gap: CGFloat = 8
    /// How far a finger moves before it chooses by its place.
    static let slop: CGFloat = 10
    /// How far past the bubble and the emote it still chooses.
    static let reach: CGFloat = 36

    /// The bubble, in the space `emote` was given in.
    let frame: CGRect
    /// The bubble stands under the emote.
    let isBelow: Bool
    let count: Int
    /// The choice made as the bubble comes up.
    let next: Int
    private let emote: CGRect
    private let isMirrored: Bool

    /// `count` choices for an emote at `emote`, `next` the one already chosen,
    /// inside `room`.
    init(count: Int, next: Int, over emote: CGRect, in room: CGRect, isMirrored: Bool) {
        self.count = count
        self.next = next
        self.emote = emote
        self.isMirrored = isMirrored
        let size = CGSize(
            width: CGFloat(count) * Self.cell.width + 2 * Self.padding, height: Self.cell.height + 2 * Self.padding
        )
        let column = isMirrored ? count - 1 - next : next
        let middle = Self.padding + (CGFloat(column) + 0.5) * Self.cell.width
        let above = emote.minY - Self.gap - size.height
        isBelow = above < room.minY
        frame = CGRect(
            x: max(room.minX, min(emote.midX - middle, room.maxX - size.width)),
            y: isBelow ? emote.maxY + Self.gap : above, width: size.width, height: size.height
        )
    }

    /// Choice `index`'s pill, in the bubble's own space.
    func cellFrame(_ index: Int) -> CGRect {
        let column = isMirrored ? count - 1 - index : index
        return CGRect(
            origin: CGPoint(x: Self.padding + CGFloat(column) * Self.cell.width, y: Self.padding), size: Self.cell
        )
    }

    /// The choice under a finger at `point` that went down at `start`; nil for
    /// none.
    func choice(at point: CGPoint, from start: CGPoint) -> Int? {
        guard hypot(point.x - start.x, point.y - start.y) > Self.slop else { return next }
        guard frame.union(emote).insetBy(dx: -Self.reach, dy: -Self.reach).contains(point) else { return nil }
        let column = Int(((point.x - frame.minX - Self.padding) / Self.cell.width).rounded(.down))
        let clamped = min(max(column, 0), count - 1)
        return isMirrored ? count - 1 - clamped : clamped
    }

    /// Where that finger leans the lens across, in the bubble's own space: the
    /// choice already made until it has moved.
    func pull(at point: CGPoint, from start: CGPoint) -> CGFloat {
        guard hypot(point.x - start.x, point.y - start.y) > Self.slop else { return cellFrame(next).midX }
        return point.x - frame.minX
    }
}
