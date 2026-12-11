import CoreGraphics

/// What the content under the finger does with a drag that way, read once at
/// the drag's start (`SwipeContent.probe`).
public enum SwipeContent: Equatable, Sendable {
    /// Nothing under the finger takes it.
    case none
    /// Content that scrolls that way and has travel left: a carousel, a
    /// shelf, a pager page, a list not at its top. A screen's edge beats it.
    case scrolls
    /// Content that owns its drag: a `HorizontalDragOwning` view, a slider, a
    /// crop surface, a row's swipe claimed through `SwipeContentClaiming`.
    /// It keeps even an edge.
    case owns
}

/// The container's side of a drag, built by the container the screen stands
/// in: the shell for a tab root, the navigation stack for a pushed screen,
/// the drawer when it is open.
public struct SwipeContext: Equatable, Sendable {
    /// Where the screen stands.
    public enum Place: Equatable, Sendable {
        case tabRoot
        case pushed
        case presented
        case drawer
    }

    /// Who carries back.
    public enum BackCarrier: Equatable, Sendable {
        /// UIKit's pops (`.nativeBack`).
        case native
        /// The screen's own close (`.ownGesture`: the hero, the slide).
        case own
    }

    /// Whether back is available now, for a pushed screen.
    public enum BackAnswer: Equatable, Sendable {
        case available(BackCarrier)
        /// Mid-transition, `.controlsOnly`, a hidden back button: the edge
        /// is held and nothing else gets it.
        case held(reason: String)
    }

    /// Whether the shell's tab switch is available, for a tab root.
    public enum TabSwitchAnswer: Equatable, Sendable {
        /// The swipe is off, something is presented, a switch is under way,
        /// or the screen is not its stack's root.
        case unavailable
        /// The steps that have a tab beside. With none that way, nothing
        /// answers and the content's own rubber band shows (Q4).
        case available(neighbours: Set<SwipeAction.Step>)
    }

    public var place: Place
    public var back: BackAnswer
    public var tabSwitch: TabSwitchAnswer
    /// The screen closes downward: presented, or full screen (an
    /// `.ownGesture` screen). Fixed rule F2.
    public var closesDownward: Bool

    public init(
        place: Place,
        back: BackAnswer = .held(reason: "nothing to go back to"),
        tabSwitch: TabSwitchAnswer = .unavailable,
        closesDownward: Bool = false
    ) {
        self.place = place
        self.back = back
        self.tabSwitch = tabSwitch
        self.closesDownward = closesDownward
    }
}

/// Who takes a drag, and the level that decided it.
public struct SwipeResolution: Equatable, Sendable {
    public enum Winner: Equatable, Sendable {
        /// The content under the finger, natively.
        case content
        /// The action; the recogniser that carries it begins.
        case action(SwipeAction.Kind)
        /// Consumed: nothing begins.
        case block(reason: String)
        /// Nothing answered: the content's own rubber band.
        case rubberBand
    }

    /// The level of the order that answered.
    public enum Level: Equatable, Sendable {
        case content
        case fixedRule
        case edgeSlot
        case interiorSlot
        case container
        case rubberBand
    }

    public var winner: Winner
    public var level: Level

    public init(winner: Winner, level: Level) {
        self.winner = winner
        self.level = level
    }
}

