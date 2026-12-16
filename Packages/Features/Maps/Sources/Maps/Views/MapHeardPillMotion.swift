import Foundation

/// The heard pill follows the swipe (#2948): it belongs to the heard face, so
/// it moves with the gesture as the faces do. The owner's device revision
/// (2026-12-15): it leaves at the START of the slide, not at the threshold,
/// and comes in progressively on the target face, with the face's own growth.
///
/// - **While the finger slides**, the step's progress as the faces show it
///   (#2931's follow: the scrub's 18 pt start is its dead zone, so a tap or
///   a jitter never reaches it) carries the pill: it dematerializes off the
///   heard face over `leaveSpan`, is invisible in between — where its words
///   become the target's — and materializes under the target face over
///   `arriveSpan`, in step with the face growing (`presence(progress:)`).
/// - **Released short**, it goes back along the faces' rewind: off the
///   target, its words the heard face's again, back on the heard face.
/// - **A step** — a committed release, a flick, the rotor, a tap on another
///   face — carries it along the faces' landing, from where it is: a flick
///   that showed nothing starts it from the heard face, whole.
/// - **The menu** (#2928) opens only from a pill at rest — away from the
///   face, the map moving first under a pill short of room
///   (`liftStarted`): the pill rides its face and keeps through the map's
///   move.
///
/// Pure: the screen feeds it the swipe and the steps
/// (`MapsViewController+MVPPill`), and plays what it answers; its ride
/// (`MapHeardPillRider`) runs the progress, frame by frame.
struct MapHeardPillMotion: Equatable {
    enum Phase: Equatable {
        /// Nothing shown: no heard post with a known author, or the map moves.
        case hidden
        /// Under the heard face, still: its menu opens.
        case rest
        /// The finger slides: the pill goes from the heard face to the
        /// target with the progress.
        case scrubbing
        /// Released short: back to the heard face along the faces' rewind.
        case rewinding
        /// A step under way: onto the new heard face along the faces'
        /// landing.
        case landing
        /// Under the heard face as the map moves for its menu (#2948): it
        /// rides the face, and the menu opens once the map rests.
        case liftingForMenu
    }

    /// What the screen plays.
    enum Move: Equatable {
        case none
        /// The ride follows the finger.
        case scrub
        /// The ride goes back to the heard face with the faces' rewind.
        case rewind
        /// The ride lands on the new heard face with the faces' landing.
        case land
        /// Leaves where it stands (the map moves; another post heard at rest).
        case leave
        /// Arrives under the heard face at rest.
        case arrive
    }

    /// Where the pill is during a step, and how much of it shows.
    struct Presence: Equatable {
        /// On the target face (its words the target's), else on the heard
        /// face it named.
        let onTarget: Bool
        /// 0 gone … 1 whole: its glass's materialize, its fade and its scale.
        let amount: Double

        static let whole = Presence(onTarget: false, amount: 1)
    }

    private(set) var phase: Phase = .hidden

    /// Over this part of the step the pill leaves the heard face: from the
    /// slide's first points past the scrub's start, gone by under a third.
    static let leaveSpan: ClosedRange<Double> = 0.02...0.3
    /// Over this part it arrives on the target, whole when the face is.
    static let arriveSpan: ClosedRange<Double> = 0.55...1
    /// Where the words change faces: between the two spans, the pill unseen.
    static let handover = (leaveSpan.upperBound + arriveSpan.lowerBound) / 2

    /// The pill at the step's `progress` as the faces show it. Pure.
    static func presence(progress: Double) -> Presence {
        guard progress >= handover else {
            return Presence(onTarget: false, amount: 1 - eased(progress, over: leaveSpan))
        }
        return Presence(onTarget: true, amount: eased(progress, over: arriveSpan))
    }

    /// `value` along `span`, 0…1, eased in and out (smoothstep).
    static func eased(_ value: Double, over span: ClosedRange<Double>) -> Double {
        let length = span.upperBound - span.lowerBound
        guard length > 0 else { return value >= span.upperBound ? 1 : 0 }
        let fraction = min(max((value - span.lowerBound) / length, 0), 1)
        return fraction * fraction * (3 - 2 * fraction)
    }

    /// Whether its menu may open (#2928): only at rest.
    var allowsMenu: Bool { phase == .rest }

    /// Whether the swipe or a step carries it (its presence follows the ride).
    var isStepping: Bool {
        switch phase {
        case .scrubbing, .rewinding, .landing: true
        case .hidden, .rest, .liftingForMenu: false
        }
    }

