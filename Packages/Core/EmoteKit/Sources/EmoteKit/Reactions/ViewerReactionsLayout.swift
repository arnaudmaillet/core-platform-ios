import CoreGraphics

/// Where the viewer's reactions stand in a post's ♥ (#3216): one takes the
/// heart's place at the heart's size; two and three stand in a line centred on
/// it (the owner, 2026-12-30), the first given at the back, each cut round the
/// one in front of it (`EmoteCut`).
public struct ViewerReactionsLayout: Equatable, Sendable {
    /// One emote's side: the heart's, as seen.
    public let single: CGFloat
    /// One emote's side in a line, and from one to the next.
    public let member: CGFloat
    public let step: CGFloat

    /// The media page's ♥, whose icons are 24 pt.
    public static let mediaPage = ViewerReactionsLayout(single: 26, member: 20, step: 15)
    /// A card's ♥, on a text page and in the lists.
    public static let card = ViewerReactionsLayout(single: 22, member: 18, step: 13)

    /// The repeats a long press offers, drawn as they will stand.
    static let repeats = ViewerReactionsLayout(single: 24, member: 24, step: 17)

    /// The gap a cut leaves.
    static let gap: CGFloat = 1.5

    public init(single: CGFloat, member: CGFloat, step: CGFloat) {
        self.single = single
        self.member = member
        self.step = step
    }

    /// The box `count` reactions take, in `room` across: a line's emotes are
    /// closer where it is short of it.
    public func size(count: Int, room: CGFloat = .infinity) -> CGSize {
        guard count > 1 else { return CGSize(width: single, height: single) }
        return CGSize(width: member + CGFloat(count - 1) * step(count: count, room: room), height: member)
    }

    private func step(count: Int, room: CGFloat) -> CGFloat {
        let most = ((room - member) / CGFloat(count - 1) * 2).rounded(.down) / 2
        return max(member / 3, min(step, most))
    }

    /// Each one's frame in that box, back to front.
    public func frames(count: Int, room: CGFloat = .infinity, rightToLeft: Bool) -> [CGRect] {
        guard count > 1 else {
            return count == 1 ? [CGRect(origin: .zero, size: size(count: 1))] : []
        }
        let step = step(count: count, room: room)
        return (0..<count).map { index in
            let place = CGFloat(rightToLeft ? count - 1 - index : index)
            return CGRect(x: place * step, y: 0, width: member, height: member)
        }
    }
}
