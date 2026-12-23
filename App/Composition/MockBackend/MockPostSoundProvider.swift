#if MOCK_BACKEND
import CoreModels
import CoreNetworkingMocks
import DesignSystem
import FeedInterface
import Foundation
import LaunchArguments

/// The mock corpus's sounds, one per POST (#1849: a sound belongs to a post,
/// never to one of its media).
///
/// - A post made of ONE real clip (`MockClipCatalog`) is set to that clip's
///   own sound: its "Original sound", heard from the clip itself (the owner's
///   "media 2" clips have no sound file, 2026-10-31).
/// - Any other post — a photograph, a carousel (its clips included), a text
///   post — is set to a song (`MockSongCatalog`) or to another clip's sound,
///   the way a post borrows a sound it did not make — most often one of a few
///   HITS (`chart`), otherwise one from the long tail.
/// - Every fifth of those has none at all, because "No audio" is a state the
///   feed has to show.
///
/// Built once from the dataset, so the answers are table lookups.
struct MockPostSoundProvider: PostSoundProviding {
    private let clips: MockClipCatalog
    private let songs: MockSongCatalog
    /// The clip id each single-clip post is heard with: its own.
    private let ownClips: [PostID: String]
    /// The sound id every other post is set to.
    private let borrowed: [PostID: String]
    /// Post ids by sound id, in the dataset's order.
    private let postsBySound: [String: [PostID]]
    /// "@handle" credited for each sound with no named artist: the author
    /// whose clip made an original sound, or who first posted with a song —
    /// who a post BORROWING it credits.
    private let creators: [String: String]
    /// The post each sound was first published with: the first post playing
    /// a clip (a borrower earlier in the dataset does not count — the sound
    /// was cut from the clip), or the first post set to a song.
    private let originals: [String: PostID]
    /// When each post was published — the "Recent" grid's order.
    private let publishedAt: [PostID: Int64]
    /// The corpus's views and likes — the "Popular" row's order. Read when a
    /// sheet opens, so a like given in the session counts.
    private let counters: MockCounterStore?
    /// The session's own posts, made with one of these sounds (#3113).
    private let authored: MockPostStore?
    /// Whether the viewer may make a post with the sound a post was made with.
    private let mayReuse: @Sendable (_ originalPostID: String) -> Bool

    init(
        clips: MockClipCatalog = .shared, songs: MockSongCatalog = .shared,
        dataset: MockSocialDataset, counters: MockCounterStore? = nil, authored: MockPostStore? = nil,
        mayReuse: @escaping @Sendable (_ originalPostID: String) -> Bool = { _ in true }
    ) {
        self.authored = authored
        self.mayReuse = mayReuse
        self.clips = clips
        self.songs = songs
        self.counters = counters
        self.publishedAt = Dictionary(
            dataset.posts.map { (PostID($0.postID), $0.publishedAtMS) }, uniquingKeysWith: { first, _ in first }
        )
        var ownClips: [PostID: String] = [:]
        var borrowed: [PostID: String] = [:]
        var postsBySound: [String: [PostID]] = [:]
        var creators: [String: String] = [:]
        var originals: [String: PostID] = [:]
        let handles = Dictionary(dataset.authors.map { ($0.profileID, $0.handle) }, uniquingKeysWith: { a, _ in a })
        for (index, post) in dataset.posts.enumerated() {
            let id = PostID(post.postID)
            let pages = ([post.media?.url] + post.extraMedia.map(\.url)).compactMap { $0 }
            // A post made of one clip IS that clip: it is heard with its sound.
            // A carousel's clips are its pages, never its sound (#1849).
            if pages.count == 1, let url = URL(string: pages[0]), let clip = clips.clip(for: url)?.id {
                ownClips[id] = clip
                postsBySound[clip, default: []].append(id)
                if originals[clip] == nil { originals[clip] = id }
                if creators[clip] == nil, let handle = handles[post.authorProfileID] {
                    creators[clip] = "@\(handle)"
                }
                continue
            }
            // ⚠️ A TEXT POST BORROWS NOTHING (#1999): it has no sound.
            guard !pages.isEmpty, index % 5 != 3 else { continue }
            guard let sound = Self.borrowedSoundID(postID: post.postID, index: index, clips: clips, songs: songs)
            else { continue }
            borrowed[id] = sound
            postsBySound[sound, default: []].append(id)
            // A song, or a RETIRED clip's sound (no post plays that clip any
            // more): the first post set to it is its original, and its author
            // the one credited.
            if sound.hasPrefix("song-") || clips.clip(id: sound)?.isRetired == true {
                if originals[sound] == nil { originals[sound] = id }
                if creators[sound] == nil, let handle = handles[post.authorProfileID] {
                    creators[sound] = "@\(handle)"
                }
            }
        }
        self.ownClips = ownClips
        self.borrowed = borrowed
        self.postsBySound = postsBySound
        self.creators = creators
        self.originals = originals
    }

