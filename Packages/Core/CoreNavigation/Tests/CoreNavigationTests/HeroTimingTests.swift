import LaunchArguments
import Testing
import UIKit
@testable import Transitions

/// Every hero leg's one timing (#3005): Instagram's, as the owner measured
/// it (about 0.3 s, a quick start), a long ease into place, never past the
/// end, and a hand's velocity only tilting its departure.
///
/// ⚠️ THE TIMING IS A MEASURE, and the measure is checked against what it
/// replaced: the present's spring (0.42 s, 90 % of its travel in about 0.13 s
/// on the owner's film), the closes' cubic (0.42 s, 0.214 s to its arrival,
/// then a stop) and #3005's first half second on a soft start all fail it,
/// so a revert to any of them fails here.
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

    /// The owner's measure of Instagram's hero (2026-12-18), as numbers: a
    /// leg of 0.25 to 0.3 s (its close, its open), a quick start (a tenth of
    /// the travel within 20 ms), and a long ease into place (the last tenth of
    /// the travel over at least 40 % of the leg, not a dead stop).
    private static func isInstagramLike(_ curve: (CGPoint, CGPoint), over duration: TimeInterval) -> Bool {
        seconds(toReach: 0.1, curve: curve, duration: duration) <= 0.02
            && duration - seconds(toReach: 0.9, curve: curve, duration: duration) >= 0.4 * duration
            && (0.25...0.3).contains(duration)
    }

    /// #3005's first timing: half a second on a soft ease out of the mark.
    private static let firstCut = (CGPoint(x: 0.3, y: 0), CGPoint(x: 0.15, y: 1))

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

    /// The values the owner validated on the iPhone (2026-12-18):
    /// `-hero-duration 0.3 -hero-curve 0.2 0.5 0.2 1`.
    @Test func everyLegTakesThreeTenthsOfASecondOnTheStandardCurve() {
        #expect(HeroTiming.standardDuration == 0.3)
        #expect(HeroTiming.standardCurve == (CGPoint(x: 0.2, y: 0.5), CGPoint(x: 0.2, y: 1)))
        // No launch argument in a test run: the shipped values.
        #expect(HeroTiming.duration == HeroTiming.standardDuration)
        #expect(HeroTiming.curve == HeroTiming.standardCurve)
        let animator = HeroTiming.animator()
        #expect(animator.duration == HeroTiming.duration)
        let timing = animator.timingParameters as? UICubicTimingParameters
        #expect(timing?.controlPoint1 == HeroTiming.curve.0 && timing?.controlPoint2 == HeroTiming.curve.1)
    }

    /// A quick start and a long ease into place: the measure holds for the
    /// hero's curve and fails for every timing it replaced.
    @Test func theFlightLeavesQuicklyAndEasesIntoPlace() {
        #expect(Self.isInstagramLike(HeroTiming.curve, over: HeroTiming.duration))
        let toNinety = Self.seconds(toReach: 0.9, curve: HeroTiming.curve, duration: HeroTiming.duration)
        #expect(abs(toNinety - 0.15) < 0.02, "90 % at \(toNinety) s")
        // #3005's first cut: a tenth in 68 ms, over half a second.
        #expect(!Self.isInstagramLike(Self.firstCut, over: 0.5))
        // The old closes: 0.42 s.
        #expect(!Self.isInstagramLike(Self.oldLanding, over: 0.42))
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
    ///
    /// The curve leaves quickly itself (a slope of 2.5): a slower hand leaves
    /// it as it is, never slower.
    @Test(arguments: [0.5, 3, 10, 15] as [CGFloat])
    func aReleaseLeavesAtTheHandsSpeed(velocity: CGFloat) {
        let curve = HeroTiming.seededCurve(initialVelocity: velocity)
        let instant: CGFloat = 0.0005
        let slope = HeroTiming.progress(atTime: instant, curve: curve) / instant
        let own = HeroTiming.curve.0.y / HeroTiming.curve.0.x
        let expected = max(velocity * CGFloat(HeroTiming.duration), own)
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
