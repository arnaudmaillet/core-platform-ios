import LaunchArguments
import Testing
import UIKit
@testable import Transitions

/// Every hero leg's one timing (#3005): a soft ease out of the mark, a long
/// ease into place, never past the end, and a hand's velocity only tilting
/// its departure.
///
/// ⚠️ THE GENTLENESS IS A MEASURE, and the measure is checked against what it
/// replaced: the present's spring (90 % of its travel in about 0.13 s on the
/// owner's film) and the closes' cubic (0.214 s to its arrival, then a stop)
/// both fail it, so a revert to either fails here.
@MainActor
struct HeroTimingTests {
    /// When `curve`, run over `duration`, first reaches `share` of its travel.
    private static func seconds(
        toReach share: CGFloat, curve: (CGPoint, CGPoint), duration: TimeInterval
    ) -> TimeInterval {
        let steps = 2_000
        let step = (0...steps).first { HeroTiming.progress(atTime: CGFloat($0) / CGFloat(steps), curve: curve) >= share }
        return duration * Double(step ?? steps) / Double(steps)
    }

    /// The owner's "abrupt", as numbers: no kick (a tenth of the travel takes
    /// at least 50 ms), not front-loaded (90 % no sooner than 0.25 s), and a
    /// leg of about half a second.
    private static func isGentle(_ curve: (CGPoint, CGPoint), over duration: TimeInterval) -> Bool {
        seconds(toReach: 0.1, curve: curve, duration: duration) >= 0.05
            && seconds(toReach: 0.9, curve: curve, duration: duration) >= 0.25
            && (0.45...0.6).contains(duration)
    }

    /// The old closes' cubic, over the old flight's 0.42 s (`ZoomLandingBounce`
    /// before #3005), its travel cut off at 0.9 of the progress.
    private static let oldLanding = (CGPoint(x: 0.25, y: 0.35), CGPoint(x: 0.05, y: 1))

    /// The old present: UIKit's critically damped spring over 0.42 s, pushed
    /// off at 0.6, 90 % of its travel in 0.13 s (the owner's 120 fps film):
    /// the pulsation that puts it there.
    private static func oldPresent(_ time: CGFloat) -> CGFloat {
        let pulsation: CGFloat = 29.9, push: CGFloat = 0.6
        return 1 - (1 + (pulsation - push) * time) * exp(-pulsation * time)
    }

    @Test func everyLegTakesHalfASecondOnTheStandardCurve() {
        #expect(HeroTiming.standardDuration == 0.5)
        // No launch argument in a test run: the shipped values.
        #expect(HeroTiming.duration == HeroTiming.standardDuration)
        #expect(HeroTiming.curve == HeroTiming.standardCurve)
        let animator = HeroTiming.animator()
        #expect(animator.duration == HeroTiming.duration)
        let timing = animator.timingParameters as? UICubicTimingParameters
        #expect(timing?.controlPoint1 == HeroTiming.curve.0 && timing?.controlPoint2 == HeroTiming.curve.1)
    }

    /// No kick and no burst: the measure holds for the hero's curve and fails
    /// for both curves it replaced.
    @Test func theFlightLeavesSoftlyAndEasesIntoPlace() {
        #expect(Self.isGentle(HeroTiming.curve, over: HeroTiming.duration))
        let toNinety = Self.seconds(toReach: 0.9, curve: HeroTiming.curve, duration: HeroTiming.duration)
        #expect(abs(toNinety - 0.3) < 0.03, "90 % at \(toNinety) s")
        // The old closes: a tenth in 24 ms, 90 % at 0.21 s.
        #expect(!Self.isGentle(Self.oldLanding, over: 0.42))
        // The old present: 90 % at 0.13 s.
        let oldStep = (1...420).first { step in Self.oldPresent(CGFloat(step) / 1000) >= 0.9 } ?? 1_000
        let oldNinety = Double(oldStep) / 1000
        #expect(abs(oldNinety - 0.13) < 0.01 && oldNinety < 0.25, "the old present's 90 % at \(oldNinety) s")
    }

