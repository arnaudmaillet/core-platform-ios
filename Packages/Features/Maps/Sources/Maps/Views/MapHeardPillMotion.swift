import Foundation

/// The heard pill follows the swipe (#2948, the owner 2026-12-15): it
/// belongs to the heard face, so it moves with the gesture as the faces do.
///
/// - **While the finger slides** under the reach (#2931's threshold), it
///   rides the heard face's live frame and eases with the progress, down to
///   `smallestScale`; no fade.
/// - **At the reach** — the threshold's tick, "release now and you go" — it
///   leaves; back under `returnBelow` (~10 % of hysteresis) it comes back
///   under the face; released short, it comes back with the faces' rewind.
/// - **A step** — a committed release, a flick, the rotor, a tap on another
///   face — takes it away at its start if it was still there; **the step
///   landed**, the new pill arrives under the new heard face with the new
///   person's words already in it: never a swap of words in place, never a
///   jump.
/// - **The menu** (#2928) opens only from a pill at rest — downward, the
///   map rising first under a pill too low for it (`liftStarted`): the pill
///   rides its face up and keeps through the map's move.
///
/// Pure: the screen feeds it the swipe and the steps
/// (`MapsViewController+MVPPill`), and plays what it answers.
struct MapHeardPillMotion: Equatable {
    enum Phase: Equatable {
        /// Nothing shown: no heard post with a known author, or the map moves.
        case hidden
        /// Under the heard face, still: its menu opens.
        case rest
        /// Under the heard face as the swipe scrubs, at the swipe's progress.
        case riding(progress: Double)
        /// Gone at the threshold, until the finger comes back under it.
        case leftAtThreshold
        /// Gone for a step, until it lands.
        case awayForStep
        /// Under the heard face as the map rises for its menu (#2948): it
        /// rides the face, and the menu opens once the map rests.
        case liftingForMenu
    }

    /// What the screen plays.
    enum Move: Equatable {
        case none
        /// Rides the face at this scale.
        case follow(scale: Double)
        /// Leaves where it stands.
        case leave
        /// Arrives under the heard face, its content new or not; `riding` at
        /// that progress when the finger still slides.
        case arrive(riding: Double?)
        /// Back to its own size with the faces' rewind.
        case settle
    }

    private(set) var phase: Phase = .hidden

    /// The progress at which it leaves: the reach, the threshold's tick.
    static let leaveAt = 1.0
    /// Back under this much of the reach, it comes back (~10 % hysteresis).
    static let returnBelow = 0.9
    /// Its scale at the reach while it rides.
    static let smallestScale = 0.92

    /// Its scale while it rides at `progress`: 1 at rest, `smallestScale` at
    /// the reach. Pure.
    static func scale(progress: Double) -> Double {
        1 - (1 - smallestScale) * min(max(progress, 0), 1)
    }

    /// Whether its menu may open (#2928): only at rest.
    var allowsMenu: Bool { phase == .rest }

    /// Whether a step or a swipe is under way with it.
    var isMoving: Bool {
        switch phase {
        case .riding, .leftAtThreshold, .awayForStep, .liftingForMenu: true
        case .hidden, .rest: false
        }
    }

    /// The finger slides, at `progress` along the step (#2931's shown
    /// progress: past 1 against the rubber band).
    mutating func scrub(_ progress: Double) -> Move {
        switch phase {
        case .rest, .riding, .liftingForMenu:
            guard progress < Self.leaveAt else {
                phase = .leftAtThreshold
                return .leave
            }
            phase = .riding(progress: progress)
            return .follow(scale: Self.scale(progress: progress))
        case .leftAtThreshold:
            guard progress < Self.returnBelow else { return .none }
            phase = .riding(progress: progress)
            return .arrive(riding: progress)
        case .hidden, .awayForStep:
            return .none
        }
    }

    /// The finger lifted: the step goes on (`commits`), or the faces rewind.
    mutating func scrubEnded(commits: Bool) -> Move {
        switch phase {
        case .riding:
            if commits {
                phase = .awayForStep
                return .leave
            }
            phase = .rest
            return .settle
        case .leftAtThreshold:
            if commits {
                phase = .awayForStep
                return .none
            }
            phase = .rest
            return .arrive(riding: nil)
        case .rest, .liftingForMenu:
            guard commits else { return .none }
            phase = .awayForStep
            return .leave
        case .hidden, .awayForStep:
            return .none
        }
    }

    /// A step starts (a committed release, a flick, the rotor, a tap on
    /// another face): the pill leaves at once if it is still there.
    mutating func stepStarted() -> Move {
        switch phase {
        case .rest, .riding, .liftingForMenu:
            phase = .awayForStep
            return .leave
        case .leftAtThreshold, .hidden:
            phase = .awayForStep
            return .none
        case .awayForStep:
            return .none
        }
    }

    /// The heard face is at rest with an author to name: the pill arrives
    /// (after a step, or from nothing), or stays. `sameFace` false at rest:
    /// another post is heard — it leaves, and the screen arrives it again.
    mutating func landed(sameFace: Bool) -> Move {
        switch phase {
        case .hidden, .awayForStep:
            phase = .rest
            return .arrive(riding: nil)
        case .rest, .liftingForMenu:
            guard !sameFace else { return .none }
            phase = .awayForStep
            return .leave
        case .riding, .leftAtThreshold:
            // The swipe owns it until the finger lifts.
            return .none
        }
    }

    /// Nothing to name, or the map moves on its own (a pan, a zoom): it goes
    /// — but for the map's own rise under it for its menu.
    mutating func hide() -> Move {
        switch phase {
        case .hidden, .liftingForMenu: return .none
        case .awayForStep, .leftAtThreshold:
            phase = .hidden
            return .none
        case .rest, .riding:
            phase = .hidden
            return .leave
        }
    }

    /// Its menu asked for while the pill stands too low (#2948): the map
    /// rises under it first. Only from a pill at rest.
    mutating func liftStarted() -> Bool {
        guard phase == .rest else { return false }
        phase = .liftingForMenu
        return true
    }

    /// The map rested after its rise: at rest again, the menu may open.
    /// False when something else took the pill meanwhile (a step).
    mutating func liftLanded() -> Bool {
        guard phase == .liftingForMenu else { return false }
        phase = .rest
        return true
    }
}
