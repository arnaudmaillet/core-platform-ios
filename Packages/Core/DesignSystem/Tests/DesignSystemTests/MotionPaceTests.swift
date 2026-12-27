import LaunchArguments
import Testing
import UIKit
@testable import DesignSystem

/// THE ONE PACE BY ROLE (#3140): the owner's numbers, the rules that come with
/// them, and a spring that is at rest when its role says.
struct MotionPaceTests {
    @Test func eachRoleHasTheOwnersTimes() {
        #expect(MotionPace.duration(of: .feedback, .arriving) == 0.12 && MotionPace.duration(of: .feedback, .leaving) == 0.12)
        #expect(MotionPace.duration(of: .element, .arriving) == 0.2 && MotionPace.duration(of: .element, .leaving) == 0.16)
        #expect(MotionPace.duration(of: .surface, .arriving) == 0.2 && MotionPace.duration(of: .surface, .leaving) == 0.16)
        #expect(MotionPace.duration(of: .flight, .arriving) == 0.22 && MotionPace.duration(of: .flight, .leaving) == 0.22)
    }

    @Test func leavingIsNeverSlowerThanArriving() {
        for role in MotionPace.Role.allCases {
            #expect(MotionPace.duration(of: role, .leaving) <= MotionPace.duration(of: role, .arriving), "\(role)")
        }
    }

    /// The sheets' numbers are a surface's, read from here.
    @Test func aSheetMovesAtASurfacesPace() {
        #expect(SheetPace.duration(of: .open) == MotionPace.duration(of: .surface, .arriving))
        #expect(SheetPace.duration(of: .detent) == MotionPace.duration(of: .surface, .arriving))
        #expect(SheetPace.duration(of: .close) == MotionPace.duration(of: .surface, .leaving))
    }

    /// Whatever its bounce, a spring is within 1 % of its target for good at
    /// the time asked, and not long before: no slow tail, no late swing.
    @Test(arguments: [0, 0.1, 0.15, 0.25, 0.32, 0.45, 0.61])
    func aSpringIsAtRestAtTheTimeAsked(bounce: CGFloat) throws {
        let time = 0.2
        let duration = MotionPace.springDuration(settlingIn: time, bounce: bounce)
        var lastAway = 0.0
        for step in 0...4_000 {
            let now = Double(step) / 10_000
            if abs(1 - Self.spring(at: now, duration: duration, bounce: bounce)) > 0.0101 { lastAway = now }
        }
        #expect(lastAway <= time, "still moving at \(lastAway) s")
        #expect(lastAway >= time * 0.6, "at rest too early, at \(lastAway) s")
    }

    // MARK: A site on the contract (`-motion-pace-off`, step 2)

    @Test(arguments: [
        MotionPace.Timing.ease(0.28), .spring(0.45, bounce: 0.3), .spring(0.4), .damped(0.42, ratio: 0.9),
    ])
    func withTheFlagOffASiteIsTimedAsItWas(today: MotionPace.Timing) {
        for role in MotionPace.Role.allCases {
            #expect(MotionPace.timing(of: role, .arriving, today: today, isOn: false) == today)
            #expect(MotionPace.timing(of: role, .leaving, today: today, isOn: false) == today)
        }
        #expect(MotionPace.duration(of: .element, .leaving, today: 0.45, isOn: false) == 0.45)
        #expect(MotionPace.springDuration(of: .element, .arriving, bounce: 0.32, today: 0.42, isOn: false) == 0.42)
    }

    /// It keeps its curve or its bounce; only its time is the role's.
    @Test func withTheFlagOnASiteKeepsItsShape() {
        func timing(_ way: MotionPace.Way, _ today: MotionPace.Timing) -> MotionPace.Timing {
            MotionPace.timing(of: .element, way, today: today, isOn: true)
        }
        #expect(timing(.leaving, .ease(0.28)) == .ease(0.16))
        let lock = MotionPace.springDuration(of: .element, .arriving, bounce: 0.3)
        #expect(timing(.arriving, .spring(0.45, bounce: 0.3)) == .spring(lock, bounce: 0.3))
        let settle = MotionPace.springDuration(of: .element, .arriving, bounce: 1 - 0.75)
        #expect(timing(.arriving, .damped(0.45, ratio: 0.75)) == .spring(settle, bounce: 0.25))
    }

    /// What is quicker than its role already stays as it is.
    @Test func theContractSlowsNothingDown() {
        #expect(MotionPace.timing(of: .element, .leaving, today: .ease(0.1), isOn: true) == .ease(0.1))
        #expect(MotionPace.timing(of: .element, .arriving, today: .spring(0.15), isOn: true) == .spring(0.15))
        #expect(MotionPace.duration(of: .element, .leaving, today: 0.1, isOn: true) == 0.1)
    }

    /// A finger's speed, as the spring reads it: toward the target it helps,
    /// away from it it holds back, and next to it there is none left.
    @Test func aSpringTakesTheFingersSpeed() {
        #expect(MotionPace.velocity(-800, over: -200) == 4)
        #expect(MotionPace.velocity(800, over: -200) == -4)
        #expect(MotionPace.velocity(800, over: 0.5) == 0)
        #expect(MotionPace.velocity(9_000, over: 2) == 30)
    }

    /// Told of its change inside a longer animation, as a row is of the select
    /// mode inside UIKit's, a site keeps its own spring.
    @MainActor @Test func aSiteKeepsItsTimeInsideAnotherAnimation() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        window.isHidden = false
        let row = UIView(frame: CGRect(x: 0, y: 0, width: 20, height: 20))
        window.addSubview(row)
        CATransaction.flush()
        let time = MotionPace.springDuration(of: .element, .arriving, bounce: 0.1)
        UIView.animate(withDuration: 0.43, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0) {
            MotionPace.run(.spring(time, bounce: 0.1), onItsOwnTime: true, animations: { row.transform.tx = 40 })
        }
        let spring = try #require(row.layer.animation(forKey: "transform") as? CASpringAnimation)
        #expect(abs(spring.perceptualDuration - time) < 0.001)
        #expect(spring.duration < 0.3)
    }

    @Test func theFlagIsOnTheDashboard() {
        #expect(DebugFlags.all.contains { $0.argument == MotionPace.flag })
    }

    /// The model behind `UIView.animate(springDuration:bounce:)`.
    private static func spring(at time: Double, duration: Double, bounce: CGFloat) -> Double {
        let omega = 2 * Double.pi / duration, zeta = Double(1 - bounce)
        guard zeta < 1 else { return 1 - exp(-omega * time) * (1 + omega * time) }
        let damped = omega * (1 - zeta * zeta).squareRoot()
        return 1 - exp(-zeta * omega * time) * (cos(damped * time) + zeta * omega / damped * sin(damped * time))
    }
}