    /// Whether a step, a swipe or the menu's map move is under way with it.
    var isMoving: Bool { isStepping || phase == .liftingForMenu }

    /// Whether a long press on the heard face may end the ride at once and
    /// open the menu (#2948): a rewind or a landing — the finger is up, the
    /// ride runs on its own to a pill at rest; the pill settles there now
    /// (`MapHeardPillRider.settleNow`) rather than refuse the press.
    var settlesForMenu: Bool { phase == .rewinding || phase == .landing }

    /// The finger slides, at `progress` along the step (#2931's shown
    /// progress: past 1 against the rubber band). Nothing before the scrub
    /// starts.
    mutating func scrub(_ progress: Double) -> Move {
        switch phase {
        case .rest, .liftingForMenu:
            guard progress > 0 else { return .none }
            phase = .scrubbing
            return .scrub
        case .scrubbing:
            return .scrub
        case .rewinding:
            guard progress > 0 else { return .none }
            phase = .scrubbing
            return .scrub
        case .hidden, .landing:
            return .none
        }
    }

    /// ⚠️ NOTHING AIMED ANY MORE WHILE THE FINGER SLIDES (#2948, the owner's
    /// recording 2026-12-15: a pill left almost clear, no menu): under the
    /// scrub's start, or no face that way, the faces rewind
    /// (`MapFacesScene.clearScrub`) — and a finger lifted then sends no
    /// release (`MapSnappedNavigator.fingerLifted`: nothing shown). The pill
    /// rewinds with the faces; were it left scrubbing, nothing would ever
    /// end its slide: held at its last presence, no menu.
    mutating func aimLost() -> Move {
        guard phase == .scrubbing else { return .none }
        phase = .rewinding
        return .rewind
    }

    /// The finger lifted: the step goes on (`commits`), or the faces rewind.
    mutating func scrubEnded(commits: Bool) -> Move {
        switch phase {
        case .scrubbing:
            phase = commits ? .landing : .rewinding
            return commits ? .land : .rewind
        case .rest, .liftingForMenu, .rewinding:
            guard commits else { return .none }
            phase = .landing
            return .land
        case .hidden, .landing:
            return .none
        }
    }

    /// A step starts (a committed release, a flick, the rotor, a tap on
    /// another face): the pill lands with it, from where it is.
    mutating func stepStarted() -> Move {
        switch phase {
        case .landing:
            return .none
        case .hidden, .rest, .scrubbing, .rewinding, .liftingForMenu:
            phase = .landing
            return .land
        }
    }

    /// The ride came to its end: back on the heard face after a rewind, or
    /// on the new heard face after a landing (`shown`: it found the face
    /// and its words; else it waits hidden for the heard face at rest —
    /// never at rest unseen, where no menu could open from it).
    mutating func rideEnded(shown: Bool) {
        switch phase {
        case .rewinding, .landing: phase = shown ? .rest : .hidden
        case .hidden, .rest, .scrubbing, .liftingForMenu: break
        }
    }

    /// The heard face is at rest with an author to name: the pill arrives
    /// (from nothing), or stays. `sameFace` false at rest: another post is
    /// heard — it leaves, and the screen arrives it again. A step's ride
    /// owns it until it ends.
    mutating func landed(sameFace: Bool) -> Move {
        switch phase {
        case .hidden:
            phase = .rest
            return .arrive
        case .rest, .liftingForMenu:
            guard !sameFace else { return .none }
            phase = .hidden
            return .leave
        case .scrubbing, .rewinding, .landing:
            return .none
        }
    }

    /// Nothing to name, or the map moves on its own (a pan, a zoom): it goes
    /// — but for the step's own glide and the map's move for its menu.
    mutating func hide() -> Move {
        switch phase {
        case .hidden, .liftingForMenu, .scrubbing, .rewinding, .landing: return .none
        case .rest:
            phase = .hidden
            return .leave
        }
    }

    /// Its menu asked for while the pill stands short of room (#2948): the
    /// map moves under it first. Only from a pill at rest.
    mutating func liftStarted() -> Bool {
        guard phase == .rest else { return false }
        phase = .liftingForMenu
        return true
    }

    /// The map rested after its move: at rest again, the menu may open.
    /// False when something else took the pill meanwhile (a step).
    mutating func liftLanded() -> Bool {
        guard phase == .liftingForMenu else { return false }
        phase = .rest
        return true
    }
}
