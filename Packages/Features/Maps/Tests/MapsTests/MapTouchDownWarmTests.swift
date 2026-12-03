import CoreModels
import FeedInterface
import Testing
import UIKit
@testable import Maps

/// The touch-down warm (#646), kept when the featured pipeline went (#2688):
/// a face's touch-down starts its post's player early, and the open hands it
/// to the page.
@MainActor
struct MapTouchDownWarmTests {
    private final class Warm: FeedPlaybackWarm {
        private(set) var ended: [Bool] = []
        var hasPicture: Bool { false }
        func end(opened: Bool) { ended.append(opened) }
        func mirror(onto surface: UIView) -> Bool { false }
        func resume(at seconds: TimeInterval?) {}
        func pause() {}
        func unmirror(from surface: UIView) {}
    }

    @MainActor
    private final class Clock {
        var waiting: [(delay: TimeInterval, work: @MainActor () -> Void)] = []
        func fire() {
            let due = waiting
            waiting = []
            for item in due { item.work() }
        }
    }

    private let post = PostID("p")
    private let other = PostID("q")

    private func make(_ clock: Clock = Clock()) -> MapTouchDownWarm {
        MapTouchDownWarm { delay, work in clock.waiting.append((delay, work)) }
    }

    @Test func aTouchDownStartsThePostsWarmAndTheOpenHandsItToThePage() {
        let warms = make()
        let warm = Warm()
        var starts = 0
        #expect(warms.begin(post) { starts += 1; return warm })
        #expect(warms.postID == post)
        // The same marker touched again keeps the one running.
        #expect(!warms.begin(post) { starts += 1; return Warm() })
        #expect(starts == 1)
        #expect(warms.takeForOpen(post) === warm)
        #expect(warm.ended == [true], "the page did not take the warm")
        #expect(warms.postID == nil)
    }

    @Test func anotherPostsTouchOrOpenEndsTheWarmUnopened() {
        let warms = make()
        let first = Warm()
        let second = Warm()
        warms.begin(post) { first }
        warms.begin(other) { second }
        #expect(first.ended == [false])
        #expect(warms.takeForOpen(post) == nil, "an open took another post's warm")
        #expect(second.ended == [false])
    }

    @Test func nothingToWarmLeavesNothingRunning() {
        let warms = make()
        #expect(!warms.begin(post) { nil })
        #expect(warms.postID == nil)
    }

    @Test func aCancelledTouchLetsGoAtOnce() {
        let clock = Clock()
        let warms = make(clock)
        let warm = Warm()
        warms.begin(post) { warm }
        warms.touchEnded(on: post, cancelled: true)
        #expect(warm.ended == [false])
        #expect(clock.waiting.isEmpty)
    }

    @Test func anEndedTouchKeepsItsWarmForTheTapThenLetsGo() {
        let clock = Clock()
        let warms = make(clock)
        let warm = Warm()
        warms.begin(post) { warm }
        warms.touchEnded(on: post, cancelled: false)
        #expect(clock.waiting.map(\.delay) == [MapTouchDownWarm.openWindow])
        #expect(warm.ended.isEmpty, "the warm went before the tap could open")
        clock.fire()
        #expect(warm.ended == [false])
        #expect(warms.postID == nil)
    }

    @Test func theWindowSparesAWarmTheOpenAlreadyTookOrANewOne() {
        let clock = Clock()
        let warms = make(clock)
        let first = Warm()
        warms.begin(post) { first }
        warms.touchEnded(on: post, cancelled: false)
        _ = warms.takeForOpen(post)
        let second = Warm()
        warms.begin(post) { second }
        clock.fire()
        #expect(first.ended == [true])
        #expect(second.ended.isEmpty, "the window ended the next touch's warm")
    }
}
