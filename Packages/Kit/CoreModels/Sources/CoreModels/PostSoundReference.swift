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
