import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// The faces' springs (#2628): analytic, so where they are is a function of
/// the time alone — the same at 60 or 120 Hz, nothing to step at rest.
struct MapFacesSpringTests {
    @Test func aSpringReachesItsTargetAndRests() {
        var spring = MapFaceSpring(response: 0.4, damping: 0.8, value: 0)
        spring.retarget(10, at: 1)
        #expect(spring.evaluate(at: 1).value == 0)
        #expect(!spring.isSettled(at: 1.1, tolerance: 0.1))
        #expect(abs(spring.evaluate(at: 3).value - 10) < 0.01)
        #expect(spring.isSettled(at: 3, tolerance: 0.1))
    }

    @Test func itsValueDependsOnTheTimeNotOnHowOftenItIsRead() {
        var spring = MapFaceSpring(response: 0.4, damping: 0.8, value: 0)
        spring.retarget(1, at: 0)
        // Read at 120 Hz or at 60 Hz: the same value at the same time.
        var fast: [Double] = []
        for frame in 0...24 { fast.append(spring.evaluate(at: Double(frame) / 120).value) }
        for frame in 0...12 {
            #expect(abs(spring.evaluate(at: Double(frame) / 60).value - fast[frame * 2]) < 1e-12)
        }
    }

    @Test func anUnderDampedSpringOvershootsALittleAndACriticalOneNever() {
        var bouncy = MapFaceSpring(response: 0.4, damping: 0.8, value: 0)
        bouncy.retarget(1, at: 0)
        let peak = stride(from: 0.0, through: 1.5, by: 0.005).map { bouncy.evaluate(at: $0).value }.max() ?? 0
        #expect(peak > 1 && peak < 1.05)
        var fade = MapFaceSpring(response: 0.25, damping: 1, value: 0)
        fade.retarget(1, at: 0)
        let most = stride(from: 0.0, through: 1.5, by: 0.005).map { fade.evaluate(at: $0).value }.max() ?? 0
        #expect(most <= 1 + 1e-9)
    }

    @Test func aRetargetMidFlightKeepsItsPlaceAndSpeed() {
        var spring = MapFaceSpring(response: 0.4, damping: 0.8, value: 0)
        spring.retarget(10, at: 0)
        let before = spring.evaluate(at: 0.1)
        spring.retarget(-5, at: 0.1)
        let after = spring.evaluate(at: 0.1)
        #expect(abs(after.value - before.value) < 1e-9)
        #expect(abs(after.velocity - before.velocity) < 1e-9)
    }

    @Test func aFacesMotionSettlesEveryChannel() {
        var motion = MapFaceMotion(offset: .zero, scale: 0, opacity: 1, dot: 0, config: .default)
        let goal = MapFaceMotion.Sample(dx: 12, dy: -8, scale: 1, opacity: 1, dot: 0)
        motion.retarget(goal, at: 0)
        #expect(!motion.isSettled(at: 0.05))
        #expect(motion.isSettled(at: 3))
        let rest = motion.sample(at: 3)
        #expect(abs(rest.dx - 12) < 0.1 && abs(rest.dy + 8) < 0.1 && abs(rest.scale - 1) < 0.01)
    }
}
