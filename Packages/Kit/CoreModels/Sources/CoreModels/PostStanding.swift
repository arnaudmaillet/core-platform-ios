import Foundation

/// What moderation currently imposes on a post, as its AUTHOR is told (#3112).
///
/// ⚠️ THE AUTHOR ALONE. The server sends a limited or an age-gated post's state
/// to everyone who reads the post (`PostView.moderation`): keeping it from them
/// is the client's job. So it is no field of `Post`, which is cached, persisted
/// and handed from screen to screen: it lives in the viewer's store
/// (`EntityStore`), written only for the viewer's own posts
/// (`OwnPostStandingRecording`) and wiped with the viewer.
///
/// The words say what the server does, read in its source (2026-12-22):
/// - **limited** (`visibility_limit`): `GetPost` still answers everyone;
///   discovery, search and the map leave it out;
/// - **ageRestricted** (`age_gate`): not found for a guest, a 13–17 or anyone
///   signed out; search and the map, which know no reader's age, leave it out
///   for everyone;
/// - **removed** (`remove_content`): not found for anyone but its author.
public enum PostStanding: String, Sendable, Equatable, CaseIterable {
    case limited
    case ageRestricted
    case removed

    public var label: String {
        switch self {
        case .limited: "Limited reach"
        case .ageRestricted: "Adults only"
        case .removed: "Removed"
        }
    }

    /// What it changes, in one calm sentence.
    public var detail: String {
        switch self {
        case .limited:
            "People can still open it, but it isn\u{2019}t suggested, and it doesn\u{2019}t show in search or on the map."
        case .ageRestricted:
            "Only accounts cleared for mature content can see it, and it doesn\u{2019}t show in search or on the map."
        case .removed:
            "Only you can see it."
        }
    }
}

/// Where a repository reports what it read of a post's moderation (#3112). The
/// app's answer keeps it for the viewer's own posts and drops every other one.
public protocol OwnPostStandingRecording: Sendable {
    /// `standing`: nil when nothing is imposed, which takes an earlier label
    /// off: a decision reversed on appeal needs nothing else.
    func saw(_ standing: PostStanding?, of post: PostID, by author: ProfileID) async
}
