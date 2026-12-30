import CoreGraphics
import Testing
@testable import EmoteKit

/// Where the repeats of a held emote stand, and which one the finger is on
/// (#3216).
struct ReactionRepeatLayoutTests {
    private let room = CGRect(x: 8, y: 70, width: 424, height: 860)

    private func emote(_ x: CGFloat, _ y: CGFloat = 780) -> CGRect {
        CGRect(x: x - 15, y: y - 15, width: 30, height: 30)
    }

    private func layout(
        _ emote: CGRect, count: Int = 2, next: Int = 0, mirrored: Bool = false
    ) -> ReactionRepeatLayout {
        ReactionRepeatLayout(count: count, next: next, over: emote, in: room, isMirrored: mirrored)
    }

    /// Over the emote, the choice already made right above it, whole on screen
    /// at both ends of the row; under it with no room above.
    @Test func itStandsOverItsEmoteOnScreen() {
        for next in 0...1 {
            let layout = layout(emote(200), next: next)
            #expect(layout.frame.minX + layout.cellFrame(next).midX == 200)
            #expect(layout.frame.maxY == emote(200).minY - ReactionRepeatLayout.gap && !layout.isBelow)
        }
        for x in [CGFloat(24), 416] {
            #expect(room.contains(layout(emote(x)).frame) && room.contains(layout(emote(x), next: 1).frame))
        }
        let low = layout(emote(200, 90))
        #expect(low.isBelow && low.frame.minY == emote(200, 90).maxY + ReactionRepeatLayout.gap)
    }

    /// A finger that has not moved keeps the choice made, even where the edge
    /// pushed the bubble; then the nearest across; past the reach, none.
    @Test(arguments: [false, true]) func theFingerChoosesByItsPlace(_ mirrored: Bool) {
        for x in [CGFloat(24), 200, 416] {
            let start = CGPoint(x: x, y: 780)
            let layout = layout(emote(x), mirrored: mirrored)
            #expect(layout.choice(at: CGPoint(x: x + 6, y: 776), from: start) == 0)
            for index in 0...1 {
                let cell = layout.cellFrame(index).offsetBy(dx: layout.frame.minX, dy: layout.frame.minY)
                #expect(layout.choice(at: CGPoint(x: cell.midX, y: cell.midY), from: start) == index)
            }
            #expect(layout.choice(at: CGPoint(x: x, y: layout.frame.minY - 50), from: start) == nil)
            #expect(layout.choice(at: CGPoint(x: x, y: 860), from: start) == nil)
        }
        let held = layout(emote(200), mirrored: mirrored), start = CGPoint(x: 200, y: 780)
        #expect(held.pull(at: CGPoint(x: 206, y: 780), from: start) == held.cellFrame(0).midX, "it moves with a wobble")
        #expect(held.pull(at: CGPoint(x: 240, y: 780), from: start) == 240 - held.frame.minX)
        let one = layout(emote(200), count: 1, mirrored: mirrored)
        #expect(one.choice(at: CGPoint(x: one.frame.maxX + 10, y: one.frame.midY), from: CGPoint(x: 200, y: 780)) == 0)
    }
}
