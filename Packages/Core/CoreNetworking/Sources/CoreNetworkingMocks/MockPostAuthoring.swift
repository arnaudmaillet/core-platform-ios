import Connect
import CoreContracts
import CoreModels
import CoreNetworking
import Foundation

/// Mutable store of client-authored posts, shared between the authoring mock
/// (writes) and MockSocialServices (reads), so a post created this session is
/// retrievable by GetPost and appears at the top of a refreshed feed — the
/// same coherence the real services provide.
public final class MockPostStore: @unchecked Sendable {
    struct DraftRecord {
        var postID: String
        var profileID: String
        var caption: String
        var media: (url: String, width: Int, height: Int)?
        var createdAtMS: Int64
        var published: Bool
        /// The caption's voice (#2206), from the create request.
        var voice: PostVoice?
        /// A showcase's embed (#2216), from the create request: the
        /// conversation it points to, re-read for the viewer at every read
        /// (`MockSocialServices.setEmbedHydration`).
        var embed: PostEmbed? = nil
        /// The media's poster, from the create request: a clip's pin wears it.
        var thumbnailURL = ""
        /// Where the post stands on the map and at which level (#3101), its
        /// point never finer than that level. Nil: not on the map.
        var place: PostPlacePoint?
        /// The sound it was made with (`audio_ref`, #3113).
        var sound: PostSoundReference? = nil
        /// A collection's pages after the first, in the author's order.
        var extraMedia: [(url: String, width: Int, height: Int)] = []
        /// The kind it was created as, which is what every read says it is.
        var kind = Post_V1_PostKind.unspecified

        /// What the post's pin wears: its poster, else its picture; empty for
        /// a text post.
        var coverURL: String { thumbnailURL.isEmpty ? media?.url ?? "" : thumbnailURL }

        /// The place as the post itself carries it.
        var sharedLocation: Post_V1_GeoPoint? {
            place.map { place in
                var point = Post_V1_GeoPoint()
                point.lat = place.latitude
                point.lng = place.longitude
                return point
            }
        }
    }

    /// The viewer's own profile, so hydration of their authored posts resolves.
    public struct ViewerProfile: Sendable {
        public let profileID: String
        public let handle: String
        public let displayName: String
        public let avatarURL: String
        public let bio: String
        public let websiteURL: String

        public init(
            profileID: String,
            handle: String,
            displayName: String,
            avatarURL: String,
            bio: String = "",
            websiteURL: String = ""
        ) {
            self.profileID = profileID
            self.handle = handle
            self.displayName = displayName
            self.avatarURL = avatarURL
            self.bio = bio
            self.websiteURL = websiteURL
        }
    }

    public static let viewer = ViewerProfile(
        profileID: MockSocialDataset.viewerProfileID,
        handle: "you",
        displayName: "Demo Viewer",
        // A real landscape photograph, so the viewer's own profile wears a
        // band — never a flat colour (see `syntheticAvatarURL`).
        avatarURL: MockSocialDataset.syntheticViewerAvatarURL,
        bio: "Kicking the tires. Everything here is mock data. 🤖",
        websiteURL: "https://www.example.com/demo/"
    )

    private let lock = NSLock()
    private var drafts: [String: DraftRecord] = [:]
    private var publishedNewestFirst: [String] = []
    /// "profile|key" → the post that key first created, and when (#795).
    private var keyed: [String: (postID: String, atMS: Int64)] = [:]
    /// What `UpdatePost` wrote, by post (#3109): kept for the session, over the
    /// seeded posts as over the authored ones.
    private var edits: [String: PostEdit] = [:]
    /// What moderation imposes, by post (#3112); absent, nothing.
    private var moderations: [String: Post_V1_ModerationRestriction] = [:]
    /// How long a key names its first post (post.v1: 24 hours).
    static let keyWindowMS: Int64 = 24 * 60 * 60 * 1000

    public init() {}

    /// Every post created this session, published or not — what a test
    /// counts to see that a replayed CreatePost made nothing new.
    public var createdCount: Int {
        lock.withLock { drafts.count }
    }

