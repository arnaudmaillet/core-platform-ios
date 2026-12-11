import CoreModels
import CoreVideo
import UIKit

/// What a post is heard by on the map (#2769): the one face of its top
/// three that plays with its sound is the best ranked of those that have
/// one. A text post has none (#1999); a voice post is never heard unasked.
public enum FeedHeardSound: Sendable, Equatable {
    /// Its clip: its picture and its sound, from the posts' own player.
    case clip
    /// Its track: a photograph's (or a carousel's) song (#1849). The face
    /// keeps its picture.
    case track
}

/// The map's heard face (#2769): the post's own playback — the posts'
/// pool, decoder, byte cache and sound rules, no second stack — started for
/// the face of the top three that is heard, and given back the moment it
/// stops.
///
/// A `FeedPlaybackWarm` as well, so a tap on the face that plays opens the
/// post on this very player: the page joins it, its picture and sound carry
/// on, and `end(opened: true)` lets go once the page is alone on it.
@MainActor
public protocol FeedHeardPlayback: FeedPlaybackWarm {
    /// What is heard: the clip, or the track.
    var sound: FeedHeardSound { get }
    /// Each decoded frame of the clip, on the main thread, as it reaches the
    /// player's surfaces — the faces draw it in their disc. Never called for
    /// a track.
    ///
    /// ⚠️ BORROWED FROM THE PLAYER'S POOL: keep the latest and no other.
    var onFrame: ((CVPixelBuffer) -> Void)? { get set }
    /// Fades the sound to `level` (0…1) over `duration` seconds.
    func fadeSound(to level: Float, over duration: TimeInterval)
    /// A view joined to the same player, showing its picture — the hero's
    /// card flies it (a clip only). Nil for a track.
    func makeLiveView() -> UIView?
    /// Held under a cover (#2839: a sheet, Notification Centre): the picture
    /// stays on its last frame, the sound goes, the player is kept.
    func hold()
    /// A held playback plays on from where it held, its sound faded in as at
    /// a start — never cut in at full level.
    func playOn()
}
