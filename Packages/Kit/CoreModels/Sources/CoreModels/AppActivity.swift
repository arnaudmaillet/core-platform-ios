import Foundation

/// Where the app stands, said to everything that plays (#3175): in front,
/// leaving or covered (the app switcher, Control Centre, Notification Centre,
/// Siri, an alert), or in the background.
///
/// ⚠️ EVERYTHING THAT PLAYS HOLDS AS THE APP STOPS BEING ACTIVE, at the start
/// of the swipe, not once it is over: `didEnterBackground` comes when the
/// animation is done, and the sound went on through it. A player follows this
/// and never the system's own signals, so that all of them hold on one frame
/// and none is forgotten (`PlaybackActivityGuardTests`).
///
/// ⚠️ PROCESS-WIDE ON PURPOSE (`shared`): there is one app. It holds nothing of
/// the viewer. It is fed by one reader (`AppActivityReader`, MediaPlayback), which
/// the composition root makes; without one, as in the tests, the app is active.
@MainActor
public final class AppActivity {
    public static let shared = AppActivity()

    public enum State: Equatable, Sendable {
        case active
        /// On its way out, or behind something of the system's: a glance.
        case inactive
        case background
    }

    public private(set) var state: State = .active
    public var isActive: Bool { state == .active }

    private struct Follower {
        weak var owner: AnyObject?
        let told: @MainActor (_ from: State, _ to: State) -> Void
    }

    private var followers: [Follower] = []

    public init() {}

    /// `owner` is told of each change until it goes, in the order they came.
    public func follow(_ owner: AnyObject, _ told: @escaping @MainActor (_ from: State, _ to: State) -> Void) {
        followers.removeAll { $0.owner == nil || $0.owner === owner }
        followers.append(Follower(owner: owner, told: told))
    }

    public func unfollow(_ owner: AnyObject) {
        followers.removeAll { $0.owner == nil || $0.owner === owner }
    }

    /// The reader's: the app moved to `state`.
    public func move(to state: State) {
        guard state != self.state else { return }
        let from = self.state
        self.state = state
        for follower in followers where follower.owner != nil { follower.told(from, state) }
    }
}
