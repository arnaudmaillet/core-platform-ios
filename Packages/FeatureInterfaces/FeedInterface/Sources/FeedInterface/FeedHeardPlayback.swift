import CoreModels
import CoreVideo
import UIKit

/// What a post is heard by on the map (#2769): the one face of its top
/// three that plays with its sound is the best ranked of those that have
/// one. A text post has none (#1999); a voice post plays its voice as a
/// track (#2952), muted at launch like the rest (#2929).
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
    /// Opened, and KEPT for its face (#2926, the map's reader): what
    /// `end(opened: true)` does — the page joins the player and hears it —
    /// except that the player is not let go once the page leaves it. The map
    /// holds it for the face the reader closes home to (`FeedHeardReturn`).
    /// Nil — the default — for a playback that keeps nothing (a track): the
    /// caller then ends it as opened.
    func keepForReturn() -> (any FeedHeardReturn)?
    /// The viewer muted or unmuted the map (#2929, sound by choice): the
    /// picture plays on, the sound fades out, or back in as at a start.
    /// Read from `FeedSoundSession.isMutedByChoice`, which its owner set
    /// first.
    func soundChoiceChanged()
}

public extension FeedHeardPlayback {
    func keepForReturn() -> (any FeedHeardReturn)? { nil }
}

/// The heard face's player, kept for its face while the post it opened is
/// read (#2926): a reader opened from a map face closes home to
/// that face, and the close fades from the page's moving picture into the
/// face's — the same player the face plays on after, no reload.
@MainActor
public protocol FeedHeardReturn: AnyObject {
    /// The reader shows the opened post (true) or another one. Away, the
    /// player is parked — paused on its frame, silent, held for the face,
    /// never given back to the pool; back, the page joins it again.
    func readerShowsOpenedPost(_ shows: Bool)
    /// A close stages toward the face: the face's live picture for the card's
    /// arrival end (`ZoomArrivalLiveMediaProviding`), its player held for the
    /// flight and playing — started again here if it was let go meanwhile.
    /// Nil when the flight cannot hold it: the card keeps the face's still.
    func beginArrival() -> UIView?
    /// The picture has crossed `share` (0…1) to the face: the face's sound
    /// comes up on it, the page's goes down.
    func crossArrival(_ share: CGFloat)
    /// The close was abandoned: the reader stays, the player is parked again.
    func abandonArrival()
    /// The close landed: the face's playback, already playing and heard at
    /// full level — the face draws its frames from here, nothing restarts.
    /// Nil when no flight was begun.
    func land() -> (any FeedHeardPlayback)?
    /// Let go: no close is coming home to it.
    func release()
}
