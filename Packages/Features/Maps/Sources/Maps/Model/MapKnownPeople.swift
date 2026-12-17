import CoreModels
import Foundation

/// The people the viewer knows on the map (#2925): whom they
/// follow, and which of those follow them back — friends. Only their posts
/// wear the author's small avatar: an unknown face tells the viewer nothing.
/// The map shows the two alike; VoiceOver and the face menu (#2928) say
/// which. Pure.
///
/// Read from the follow graph as ids (`MapRowPeopleSource.followGraph`, the
/// row's source, until backend#1000), then kept by the follows heard
/// (`FollowGraphEvents`). The viewer is in neither list: their own posts
/// wear no mark. On the fleet the graph reads empty until the map resolves
/// the viewer's id (`MapFavoritesRepository`): no marks there yet.
struct MapKnownPeople: Equatable {
    enum Relation: Equatable {
        case friend, following

        /// What the face menu's title says (#2928): "Léa · Friend".
        var title: String {
            switch self {
            case .friend: "Friend"
            case .following: "Following"
            }
        }
    }

    private(set) var following: Set<ProfileID> = []
    private(set) var followers: Set<ProfileID> = []

    /// The graph as read: it replaces what was known.
    mutating func read(_ graph: MapFollowGraph) {
        following = Set(graph.following)
        followers = graph.followers
    }

    /// A follow or an unfollow heard since.
    mutating func heard(_ change: FollowChange) {
        if change.isFollowing {
            following.insert(change.profileID)
        } else {
            following.remove(change.profileID)
        }
    }

    /// `id` to the viewer: a friend (a mutual follow), followed, or nobody
    /// they know.
    func relation(of id: ProfileID) -> Relation? {
        guard following.contains(id) else { return nil }
        return followers.contains(id) ? .friend : .following
    }
}
