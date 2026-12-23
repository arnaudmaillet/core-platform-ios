import CoreModels
import Foundation

/// The sound a POST is set to: a named track, or the author's own "original
/// sound".
///
/// ⚠️ **A SOUND BELONGS TO A POST, NEVER TO A MEDIA** (the owner, 2026-10-28,
/// #1849). A carousel is one post and its pages are its media: it has at most
/// one sound, played across every page, pictures and clips alike, and its
/// clips play muted. `post.v1` carries it as the post's `audio_ref`
/// (`AudioReference`), which names a sound and says nothing more of it; the
/// shell may hand the feed a provider that knows its sounds
/// (`PostSoundProviding`). With nobody to ask, a sound taken from another post is
/// read from that post (`PostSoundOrigin`, #3113), and a post made of ONE clip is
/// set to that clip's own soundtrack, played from the clip; any other post has no
/// sound.
public struct PostSound: Sendable, Equatable, Identifiable {
    public let id: String
    /// The track's name. Nil for an original sound, which is named after its
    /// author instead — only the feed knows the author.
    public let title: String?
    /// Who made the track, when it is a known one.
    public let artist: String?
    /// The FULL sound, playable. It often runs longer than the clip it plays
    /// under; nil means "play the clip's own audio".
    public let previewURL: URL?
    /// A picture to stand for the sound.
    public let artworkURL: URL?
    /// How long `previewURL` runs, when known.
    public let duration: TimeInterval?
    /// What a post made with this sound names it by (`audio_ref`, #3113). Nil:
    /// nothing to link to, so the sound is not offered for a new post.
    public let audioID: String?
    /// Whether its author lets others use it (#3113). No: "Use this sound" is
    /// not offered.
    public let allowsReuse: Bool

    public init(
        id: String, title: String?, artist: String?,
        previewURL: URL?, artworkURL: URL?, duration: TimeInterval?,
        audioID: String? = nil, allowsReuse: Bool = true
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.previewURL = previewURL
        self.artworkURL = artworkURL
        self.duration = duration
        self.audioID = audioID
        self.allowsReuse = allowsReuse
    }

    /// Whether this is the author's own sound rather than a named track.
    public var isOriginal: Bool { title == nil }

    /// The sound in one line: "Original sound · @ava", "Veridis Quo · Daft Punk".
    public var name: String {
        [title ?? "Original sound", artist].compactMap { $0 }.joined(separator: " · ")
    }

    /// The same sound, an original one credited to `handle` (without its "@")
    /// when nothing credits it yet: only the feed knows whose clip it plays.
    public func credited(to handle: String) -> PostSound {
        guard isOriginal, artist == nil, !handle.isEmpty else { return self }
        return PostSound(
            id: id, title: title, artist: "@" + handle, previewURL: previewURL, artworkURL: artworkURL,
            duration: duration, audioID: audioID, allowsReuse: allowsReuse
        )
    }

    /// How a post made with this sound names it (#3113). ⚠️ Always as REUSED,
    /// the author's own included: the post that made it is another one. Nil for
    /// a sound no post can name.
    public var link: PostSoundLink? {
        guard let audioID else { return nil }
        let reference = PostSoundReference(id: audioID, origin: .reused)
        guard isOriginal, let artist else { return PostSoundLink(reference: reference, origin: nil) }
        let handle = artist.hasPrefix("@") ? String(artist.dropFirst()) : artist
        let origin = PostSoundOrigin(
            postID: PostID(audioID), authorHandle: handle, url: previewURL, artworkURL: artworkURL,
            allowsReuse: allowsReuse
        )
        return PostSoundLink(reference: reference, origin: origin)
    }
}

/// "Use this sound" (#3113): makes `sound` ready to film with, fetching it when
/// it is not on the device (`progress`, 0 to 1), and answers with what opens the
/// camera, for the caller to run once its own screen is out of the way. Throws
/// when it could not be fetched.
public typealias UseSoundAction = @MainActor (
    _ sound: PostSound, _ progress: @escaping @MainActor (Double) -> Void
) async throws -> @MainActor () -> Void

/// The posts set to a sound, as the sound page shows them: its "Popular"
/// section — only when the sound has one — and its "Recent" grid.
///
/// **THE BACKEND DECIDES WHETHER THERE IS A POPULAR SECTION** (asked for,
/// 2026-09-30): a sound used by a handful of posts has no "popular" to speak
/// of, and the page then goes from the sound straight to "Recent". An EMPTY
/// `popular` is that answer — the page never invents the section. The page
/// only decides what each section SHOWS of what it is given: the row's first
/// posts, and "Recent" without the posts that row already shows.
///
/// ⚠️ `timeline.v1.GetAudioFeed` can serve `recent` (a chronological page per
/// audio id); nothing serves `popular` yet — see `dev/BACKEND_GAPS.md` #27.
public struct PostSoundRankings: Sendable, Equatable {
    /// Most engaged first — the whole ranking "Popular"'s chevron opens; the
    /// row shows its head. EMPTY when the sound has no Popular section.
    public let popular: [PostID]
    /// Most recently published first — EVERY post that used the sound, the
    /// popular ones included (the page leaves out those its Popular row
    /// already shows).
    public let recent: [PostID]

    public init(popular: [PostID], recent: [PostID]) {
        self.popular = popular
        self.recent = recent
    }

    public static let empty = PostSoundRankings(popular: [], recent: [])

    /// Whether the backend gave the sound a Popular section.
    public var hasPopular: Bool { !popular.isEmpty }
}

/// Answers which sound a post is set to, and which posts use it.
public protocol PostSoundProviding: Sendable {
    /// The sound `postID` is set to — one per post, whatever its media: a
    /// single clip's sound, or the track a photograph, a carousel (clips
    /// included) or a text post is set to. Nil when this provider does not
    /// know one: a single-clip post is then heard with its clip's original
    /// sound; any other post has none.
    func sound(forPost postID: PostID) -> PostSound?
    /// The posts set to `sound`, most relevant first.
    func postIDs(using sound: PostSound) -> [PostID]
    /// The posts set to `sound`, ranked for each of the sound page's sections
    /// — `popular` empty when the backend gives the sound no Popular section.
    func rankings(using sound: PostSound) -> PostSoundRankings
    /// The post `sound` was first published with — the clip it was cut from,
    /// or the first post of the author it is credited to. Nil for a track
    /// that came from outside the app (a named artist's song), or when
    /// unknown. The sound page lists it first, marked "Original", when it is
    /// a media post.
    func originalPostID(of sound: PostSound) -> PostID?
}

public extension PostSoundProviding {
    func originalPostID(of sound: PostSound) -> PostID? { nil }

    /// With no ranking of its own, a provider has no Popular section to
    /// give: its one order is the "Recent" grid.
    func rankings(using sound: PostSound) -> PostSoundRankings {
        PostSoundRankings(popular: [], recent: postIDs(using: sound))
    }
}