    func sound(forPost postID: PostID) -> PostSound? {
        if let made = authored?.sound(ofPost: postID.rawValue) { return sound(audioID: made.id) }
        if let own = ownClips[postID], let clip = clips.clip(id: own) { return sound(clip: clip) }
        return borrowed[postID].flatMap(sound(id:))
    }

    private func sound(id: String) -> PostSound? {
        if let song = songs.song(id: id) { return sound(song: song) }
        return clips.clip(id: id).map { sound(clip: $0) }
    }

    /// What a post names `soundID` by (`audio_ref`): the post the sound was made
    /// with, as the server does; a named artist's song, no post's, by itself.
    private func audioID(of soundID: String) -> String {
        if let song = songs.song(id: soundID), song.artist != nil { return soundID }
        return originals[soundID]?.rawValue ?? soundID
    }

    /// The sound a post named, back from the post it was made with.
    private func sound(audioID: String) -> PostSound? {
        let post = PostID(audioID)
        if let own = ownClips[post] { return sound(id: own) }
        if let made = originals.first(where: { $0.value == post })?.key { return sound(id: made) }
        return sound(id: audioID)
    }

    /// The posts set to `sound`, this session's first: they are the newest.
    private func posts(setTo soundID: String) -> [PostID] {
        let made = authored?.posts(withSound: audioID(of: soundID)).map { PostID($0) } ?? []
        return made + (postsBySound[soundID] ?? [])
    }

    /// The link `postID` names (`audio_ref`, #3111): its own original sound, or
    /// one it took from somewhere else. Nil for a post with no sound.
    ///
    /// ⚠️ A clip with a TITLED sound plays a known song: it is linked to it, not
    /// said to have made it, so a reader's saved copy goes without it.
    func reference(forPost postID: String) -> PostSoundReference? {
        let id = PostID(postID)
        guard let sound = sound(forPost: id) else { return nil }
        let isItsOwn = sound.isOriginal && originals[sound.id] == id
        return PostSoundReference(id: audioID(of: sound.id), origin: isItsOwn ? .original : .reused)
    }

    /// How many posts a sound needs before the mock backend gives it a
    /// "Popular" section. Under it, "popular" among a handful of posts means
    /// nothing, and the sound page goes from the sound straight to "Recent".
    /// Ten: on the corpus the biggest hits pass (an original sound of 24
    /// posts — `-open-feed -snap-start-index 6 -snap-sound-sheet`) and the
    /// long tail does not (a sound of 7 at index 0, of 1 at index 1) — the
    /// sheet is seen in both shapes. The row shows the first eight
    /// (`SoundSheetSections.rowLimit`), the rest go to "Recent".
    static let popularThreshold = 10

    /// Most engaged first — every post, whether or not the sound has a
    /// Popular section.
    func postIDs(using sound: PostSound) -> [PostID] {
        ranked(posts(setTo: sound.id)).byEngagement
    }

    /// The sound page's two lists, as the backend would send them:
    /// - **popular**: views plus ten per like (a like is worth ten looks) —
    ///   the counters the feed itself shows — ONLY for a sound used by
    ///   `popularThreshold` posts or more; empty otherwise: no section;
    /// - **recent**: by publication date, newest first — every post, the
    ///   popular ones included (the page leaves out what its row shows).
    func rankings(using sound: PostSound) -> PostSoundRankings {
        let posts = self.posts(setTo: sound.id)
        let orders = ranked(posts)
        return PostSoundRankings(
            popular: posts.count >= Self.popularThreshold ? orders.byEngagement : [],
            recent: orders.byDate
        )
    }

