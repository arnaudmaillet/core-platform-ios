import Foundation

/// THE ONE PACE OF THE APP'S OWN ANIMATIONS, BY ROLE (#3140, the owner
/// 2026-12-23: « Oui vas-y, ouvre le contrat par rôles. »). A call site names
/// what moves, never a number:
///
/// | Role | For | In | Out |
/// |---|---|---|---|
/// | `feedback` | a press, a glyph that changes, a toggle | 0.12 s | 0.12 s |
/// | `element` | a bubble, a chip, a toast, a row's control that comes or goes | 0.20 s | 0.16 s |
/// | `surface` | a sheet, a panel, a preview | 0.20 s | 0.16 s |
/// | `flight` | the hero | 0.22 s | 0.22 s |
///
/// What a finger lets go of has no duration of its own: a spring that takes
/// the finger's speed.
///
/// ⚠️ TIMES ARE WHAT THE EYE SEES: from the first moving frame to rest, with
/// no slow tail. A curve that creeps at its end, or a spring, is given what
/// brings it to rest in that time (`springDuration`; `HeroTiming`'s open runs
/// 0.3 s to look arrived at 0.22 s).
///
/// THE RULES:
/// - **Leaving is never slower than arriving.**
/// - **Interruptible**: a motion taken over midway goes on from where it is.
/// - **A bounce keeps its shape**: the pace changes a spring's time, never its
///   damping.
///
/// THE WAYS IN STAY, and read their numbers here: a sheet (`SheetPace`,
/// `adoptSheet()`), the hero (`HeroTiming`), what appears and goes
/// (`AppearMotion`). The reaction rail stands in iOS's own popover and keeps to
/// its time (`ReactionPace`, #3216).
///
/// ⚠️ NEVER UIKIT'S OWN ANIMATIONS: bars, keyboard, menus, push. None of them
/// goes faster inside a shorter animation (filmed, #3140), and a window's
/// `layer.speed` sets what follows the keyboard apart from it. What runs
/// beside one of them keeps ITS timing. Nor motion with a character of its
/// own: the hearts, the emotes, the loader, the danmaku, the map's camera,
/// anything that follows a clock.
///
/// A site runs on it through `animate(_:_:today:…)` (`MotionPace+Site`), while
/// `-motion-pace-off` is there to compare.
///
/// `MotionPaceGuardTests` refuses a new duration typed by hand anywhere else.
public enum MotionPace {
    /// What moves.
    public enum Role: CaseIterable, Sendable {
        /// The answer to a touch: a press, a glyph that changes, a toggle.
        case feedback
        /// A piece of a screen that comes or goes.
        case element
        /// A sheet, a panel, a preview.
        case surface
        /// The hero.
        case flight
    }

    /// Which way it goes.
    public enum Way: CaseIterable, Sendable {
        case arriving
        case leaving
    }

    /// How long `role` takes that way, from its first moving frame to rest.
    public static func duration(of role: Role, _ way: Way) -> TimeInterval {
        switch (role, way) {
        case (.feedback, _): 0.12
        case (.element, .arriving), (.surface, .arriving): 0.2
        case (.element, .leaving), (.surface, .leaving): 0.16
        case (.flight, _): 0.22
        }
    }

    /// A critically damped spring is 99 % of the way at this phase (2π of it a
    /// response).
    static let settledPhase: Double = 6.638

    /// The spring's duration — UIKit's `springDuration`, Core Animation's
    /// perceptual duration, a spring's response — that brings it to rest
    /// (within 1 % of the way, for good) in `time`, whatever its `bounce`.
    ///
    /// ⚠️ NOT `time` ITSELF: a spring given a duration only passes its target
    /// then, or creeps to it after.
    public static func springDuration(settlingIn time: TimeInterval, bounce: CGFloat = 0) -> TimeInterval {
        let damping = Double(1 - bounce)
        guard damping > 0, damping < 1 else { return time * 2 * Double.pi / settledPhase }
        // A light bounce passes its target by less than the 1 % and is no
        // later than none; a stronger one waits for its swing to die down.
        let swing = log(100 / (1 - damping * damping).squareRoot()) / damping
        return time * 2 * Double.pi / max(settledPhase, swing)
    }

    /// The spring's duration for `role`, that way.
    public static func springDuration(of role: Role, _ way: Way, bounce: CGFloat = 0) -> TimeInterval {
        springDuration(settlingIn: duration(of: role, way), bounce: bounce)
    }
}
