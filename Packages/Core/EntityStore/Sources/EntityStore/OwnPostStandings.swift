import CoreModels

/// The viewer's store, as far as a post's standing goes (#3112).
public protocol PostStandingKeeping: AnyObject, Sendable {
    /// What moderation imposes on one of the VIEWER'S OWN posts; nil for
    /// nothing, for a post not read yet, and for anyone else's.
    func standing(of id: PostID) -> PostStanding?
    func setStanding(_ standing: PostStanding?, for id: PostID)
}

/// Keeps what moderation imposes on the viewer's own posts, and on no one
/// else's (#3112).
///
/// ⚠️ THE GATE IS HERE, AT THE WRITE. The server's answer carries a limited or
/// age-gated post's state to every reader. Only a post whose author is the
/// profile the viewer is acting as NOW is written, so no screen can draw
/// another person's: there is nothing to draw.
///
/// ⚠️ ASKED TWICE. A read started for one account can land after a switch to
/// another on the same device. The viewer is asked once the answer is in, and
/// again once it is written: a switch in between takes it back out. One that
/// comes later wipes the store itself (`EntityStore`, viewer-scoped).
public struct OwnPostStandings: OwnPostStandingRecording {
    private let entities: any PostStandingKeeping
    private let viewer: @Sendable () async -> ProfileID?

    /// - Parameter viewer: the profile the viewer is acting as; nil for a guest.
    public init(entities: any PostStandingKeeping, viewer: @escaping @Sendable () async -> ProfileID?) {
        self.entities = entities
        self.viewer = viewer
    }

    public func saw(_ standing: PostStanding?, of post: PostID, by author: ProfileID) async {
        // Nearly every post: nothing imposed, nothing known.
        guard standing != nil || entities.standing(of: post) != nil else { return }
        guard await viewer() == author else { return }
        entities.setStanding(standing, for: post)
        guard standing != nil, await viewer() != author else { return }
        entities.setStanding(nil, for: post)
    }
}