    /// `posts` by engagement and by date. Ties fall back to the dataset's
    /// order.
    private func ranked(_ posts: [PostID]) -> (byEngagement: [PostID], byDate: [PostID]) {
        guard posts.count > 1 else { return (posts, posts) }
        let position = Dictionary(posts.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let engagement: [PostID: Int64] = Dictionary(posts.map { id in
            let views = counters?.viewCount(for: id.rawValue) ?? 0
            let likes = counters?.likeCount(for: id.rawValue) ?? 0
            return (id, views + 10 * likes)
        }, uniquingKeysWith: { first, _ in first })
        func sorted(_ key: (PostID) -> Int64) -> [PostID] {
            posts.sorted { key($0) != key($1) ? key($0) > key($1) : position[$0, default: 0] < position[$1, default: 0] }
        }
        // A post the corpus doesn't date was made just now.
        return (sorted { engagement[$0] ?? 0 }, sorted { publishedAt[$0] ?? .max })
    }

    /// A clip's sound is its clip's; a song is its first poster's only when
    /// the song names no artist — the one it is credited to. A named artist's
    /// song came from outside and has no original post.
    func originalPostID(of sound: PostSound) -> PostID? {
        if let song = songs.song(id: sound.id), song.artist != nil { return nil }
        return originals[sound.id]
    }

    private func sound(clip: MockClipCatalog.Clip) -> PostSound {
        PostSound(
            id: clip.id,
            title: clip.soundTitle,
            // An original sound is credited to whoever made the clip.
            artist: clip.soundArtist ?? creators[clip.id],
            // A "media 2" clip has no sound file: its sound is its own audio,
            // played from the clip's video.
            previewURL: clips.soundFileURL(clipID: clip.id) ?? clips.videoFileURL(clipID: clip.id),
            artworkURL: clips.posterFileURL(clipID: clip.id),
            duration: clip.soundDuration,
            audioID: audioID(of: clip.id), allowsReuse: mayReuse(audioID(of: clip.id))
        )
    }

    private func sound(song: MockSongCatalog.Song) -> PostSound {
        PostSound(
            id: song.id,
            title: song.title,
            artist: song.artist ?? creators[song.id],
            previewURL: Self.previewURL(of: song.id, file: songs.fileURL(songID: song.id)),
            artworkURL: nil,
            duration: song.duration,
            audioID: audioID(of: song.id), allowsReuse: mayReuse(audioID(of: song.id))
        )
    }

    private static func previewURL(of songID: String, file: URL?) -> URL? {
        #if DEBUG
        if servesRemoteSongs { return remoteSong(for: songID) }
        #endif
        return file
    }

    #if DEBUG
    /// `-sound-cache-remote`: mock songs play from a public MP3 over HTTP
    /// instead of the bundled file, so the byte cache's sound namespaces
    /// (#1068: Music & Sounds in Settings → Storage) fill in the simulator
    /// without a fleet, as `-video-cache-remote` does for clips. Each song
    /// gets its own `qa` query item, so two songs never share a cache key.
    /// Needs network.
    private static let servesRemoteSongs = DebugFlags.isOn("-sound-cache-remote")

    /// Verified with a ranged GET (206, `audio/mpeg`).
    private static let remoteSongs = [
        "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-1.mp3",
        "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-2.mp3",
        "https://www.soundhelix.com/examples/mp3/SoundHelix-Song-3.mp3"
    ]

    private static func remoteSong(for songID: String) -> URL? {
        // FNV-1a: stable across launches, unlike `Hasher`.
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in songID.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        let base: String = remoteSongs[Int(hash % UInt64(remoteSongs.count))]
        let tag: String = String(hash, radix: 16)
        return URL(string: "\(base)?qa=\(tag)")
    }
    #endif
}

// MARK: - Popularity

extension MockPostSoundProvider {
    /// The CHART a borrowing post draws from: a few sounds everybody uses,
    /// then a long tail. Percent of the borrowing posts, most popular first.
    ///
    /// Sized on the corpus (120 posts, 80 without a clip, every fifth of those
    /// silent): in the main timeline the hits land on 15, 8, 6, 5 and 4
    /// borrowers — plus, for the two clips, the clip's own post, and a few
    /// more among the just-arrived and the viewer's own posts (the top one
    /// reads "23 posts") — photographs and collections mixed, by every kind of
    /// author; text posts borrow nothing (#1999), so the counts are lower. What is left (about a third) keeps the old spread, one or two
    /// posts per sound. (Before this, no sound was used by more than two
    /// posts, and the sound sheet's first row and "View all" never showed on
    /// real mock data.)
    private static let chart: [(share: Int, sound: Hit)] = [
        (22, .clip(slot: 0)),   // clip-01's sound (a retired clip's)
        (16, .song(slot: 6)),   // "Haru Haru" · BIGBANG, a named track
        (11, .clip(slot: 2)),   // clip-03's sound (a retired clip's)
        (8, .song(slot: 11)),   // "This song drops"
        (6, .song(slot: 0)),    // "Champagne Coast (piano cover)"
    ]

    private enum Hit {
        case clip(slot: Int)
        case song(slot: Int)
    }

    /// The sound a post without a clip of its own borrows: a hit when its
    /// roll falls in the chart, else the long tail — two in three a song, one
    /// in three another clip's sound, as before.
    ///
    /// ⚠️ ROLLED ON THE POST ID with FNV-1a, not `hashValue` (seeded per
    /// launch): the same post keeps the same sound on every run, and a hit's
    /// posts are spread over the whole timeline rather than bunched in one
    /// stretch of it — so any feed's slice of the corpus meets the hits.
    static func borrowedSoundID(
        postID: String, index: Int, clips: MockClipCatalog, songs: MockSongCatalog
    ) -> String? {
        let roll = Int(fnv1a(postID) % 100)
        var ceiling = 0
        for entry in chart {
            ceiling += entry.share
            guard roll < ceiling else { continue }
            switch entry.sound {
            case .clip(let slot): return clips.borrowableClip(forSlot: slot)?.id
            case .song(let slot): return songs.song(forSlot: slot)?.id
            }
        }
        // Never a clip whose sound is its own post's alone (`soundIsUnique`).
        return index % 3 == 0
            ? clips.borrowableClip(forSlot: index / 3)?.id
            : songs.song(forSlot: index)?.id
    }

    private static func fnv1a(_ text: String) -> UInt32 {
        var hash: UInt32 = 2_166_136_261
        for byte in text.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16_777_619
        }
        return hash
    }
}
#endif
