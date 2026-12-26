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

    /// The model behind `UIView.animate(springDuration:bounce:)`.
    private static func spring(at time: Double, duration: Double, bounce: CGFloat) -> Double {
        let omega = 2 * Double.pi / duration, zeta = Double(1 - bounce)
        guard zeta < 1 else { return 1 - exp(-omega * time) * (1 + omega * time) }
        let damped = omega * (1 - zeta * zeta).squareRoot()
        return 1 - exp(-zeta * omega * time) * (cos(damped * time) + zeta * omega / damped * sin(damped * time))
    }
}
