import CoreModels
import Foundation
import PostGrid

/// Who posted a map post, and when (#2925): what a face's mark,
/// the heard pill and VoiceOver say.
///
/// ⚠️ NOT ON THE PIN. `RadarPin` carries no author and no date
/// (`dev/issues/BACKEND_MAP_PIN_AUTHOR.md`): the map asks the posts
/// themselves, through the feed's `galleryPosts` — the posts the map warms
/// anyway for a tap (`prewarmVisiblePosts`), on the fleet as on the mock.
/// The day the pin carries its author, this source is the one line that
/// changes.
struct MapPostAuthor: Equatable, Sendable {
    let profileID: ProfileID
    /// The display name, or empty.
    let name: String
    let handle: String?
    let avatarURL: URL?
    let publishedAt: Date?
    /// The post's words and its voice (#2952): what a heard text post's
    /// tile shows. Empty, none.
    var caption = ""
    var voice: PostVoice?

    /// The name a short line shows: the display name's first word, else the
    /// handle (`ChatProfile.firstName`'s rule, which Maps cannot import).
    var firstName: String { Self.firstName(name: name, handle: handle) }

    /// The rule, for anyone the map names (the row's faces too, #2934).
    static func firstName(name: String, handle: String?) -> String {
        let words = name.split(whereSeparator: \.isWhitespace)
        if let first = words.first { return String(first) }
        return handle.map { $0.hasPrefix("@") ? String($0.dropFirst()) : $0 } ?? ""
    }

    /// The letter an author without an avatar wears.
    var initial: String { firstName.first.map { String($0).uppercased() } ?? "?" }

    /// The atlas key of their avatar (`MapFaceAuthorMark`): the picture's
    /// URL, or their initial.
    var avatarKey: String {
        MapFaceAuthorMark.keyPrefix + (avatarURL?.absoluteString ?? "initial:" + initial)
    }
}

/// The authors of the map's posts, asked for in batches and kept for the
/// session (#2925). Main actor: the map reads it while it draws.
@MainActor
final class MapPostAuthors {
    /// The posts' authors, by post id; absent: not known (yet).
    private(set) var known: [PostID: MapPostAuthor] = [:]
    /// Told with the posts whose author just arrived.
    var onChange: (([PostID]) -> Void)?

    private let load: ([PostID]) async -> [PostID: MapPostAuthor]
    private var asked: Set<PostID> = []
    private var pending: [PostID] = []
    private var isLoading = false
    /// The most posts asked for at once.
    static let batch = 24

    init(load: @escaping ([PostID]) async -> [PostID: MapPostAuthor]) {
        self.load = load
    }

    func author(of post: PostID) -> MapPostAuthor? {
        known[Self.base(of: post)]
    }

    /// Asks for the authors of `posts` not known or asked for yet.
    func want(_ posts: [PostID]) {
        for post in posts.map(Self.base) where !asked.contains(post) {
            asked.insert(post)
            pending.append(post)
        }
        loadNext()
    }

    /// The post's author edited its words (#3109): the face says the new ones.
    func rewriteCaption(_ caption: String, of post: PostID) {
        guard let author = known[post], author.caption != caption else { return }
        known[post]?.caption = caption
        onChange?([post])
    }

    /// What tells this source of an edited caption, held as long as it lives.
    var captionEdits: AnyObject?

    /// `-maps-mock-density`'s copies (`post#n`) are their post's.
    static func base(of post: PostID) -> PostID {
        guard let base = post.rawValue.split(separator: "#").first, base.count < post.rawValue.count else {
            return post
        }
        return PostID(String(base))
    }

    private func loadNext() {
        guard !isLoading, !pending.isEmpty else { return }
        isLoading = true
        let ids = Array(pending.prefix(Self.batch))
        pending.removeFirst(ids.count)
        Task { [weak self, load] in
            let found = await load(ids)
            guard let self else { return }
            isLoading = false
            for (id, author) in found { known[id] = author }
            if !found.isEmpty { onChange?(Array(found.keys)) }
            loadNext()
        }
    }
}

/// The authors the feed's posts carry (#2925): each post's author, name,
/// avatar and date. A post without an author is left out.
enum MapPostAuthorsOverFeed {
    static func authors(_ posts: [PostID: GalleryPost]) -> [PostID: MapPostAuthor] {
        var found: [PostID: MapPostAuthor] = [:]
        for (id, post) in posts {
            guard let profileID = post.authorID else { continue }
            found[id] = MapPostAuthor(
                profileID: profileID, name: post.authorName ?? "", handle: post.authorHandle,
                avatarURL: post.authorAvatarURL,
                publishedAt: post.publishedAtMS > 0
                    ? Date(timeIntervalSince1970: Double(post.publishedAtMS) / 1000) : nil,
                caption: post.caption, voice: post.voice
            )
        }
        return found
    }
}
