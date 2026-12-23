import Foundation

/// The reusable sound a post is linked to (post.v1 `audio_ref`).
///
/// The server keeps the link as sent, returns it with the post, lists the post
/// under the sound (`timeline.v1.GetAudioFeed`), and refuses a post made with
/// someone's original sound when its author does not allow it.
///
/// ⚠️ **AN ABSENT LINK SAYS NOTHING.** A post that names no sound may still play
/// one: a song burned into its video, from before posts named theirs or from the
/// author's own files.
public struct PostSoundReference: Sendable, Equatable, Hashable, Codable {
    /// Whose sound it is, for this post.
    public enum Origin: String, Sendable, Codable {
        /// Made with this post: its author's own.
        case original
        /// Taken from somewhere else: another post's sound, or a track.
        case reused
    }

    public let id: String
    public let origin: Origin

    public init(id: String, origin: Origin) {
        self.id = id
        self.origin = origin
    }
}

/// Where a reused sound comes from: the post it was made with (#3113). What a
/// post names its sound by, and what another post plays when it has no clip of
/// its own to play it from.
///
/// The server says only the sound's id, and an original sound's id is its own
/// post's (`timeline.v1.GetAudioFeed`), so the client reads that post.
public struct PostSoundOrigin: Sendable, Equatable, Codable {
    public let postID: PostID
    /// Without its "@".
    public let authorHandle: String
    /// The clip the sound is heard from.
    public let url: URL?
    public let artworkURL: URL?
    /// Whether its author lets others use it, as far as the post says.
    public let allowsReuse: Bool

    public init(postID: PostID, authorHandle: String, url: URL?, artworkURL: URL?, allowsReuse: Bool) {
        self.postID = postID
        self.authorHandle = authorHandle
        self.url = url
        self.artworkURL = artworkURL
        self.allowsReuse = allowsReuse
    }
}

/// The sound a new post is made with, as it will name it (#3113): the link it
/// sends, and where the sound comes from, so the post reads right at once.
public struct PostSoundLink: Sendable, Equatable, Codable {
    public let reference: PostSoundReference
    public let origin: PostSoundOrigin?

    public init(reference: PostSoundReference, origin: PostSoundOrigin?) {
        self.reference = reference
        self.origin = origin
    }
}