/// THE ONE ANSWER TO "WHO TAKES THIS DRAG" (design doc 0018): pure, asked by
/// every recogniser's begin gate, so no two of them can disagree.
///
/// The order, most specific first (the owner, 2026-12-11, Q1). The first
/// level that answers an action or a block wins:
/// 1. the system — not an input: its gate runs before any recogniser of ours;
/// 2. content that owns its drag;
/// 3. fixed rule F1: a pushed screen's leading edge is back (held → block),
///    the table not read;
/// 4. the screen's edge slot;
/// 5. content that scrolls that way;
/// 6. the screen's interior slot — an edge slot that passes through is read
///    here as its direction's (the owner's rule);
/// 7. the container: a tab root's ← and → switch tab, a pushed screen's →
///    is back, ↓ closes what closes downward (fixed rule F2), a drawer's ←
///    and → close it;
/// 8. nothing answered: the rubber band.
///
/// ⚠️ EVERY EDGE THAT ACTS BEATS A SCROLLER UNDER THE FINGER (levels 4 before
/// 5): a carousel at a pushed screen's left edge gives back's strip up, as
/// `reservesLeadingEdge` does today. Only content that owns its drag keeps
/// an edge.
public enum SwipeResolver {
    public static func resolve(
        _ slot: SwipeSlot, content: SwipeContent, screen: SwipeTable, context: SwipeContext
    ) -> SwipeResolution {
        if content == .owns {
            return SwipeResolution(winner: .content, level: .content)
        }
        if slot == .fromLeadingEdge, context.place == .pushed {
            return SwipeResolution(winner: backWinner(context.back), level: .fixedRule)
        }
        if slot.isEdge, let winner = decisive(screen[slot], context: context) {
            return SwipeResolution(winner: winner, level: .edgeSlot)
        }
        if content == .scrolls {
            return SwipeResolution(winner: .content, level: .content)
        }
        if let winner = decisive(screen[slot.interior], context: context) {
            return SwipeResolution(winner: winner, level: .interiorSlot)
        }
        if let winner = decisive(containerAnswer(for: slot, context: context), context: context) {
            return SwipeResolution(winner: winner, level: .container)
        }
        return SwipeResolution(winner: .rubberBand, level: .rubberBand)
    }

    /// The container's own answer for a drag in `slot`'s direction, each
    /// action with its equivalent: `switchTab` the tab bar, `back` the back
    /// button, `close` VoiceOver's escape.
    public static func containerAnswer(for slot: SwipeSlot, context: SwipeContext) -> SwipeAnswer {
        let direction = slot.interior
        if direction == .downward, context.closesDownward {
            return .action(SwipeAction(.close, equivalent: .accessibilityEscape))
        }
        switch (context.place, direction) {
        case (.tabRoot, .leftward):
            return .action(SwipeAction(.switchTab(.next), equivalent: .tabBar))
        case (.tabRoot, .rightward):
            return .action(SwipeAction(.switchTab(.previous), equivalent: .tabBar))
        case (.pushed, .rightward):
            switch context.back {
            case .available:
                return .action(SwipeAction(.back, equivalent: .backButton))
            case .held(let reason):
                return .block(reason: reason)
            }
        case (.drawer, .leftward), (.drawer, .rightward):
            return .action(SwipeAction(.close, equivalent: .accessibilityEscape))
        default:
            return .passThrough
        }
    }

    /// F1's winner: back, or the reason it is held.
    private static func backWinner(_ back: SwipeContext.BackAnswer) -> SwipeResolution.Winner {
        switch back {
        case .available:
            .action(.back)
        case .held(let reason):
            .block(reason: reason)
        }
    }

    /// The winner an answer makes, or nil when it passes through.
    ///
    /// ⚠️ A `switchTab` IS A REQUEST TO THE CONTAINER: unavailable (the swipe
    /// off, something presented, a switch under way), or with no tab that
    /// way, it reads as `passThrough`. So `-tab-swipe` is read in one place,
    /// the shell's context.
    private static func decisive(_ answer: SwipeAnswer, context: SwipeContext) -> SwipeResolution.Winner? {
        switch answer {
        case .passThrough:
            return nil
        case .block(let reason):
            return .block(reason: reason)
        case .action(let action):
            if case .switchTab(let step) = action.kind, !canSwitchTab(step, context: context) { return nil }
            return .action(action.kind)
        }
    }

    private static func canSwitchTab(_ step: SwipeAction.Step, context: SwipeContext) -> Bool {
        guard case .available(let neighbours) = context.tabSwitch else { return false }
        return neighbours.contains(step)
    }
}
