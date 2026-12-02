import Foundation
import Testing
@testable import PostGrid

/// When a card's moving strip is slow enough for the page in front to play
/// (#2649): under `startBelow` for `holdDuration`, until it passes `stopAbove`.
struct CardPlaybackSpeedTests {
    private let frame: CFTimeInterval = 1.0 / 120

    /// Feeds `frames` ticks moving `step` points each, from `offset` at `time`,
    /// and returns every tick that changed `isPlayable`.
    private func run(
        _ gate: inout CardPlaybackSpeed, frames: Int, step: CGFloat,
        offset: inout CGFloat, time: inout CFTimeInterval
    ) -> [Int] {
        var changes: [Int] = []
        for tick in 0..<frames {
            offset += step
            time += frame
            if gate.track(offset: offset, at: time) { changes.append(tick) }
        }
        return changes
    }

    @Test func aSlowStripBecomesPlayableAfterTheHoldOnly() {
        var gate = CardPlaybackSpeed()
        var offset: CGFloat = 0
        var time: CFTimeInterval = 10
        _ = gate.track(offset: offset, at: time)

        // 1 pt a frame = 120 pt/s, under `startBelow`.
        let changes = run(&gate, frames: 30, step: 1, offset: &offset, time: &time)

        #expect(changes.count == 1, "once")
        // When the hold has run, to a frame (ticks land on frames).
        let slowFor = Double((changes.first ?? 0) + 1) * frame
        #expect(abs(slowFor - CardPlaybackSpeed.holdDuration) <= frame)
        #expect(gate.isPlayable)
    }

    @Test func aFastStripNeverBecomesPlayable() {
        var gate = CardPlaybackSpeed()
        var offset: CGFloat = 0
        var time: CFTimeInterval = 10
        _ = gate.track(offset: offset, at: time)

        // 5 pt a frame = 600 pt/s.
        let changes = run(&gate, frames: 60, step: 5, offset: &offset, time: &time)

        #expect(changes.isEmpty)
        #expect(!gate.isPlayable)
    }

    /// ⚠️ THE GAP BETWEEN THE THRESHOLDS: once playing, a speed between
    /// `startBelow` and `stopAbove` keeps it playing; only past `stopAbove`
    /// does it stop.
    @Test func betweenTheThresholdsAPlayingStripKeepsPlaying() {
        var gate = CardPlaybackSpeed()
        var offset: CGFloat = 0
        var time: CFTimeInterval = 10
        _ = gate.track(offset: offset, at: time)
        _ = run(&gate, frames: 30, step: 1, offset: &offset, time: &time)
        #expect(gate.isPlayable)

        // 2.5 pt a frame = 300 pt/s: between 250 and 400.
        let between = run(&gate, frames: 30, step: 2.5, offset: &offset, time: &time)
        #expect(between.isEmpty)
        #expect(gate.isPlayable)

        // 5 pt a frame = 600 pt/s.
        let fast = run(&gate, frames: 10, step: 5, offset: &offset, time: &time)
        #expect(fast.count == 1)
        #expect(!gate.isPlayable)
    }

    /// The speed counts both ways: a strip moving back is no slower.
    @Test func backwardsIsAsFast() {
        var gate = CardPlaybackSpeed()
        var offset: CGFloat = 1000
        var time: CFTimeInterval = 10
        _ = gate.track(offset: offset, at: time)

        _ = run(&gate, frames: 30, step: -5, offset: &offset, time: &time)

        #expect(!gate.isPlayable)
        #expect(abs((gate.speed ?? 0) - 600) < 1)
    }

    /// ⚠️ A STRIP HELD STILL SENDS NO TICKS: silence for the hold since the
    /// last tick is slow, whatever speed that tick measured.
    @Test func silenceForTheHoldIsSlow() {
        var gate = CardPlaybackSpeed()
        var offset: CGFloat = 0
        var time: CFTimeInterval = 10
        _ = gate.track(offset: offset, at: time)
        _ = run(&gate, frames: 10, step: 10, offset: &offset, time: &time)

        let tooSoon = gate.settle(at: time + CardPlaybackSpeed.holdDuration / 2)
        #expect(!tooSoon)
        let afterTheHold = gate.settle(at: time + CardPlaybackSpeed.holdDuration + 0.001)
        #expect(afterTheHold)
        #expect(gate.isPlayable)
    }
}