    /// ⚠️ **A REPEATED KEY IS THE FIRST POST, NOT A SECOND (#795).** As
    /// post.v1 does: the same `idempotency_key` from the same profile within
    /// 24 hours creates nothing and answers the post the first call created.
    /// Empty: no deduplication. (The fleet's ABORTED while the first is still
    /// in flight has no window here: a mock call is answered whole.)
    func create(
        profileID: String, caption: String, media: (url: String, width: Int, height: Int)?,
        thumbnailURL: String = "", voice: PostVoice? = nil, embed: PostEmbed? = nil, place: PostPlacePoint? = nil,
        sound: PostSoundReference? = nil, extraMedia: [(url: String, width: Int, height: Int)] = [],
        kind: Post_V1_PostKind = .unspecified, idempotencyKey: String = ""
    ) -> String {
        lock.withLock {
            let nowMS = Int64(Date().timeIntervalSince1970 * 1000)
            let scope = profileID + "|" + idempotencyKey
            if !idempotencyKey.isEmpty, let first = keyed[scope], nowMS - first.atMS < Self.keyWindowMS {
                return first.postID
            }
            let postID = "post-authored-\(UUID().uuidString.prefix(8))"
            drafts[postID] = DraftRecord(
                postID: postID, profileID: profileID, caption: caption,
                media: media, createdAtMS: nowMS, published: false, voice: voice,
                embed: embed, thumbnailURL: thumbnailURL, place: place, sound: sound, extraMedia: extraMedia,
                kind: kind
            )
            if !idempotencyKey.isEmpty { keyed[scope] = (postID, nowMS) }
            return postID
        }
    }

    enum PublishOutcome { case published, notFound, alreadyPublished }

    /// A draft becomes published — once: post.v1 refuses to publish a post
    /// that already is (PST-1002), as a repeated PublishPost finds it.
    func publish(postID: String) -> PublishOutcome {
        lock.withLock {
            guard let draft = drafts[postID] else { return .notFound }
            guard !draft.published else { return .alreadyPublished }
            drafts[postID]?.published = true
            publishedNewestFirst.insert(postID, at: 0)
            return .published
        }
    }

    /// The sound a post of this session was made with (#3113).
    public func sound(ofPost postID: String) -> PostSoundReference? { record(for: postID)?.sound }

    /// This session's published posts made with the sound `audioID` names,
    /// newest first: what the sound's page lists beside the corpus's.
    public func posts(withSound audioID: String) -> [String] {
        publishedRecords.filter { $0.sound?.id == audioID }.map(\.postID)
    }

    /// How many authored posts are published — what a test counts to see
    /// that a replayed publish showed the post once.
    public var publishedCount: Int {
        lock.withLock { publishedNewestFirst.count }
    }

    func record(for postID: String) -> DraftRecord? {
        lock.withLock { drafts[postID] }
    }

    func edit(for postID: String) -> PostEdit? {
        lock.withLock { edits[postID] }
    }

    func setEdit(_ edit: PostEdit, for postID: String) {
        lock.withLock { edits[postID] = edit }
    }

    func moderation(of postID: String) -> Post_V1_ModerationRestriction {
        lock.withLock { moderations[postID] } ?? .none
    }

    /// Under a restriction, or, with `.none`, out of one: a decision reversed.
    public func setModeration(_ moderation: Post_V1_ModerationRestriction, for postID: String) {
        lock.withLock { moderations[postID] = moderation }
    }

    /// Published authored posts, newest first — prepended to the feed.
    var publishedRecords: [DraftRecord] {
        lock.withLock { publishedNewestFirst.compactMap { drafts[$0] } }
    }
}

/// Fake of the post.v1 authoring path (CreatePost draft → PublishPost).
public final class MockPostAuthoringService: @unchecked Sendable {
    /// Whether `author` may mention `profileID` (backend #656): a post
    /// mentioning anyone who doesn't take it is refused (PST-1009) and nothing
    /// is stored.
    let mayMention: @Sendable (_ author: String, _ profileID: String) -> Bool
    /// Whether `author` may use the sound `audioID` names (backend #669): a
    /// refusal is PST-1008, and nothing is stored.
    private let mayUseSound: @Sendable (_ author: String, _ audioID: String) -> Bool
    let store: MockPostStore
    /// The post `UpdatePost` names, as it is stored, whoever wrote it: the
    /// seeded posts are the social mock's. Nil: only this session's own.
    let storedPost: @Sendable (String) -> Post_V1_PostView?
    /// The cities and countries a post's place becomes at those levels.
    let areas: PostPlaceAreas

    public convenience init(store: MockPostStore) {
        self.init(store: store, mayMention: { _, _ in true })
    }

