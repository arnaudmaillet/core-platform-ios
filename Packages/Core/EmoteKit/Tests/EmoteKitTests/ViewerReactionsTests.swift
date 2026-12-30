import DesignSystem
import Foundation
import Testing
import UIKit
@testable import EmoteKit

/// What the viewer gave a post (#3216): the tap, the repeats, the three at most, what
/// replaces what, and how it is said and placed.
struct ViewerReactionsTests {
    private let laugh = "noto:1f606"
    private let fire = "noto:1f525"
    private let clap = "noto:1f44f"
    private let star = "noto:2b50"
    private var heart: String { ViewerReactions.heartID }

    private func tapping(_ ids: String..., from start: ViewerReactions = .none) -> ViewerReactions {
        ids.reduce(start) { $0.tapped($1) }
    }

    /// On, off, and round again; ❤️ as any other.
    @Test func aTapIsASwitch() {
        for id in [laugh, heart] {
            var now = ViewerReactions.none
            var times: [Int] = []
            for _ in 0..<5 {
                now = now.tapped(id)
                times.append(now.times(id))
            }
            #expect(times == [1, 0, 1, 0, 1], "\(id)")
        }
    }

    /// Whole, however many times it was given, and nothing else moves.
    @Test func aTapTakesARepeatedEmoteBackWhole() {
        #expect(ViewerReactions([laugh, laugh, laugh]).tapped(laugh).isEmpty)
        #expect(ViewerReactions([fire, laugh, laugh]).tapped(laugh).given == [fire])
        #expect(tapping(laugh, fire, clap, fire).given == [laugh, clap])
    }

    /// ×2 and ×3 alone, ×2 beside one other, none beside two; the next one up
    /// is the one already chosen, the most where there is none.
    @Test func theRepeatsAreWhatTheOthersLeave() {
        #expect(ViewerReactions.none.repeats(of: laugh) == [2, 3])
        #expect(ViewerReactions([fire]).repeats(of: laugh) == [2])
        #expect(ViewerReactions([fire, fire]).repeats(of: laugh).isEmpty)
        #expect(ViewerReactions([fire, clap, laugh]).repeats(of: laugh).isEmpty)
        #expect(ViewerReactions([fire, laugh, laugh]).repeats(of: laugh) == [2])
        let next = [0, 1, 2, 3].map { ViewerReactions(Array(repeating: laugh, count: $0)).nextRepeat(of: laugh) }
        #expect(next == [2, 2, 3, 3])
        #expect(ViewerReactions([fire, clap]).nextRepeat(of: laugh) == nil)
    }

    /// The repeats stand side by side where the emote was first given, never
    /// past what the others leave, and replace nothing.
    @Test func givingRepeatsKeepsTheOthers() {
        #expect(ViewerReactions.none.giving(laugh, times: 3).given == [laugh, laugh, laugh])
        #expect(ViewerReactions([laugh, fire]).giving(laugh, times: 2).given == [laugh, laugh, fire])
        #expect(ViewerReactions([fire]).giving(laugh, times: 3).given == [fire, laugh, laugh])
        #expect(ViewerReactions([fire, clap]).giving(laugh, times: 2).given == [fire, clap, laugh])
        #expect(ViewerReactions([laugh, laugh, laugh]).giving(laugh, times: 2).given == [laugh, laugh])
        #expect(ViewerReactions([laugh, fire]).giving(laugh, times: 0).given == [fire])
    }

    /// A fourth emote takes the oldest's place, one at a time, in front.
    @Test func aFourthEmoteReplacesTheOldest() {
        let three = tapping(laugh, fire, clap)
        #expect(three.given == [laugh, fire, clap])
        #expect(three.tapped(star).given == [fire, clap, star])
        #expect(three.tapped(star).tapped(heart).given == [clap, star, heart])
        // Of a ×2, one goes: the oldest reaction, not the oldest emote.
        #expect(ViewerReactions([laugh, laugh, fire]).tapped(clap).given == [laugh, fire, clap])
    }

    /// Any run of rapid taps: never more than three, each settled before the
    /// next, the last one's emote there or gone by the rule.
    @Test func rapidTapsNeverGiveMoreThanThree() {
        let ids = [heart, laugh, fire, clap, star]
        var seed: UInt64 = 0x3216
        var now = ViewerReactions.none
        for _ in 0..<2_000 {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let id = ids[Int((seed >> 33) % UInt64(ids.count))]
            let before = now
            now = now.tapped(id)
            #expect(now.count <= ViewerReactions.limit)
            if before.times(id) > 0 {
                #expect(now.times(id) == 0 && now.given == before.given.filter { $0 != id })
            } else if before.count < 3 {
                #expect(now.given == before.given + [id])
            } else {
                #expect(now.given == Array(before.given.dropFirst()) + [id])
            }
        }
    }

    /// The post's like, given or refused elsewhere, moves ❤️ and nothing else.
    @Test func theLikeMovesTheHeartAlone() {
        #expect(tapping(laugh).with(heart: true).given == [laugh, heart])
        #expect(ViewerReactions([heart, laugh, heart]).with(heart: false).given == [laugh])
        #expect(tapping(laugh, heart).with(heart: true).given == [laugh, heart])
        #expect(ViewerReactions.none.with(heart: true) == .heart)
        #expect(ViewerReactions.heart.isHeartAlone && !ViewerReactions([heart, heart]).isHeartAlone)
        #expect(ViewerReactions([laugh, fire, clap, star]).count == 3)
    }

    @Test func voiceOverSaysEachOnceAndHowManyTimes() {
        let catalog = EmoteCatalog.shared
        #expect(ViewerReactions.none.spoken(in: catalog) == nil)
        #expect(ViewerReactions.heart.spoken(in: catalog) == "You reacted with ❤️")
        #expect(ViewerReactions([heart, laugh, laugh]).spoken(in: catalog) == "You reacted with ❤️ and 😆 twice")
        #expect(ViewerReactions([laugh, laugh, laugh]).spoken(in: catalog) == "You reacted with 😆 three times")
        #expect(tapping(heart, laugh, fire).spoken(in: catalog) == "You reacted with ❤️, 😆, and 🔥")
    }

    // MARK: - Where they stand

    /// The heart's size alone, else even steps on one level, each
    /// overlapping only the next; closer where the room is short, never wider
    /// than it; mirrored right to left.
    @Test(arguments: [ViewerReactionsLayout.mediaPage, .card])
    func aLineStandsInItsRoom(_ layout: ViewerReactionsLayout) {
        #expect(layout.size(count: 1) == CGSize(width: layout.single, height: layout.single))
        for count in 2...3 {
            for room in [CGFloat.infinity, 60, 42] {
                let size = layout.size(count: count, room: room)
                let frames = layout.frames(count: count, room: room, rightToLeft: false)
                #expect(size.width <= room && size.height == layout.member)
                #expect(frames.first?.minX == 0 && frames.last?.maxX == size.width)
                #expect(frames.allSatisfy { $0.minY == 0 && $0.width == layout.member })
                #expect(zip(frames, frames.dropFirst()).allSatisfy { $0.minX < $1.minX && $0.maxX > $1.minX })
                let mirrored = layout.frames(count: count, room: room, rightToLeft: true)
                #expect(mirrored == frames.reversed())
            }
        }
        #expect(layout.size(count: 3).width == layout.member + 2 * layout.step)
    }
}
