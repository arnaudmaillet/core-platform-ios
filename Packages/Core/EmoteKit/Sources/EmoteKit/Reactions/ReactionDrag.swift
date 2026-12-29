import CoreGraphics
import Foundation

/// The vertical drag over the reaction rail (#3088, #3215): one line from the
/// post to the rail to the library, which the finger moves along in step,
/// both ways. Pure, so the tests read it without a finger.
///
/// ```
///   the post ── postTravel ── the rail ── panelTravel ── the library
///   presence 0                presence 1, panel 0         panel 1
/// ```
///
/// Everything here is counted in the direction the library opens
/// (`RailPlacement.Direction`): a travel is positive toward it, whichever
/// way that is on the screen.
///
/// | The finger let go | Here (`release`) |
/// |---|---|
/// | between the rail and the library, from the rail | opened past a quarter of the way, or flicked open |
/// | the same, from the library | closed under half way, or flicked back |
/// | between the post and the rail | home under half way, or flicked back |
public struct ReactionDrag: Equatable, Sendable {
    /// Where the drag stands: the library's share (1 up, 0 the rail) and the
    /// rail's presence (1 up, 0 home).
    public struct Shares: Equatable, Sendable {
        public var panel: CGFloat
        public var presence: CGFloat

        public init(panel: CGFloat, presence: CGFloat) {
            self.panel = panel
            self.presence = presence
        }
    }

    /// The share of the window's height the finger travels home.
    public static let postShare: CGFloat = 0.25
    /// The share past which a release opens the library, from the rail.
    public static let opensPast: CGFloat = 0.25
    /// A flick decides whatever the share, from this speed (points a
    /// second)…
    public static let flickVelocity: CGFloat = 600
    /// …once the finger has travelled this far, so a wobble decides nothing.
    public static let flickMinimumTravel: CGFloat = 10

    /// From the rail to the library; 0 for no library to open.
    public let panelTravel: CGFloat
    /// From the rail to the post.
    public let postTravel: CGFloat

    public init(panelTravel: CGFloat, dimension: CGFloat) {
        self.panelTravel = max(0, panelTravel)
        postTravel = max(1, dimension * Self.postShare)
    }

    /// The shares once the finger has gone `travel` points from where the
    /// drag caught `start`.
    public func shares(from start: Shares, travel: CGFloat) -> Shares {
        let place = start.presence * postTravel + start.panel * panelTravel + travel
        guard place > postTravel, panelTravel > 0 else {
            return Shares(panel: 0, presence: min(max(place / postTravel, 0), 1))
        }
        return Shares(panel: min(1, (place - postTravel) / panelTravel), presence: 1)
    }

    /// Where the release sends `shares`, the drag having caught `start` and
    /// gone `travel` points, moving at `velocity` points a second.
    public func release(_ shares: Shares, from start: Shares, travel: CGFloat, velocity: CGFloat) -> Shares {
        let flicks = abs(travel) >= Self.flickMinimumTravel
        let opens = flicks && velocity >= Self.flickVelocity
        let closes = flicks && velocity <= -Self.flickVelocity
        if shares.panel > 0 {
            let enough = start.panel < 0.5 ? Self.opensPast : 0.5
            let stays = opens || (shares.panel >= enough && !closes)
            return Shares(panel: stays ? 1 : 0, presence: 1)
        }
        let stays = opens || (shares.presence >= 0.5 && !closes)
        return Shares(panel: 0, presence: stays ? 1 : 0)
    }

    /// The finger's `velocity` as the speed of the share it drives.
    public func shareVelocity(_ velocity: CGFloat, panel: Bool) -> CGFloat {
        velocity / (panel ? max(1, panelTravel) : postTravel)
    }
}