    public init(
        store: MockPostStore, areas: PostPlaceAreas = MockWorldSeed.placeAreas,
        mayMention: @escaping @Sendable (_ author: String, _ profileID: String) -> Bool,
        mayUseSound: @escaping @Sendable (_ author: String, _ audioID: String) -> Bool = { _, _ in true },
        storedPost: @escaping @Sendable (String) -> Post_V1_PostView? = { _ in nil }
    ) {
        self.areas = areas
        self.mayUseSound = mayUseSound
        self.mayMention = mayMention
        self.storedPost = storedPost
        self.store = store
    }

    public func register(on bff: MockBFF) {
        bff.register(path: "/post.v1.PostService/CreatePost") { [self] (request: Post_V1_CreatePostRequest) in
            createPost(request)
        }
        bff.register(path: "/post.v1.PostService/PublishPost") { [self] (request: Post_V1_PublishPostRequest) in
            publishPost(request)
        }
        bff.register(path: "/post.v1.PostService/UpdatePost") { [self] (request: Post_V1_UpdatePostRequest) in
            updatePost(request)
        }
    }

    private func createPost(_ request: Post_V1_CreatePostRequest) -> Result<Post_V1_CreatePostResponse, ConnectError> {
        guard !request.profileID.isEmpty else {
            return .failure(ConnectError(code: .invalidArgument, message: "profile_id required"))
        }
        if let refused = refusal(
            kind: request.kind, caption: request.caption, attachments: request.attachments, author: request.profileID
        ) {
            return .failure(refused)
        }
        let sound = request.hasAudioRef ? PostSoundWire.reference(from: request.audioRef) : nil
        if let sound, !mayUseSound(request.profileID, sound.id) {
            return .failure(ConnectError(code: .permissionDenied, message: "PST-1008: sound \(sound.id) can't be reused"))
        }
        // The key's shape, as post.v1 checks it (#795).
        if !request.idempotencyKey.isEmpty, !IdempotencyKey.isValid(request.idempotencyKey) {
            return .failure(ConnectError(code: .invalidArgument, message: "PST-9006: invalid idempotency_key"))
        }
        let pages = request.attachments.map { (url: $0.cdnURL, width: Int($0.width), height: Int($0.height)) }
        let postID = store.create(
            profileID: request.profileID, caption: request.caption, media: pages.first,
            thumbnailURL: request.attachments.first?.thumbnailURL ?? "",
            // A voice post keeps its voice (#2206): a text post, no attachment.
            voice: PostVoiceWire.voice(in: request),
            // A showcase keeps its embed (#2216), never as an attachment.
            embed: PostEmbedWire.embed(in: request),
            // Any post keeps its place, at the level it was sent with and no
            // finer, whatever point came (#3101); a neighbourhood's when the
            // request says no level (#2930, backend#1007).
            place: request.hasLocation ? areas.point(
                latitude: request.location.lat, longitude: request.location.lng,
                at: PostPlaceWire.level(in: request) ?? .standard
            ) : nil,
            sound: sound, extraMedia: Array(pages.dropFirst()), kind: request.kind,
            idempotencyKey: request.idempotencyKey
        )

        var response = Post_V1_CreatePostResponse()
        response.postID = postID
        response.profileID = request.profileID
        return .success(response)
    }

    /// Why the server refuses this caption and these attachments, on a new post
    /// and on an edit alike; nil when it takes them.
    func refusal(
        kind: Post_V1_PostKind, caption: String, attachments: [Post_V1_MediaAttachmentInput], author: String
    ) -> ConnectError? {
        if let refused = MockPostRules.refusal(kind: kind, caption: caption, attachments: attachments, author: author) {
            return refused
        }
        let mentioned = MockPostRules.mentionedProfiles(in: caption).filter { $0 != author }
        guard let refused = mentioned.first(where: { !mayMention(author, $0) }) else { return nil }
        return ConnectError(code: .permissionDenied, message: "PST-1009: \(refused) doesn't allow mentions from you")
    }

    private func publishPost(_ request: Post_V1_PublishPostRequest) -> Result<Post_V1_CommandResponse, ConnectError> {
        switch store.publish(postID: request.postID) {
        case .published: break
        case .notFound:
            return .failure(ConnectError(code: .notFound, message: "draft \(request.postID) not found"))
        case .alreadyPublished:
            // As the fleet answers it: a 409 that isn't retryable.
            return .failure(ConnectError(
                code: .alreadyExists, message: "PST-1002: post \(request.postID) is already published"
            ))
        }
        var response = Post_V1_CommandResponse()
        response.success = true
        return .success(response)
    }
}