    /// From rest, and seeded with any hand toward the target: the progress
    /// never goes back, never passes 1, and ends exactly at 1.
    @Test(arguments: [0, 0.3, 1, 3, 12] as [CGFloat])
    func aLegNeverPassesItsEnd(velocity: CGFloat) {
        let curve = HeroTiming.seededCurve(initialVelocity: velocity)
        var previous: CGFloat = 0
        for step in 0...400 {
            let progress = HeroTiming.progress(atTime: CGFloat(step) / 400, curve: curve)
            #expect(progress >= previous - 1e-9 && progress <= 1 + 1e-9, "at \(step) / 400: \(progress)")
            previous = progress
        }
        #expect(abs(HeroTiming.progress(atTime: 1, curve: curve) - 1) < 1e-6)
    }

    /// A released hand: the curve leaves at its speed (UIKit's spring unit
    /// times the duration, in progress per unit of time), so nothing stalls
    /// after the release; at rest it is the curve from rest itself.
    @Test(arguments: [0.5, 1, 2, 3] as [CGFloat])
    func aReleaseLeavesAtTheHandsSpeed(velocity: CGFloat) {
        let curve = HeroTiming.seededCurve(initialVelocity: velocity)
        let instant: CGFloat = 0.0005
        let slope = HeroTiming.progress(atTime: instant, curve: curve) / instant
        let expected = velocity * CGFloat(HeroTiming.duration)
        #expect(abs(slope - expected) / expected < 0.05, "leaves at \(slope), the hand at \(expected)")
        #expect(HeroTiming.seededCurve(initialVelocity: 0) == HeroTiming.curve)
        // A faster hand leaves faster, the curve otherwise unchanged.
        #expect(curve.1 == HeroTiming.curve.1 && curve.0.x == HeroTiming.curve.0.x)
    }

    /// A hand moving away carries on for a beat and is reeled back, as the
    /// spring did — still never past the end.
    @Test func aHandMovingAwayIsCarriedThenReeledBack() {
        let curve = HeroTiming.seededCurve(initialVelocity: -3)
        let samples = (0...400).map { HeroTiming.progress(atTime: CGFloat($0) / 400, curve: curve) }
        let lowest = samples.min() ?? 0
        #expect(lowest < -0.01 && lowest > -0.2, "dips to \(lowest)")
        #expect(samples.allSatisfy { $0 <= 1 + 1e-9 })
        #expect(abs((samples.last ?? 0) - 1) < 1e-6)
    }

    /// #3004: a flight caught anywhere, at its very end too, finishes in one
    /// duration, home or back. UIKit continues a caught flight for (1 − the
    /// animator's TIME fraction) × duration ÷ `completionSpeed`; divided by
    /// the travel left instead, a present caught at its end took 8.6 s on the
    /// device, every grab refused meanwhile.
    @Test func aCaughtFlightFinishesInOneDuration() {
        let caught: [CGFloat] = Array(stride(from: CGFloat(0.02), through: 0.98, by: 0.02)) + [0.99, 0.995, 0.9999]
        for progress in caught {
            let elapsed = HeroTiming.time(atProgress: progress)
            #expect(abs(HeroTiming.progress(atTime: elapsed) - progress) < 1e-4)
            let home = (1 - elapsed) / ZoomFlightInterruptor.continuationSpeed(fromProgress: progress, towardEnd: true)
            let back = elapsed / ZoomFlightInterruptor.continuationSpeed(fromProgress: progress, towardEnd: false)
            #expect(home <= 1.01, "caught at \(progress), home in \(home) durations")
            #expect(back <= 1.01, "caught at \(progress), back in \(back) durations")
        }
    }

    /// DEBUG's `-hero-curve`: four numbers in 0…1, or the shipped curve.
    @Test func theCurveIsTunedByLaunchArgument() {
        let argument = LaunchArgument("-hero-curve")
        let tuned = HeroTiming.trialCurve(argument, in: ["app", "-hero-curve", "0.4", "0", "0.2", "1"])
        #expect(tuned?.0 == CGPoint(x: 0.4, y: 0) && tuned?.1 == CGPoint(x: 0.2, y: 1))
        #expect(HeroTiming.trialCurve(argument, in: ["app", "-hero-curve", "0.4", "1.3", "0.2", "1"]) == nil)
        #expect(HeroTiming.trialCurve(argument, in: ["app", "-hero-curve", "0.4", "0"]) == nil)
        #expect(HeroTiming.trialCurve(argument, in: ["app"]) == nil)
    }
}
