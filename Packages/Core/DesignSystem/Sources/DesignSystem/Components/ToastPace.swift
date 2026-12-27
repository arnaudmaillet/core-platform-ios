import Foundation

/// How much of its time each of a toast's motions takes on the app's pace
/// (`MotionPace`, #3140): 1 with `-motion-pace` off.
///
/// ⚠️ ONE SHARE FOR EVERY TIME OF A MOTION, delays included: an unfold is two
/// springs, two fades and a wait, and the owner chose how they play together.
/// All shortened alike, it is the same unfold, sooner over.
enum ToastPace {
    /// The unfold and its pop: the capsule at rest in an element's 0.2 s.
    static var opening: Double { share(.arriving, bounce: 0.15, of: 0.5) }
    /// The fold, in 0.16 s.
    static var closing: Double { share(.leaving, bounce: 0, of: 0.5) }
    /// A change of content: its spring, its blur, its swell.
    static var changing: Double { share(.arriving, bounce: 0.1, of: 0.4) }

    private static func share(_ way: MotionPace.Way, bounce: CGFloat, of today: TimeInterval) -> Double {
        MotionPace.springDuration(of: .element, way, bounce: bounce, today: today) / today
    }
}
