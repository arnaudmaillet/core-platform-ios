import Connect
import CoreContracts
import CoreModels
import CoreNetworking
import Foundation
import LaunchArguments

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
        /// When its exact place shows (#3104), in milliseconds since 1970:
        /// around its neighbourhood until then, for good at `.max`.
        var exactAtMS: Int64?

        /// What the post's pin wears: its poster, else its picture; empty for
        /// a text post.
        var coverURL: String { thumbnailURL.isEmpty ? media?.url ?? "" : thumbnailURL }

        /// The level the post shows at now.
        func level(at nowMS: Int64) -> PostPlacePrecision? {
            guard let place else { return nil }
            guard place.level == .precise, let exactAtMS, nowMS < exactAtMS else { return place.level }
            return .neighbourhood
        }

        /// The place as the post itself carries it now.
        func sharedLocation(at nowMS: Int64) -> Post_V1_GeoPoint? {
            guard let place else { return nil }
            var shown = (latitude: place.latitude, longitude: place.longitude)
            if level(at: nowMS) == .neighbourhood {
                shown = NeighbourhoodCell.centre(latitude: shown.latitude, longitude: shown.longitude)
            }
            var point = Post_V1_GeoPoint()
            point.lat = shown.latitude
            point.lng = shown.longitude
            return point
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
    /// How long a key names its first post (post.v1: 24 hours).
    static let keyWindowMS: Int64 = 24 * 60 * 60 * 1000

    /// The server's clock, and how long it holds an exact place back for its
    /// author to leave (#3104): `-mock-exact-place-delay <seconds>` shortens it.
    private let now: @Sendable () -> Date
    private let exactPlaceDelay: TimeInterval

    public init(now: @escaping @Sendable () -> Date = { Date() }, exactPlaceDelay: TimeInterval? = nil) {
        self.now = now
        self.exactPlaceDelay = exactPlaceDelay ?? LaunchArgument.mockExactPlaceDelay.doubleValue()
            ?? PostPlaceChoice.departureDelay
    }

    var nowMS: Int64 { Int64(now().timeIntervalSince1970 * 1000) }

    // MARK: - An exact place held back (#3104)

    /// When `postID` moves to its exact place; nil when nothing is held back.
    public func exactPlaceDate(of postID: String) -> Date? {
        guard let at = record(for: postID)?.exactAtMS, at != .max, at > nowMS else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(at) / 1000)
    }

    public func showExactPlace(of postID: String) {
        lock.withLock { drafts[postID]?.exactAtMS = nil }
    }

    public func keepAroundNeighbourhood(_ postID: String) {
        lock.withLock { drafts[postID]?.exactAtMS = .max }
    }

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
        holdsExactPlace: Bool = false, idempotencyKey: String = ""
    ) -> String {
        lock.withLock {
            let createdMS = nowMS
            let scope = profileID + "|" + idempotencyKey
            if !idempotencyKey.isEmpty, let first = keyed[scope], createdMS - first.atMS < Self.keyWindowMS {
                return first.postID
            }
            let postID = "post-authored-\(UUID().uuidString.prefix(8))"
            drafts[postID] = DraftRecord(
                postID: postID, profileID: profileID, caption: caption,
                media: media, createdAtMS: createdMS, published: false, voice: voice,
                embed: embed, thumbnailURL: thumbnailURL, place: place,
                exactAtMS: holdsExactPlace ? createdMS + Int64(exactPlaceDelay * 1000) : nil
            )
            if !idempotencyKey.isEmpty { keyed[scope] = (postID, createdMS) }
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

    /// How many authored posts are published — what a test counts to see
    /// that a replayed publish showed the post once.
    public var publishedCount: Int {
        lock.withLock { publishedNewestFirst.count }
    }

    func record(for postID: String) -> DraftRecord? {
        lock.withLock { drafts[postID] }
    }

    /// Published authored posts, newest first — prepended to the feed.
    var publishedRecords: [DraftRecord] {
        lock.withLock { publishedNewestFirst.compactMap { drafts[$0] } }
    }
}

/// Fake of the post.v1 authoring path (CreatePost draft → PublishPost).
public final class MockPostAuthoringService: @unchecked Sendable {
    private let store: MockPostStore

    /// Whether `author` may mention the profile a handle names (backend
    /// #656): a post mentioning anyone who doesn't take it is refused
    /// (PST-1009) and nothing is stored.
    private let mayMention: @Sendable (_ author: String, _ handle: String) -> Bool
    /// The cities and countries a post's place becomes at those levels.
    private let areas: PostPlaceAreas

    public convenience init(store: MockPostStore) {
        self.init(store: store, mayMention: { _, _ in true })
    }

    public init(
        store: MockPostStore, areas: PostPlaceAreas = MockWorldSeed.placeAreas,
        mayMention: @escaping @Sendable (_ author: String, _ handle: String) -> Bool
    ) {
        self.areas = areas
        self.mayMention = mayMention
        self.store = store
    }

    public func register(on bff: MockBFF) {
        bff.register(path: "/post.v1.PostService/CreatePost") { [self] (request: Post_V1_CreatePostRequest) in
            createPost(request)
        }
        bff.register(path: "/post.v1.PostService/PublishPost") { [self] (request: Post_V1_PublishPostRequest) in
            publishPost(request)
        }
    }

    private func createPost(_ request: Post_V1_CreatePostRequest) -> Result<Post_V1_CreatePostResponse, ConnectError> {
        guard !request.profileID.isEmpty else {
            return .failure(ConnectError(code: .invalidArgument, message: "profile_id required"))
        }
        if let refused = Self.mentionedHandles(in: request.caption).first(where: { !mayMention(request.profileID, $0) }) {
            return .failure(ConnectError(code: .permissionDenied, message: "PST-1009: @\(refused) doesn't allow mentions from you"))
        }
        // The key's shape, as post.v1 checks it (#795).
        if !request.idempotencyKey.isEmpty, !IdempotencyKey.isValid(request.idempotencyKey) {
            return .failure(ConnectError(code: .invalidArgument, message: "PST-9006: invalid idempotency_key"))
        }
        let attachment = request.attachments.first
        let media = attachment.map { (url: $0.cdnURL, width: Int($0.width), height: Int($0.height)) }
        let postID = store.create(
            profileID: request.profileID, caption: request.caption, media: media,
            thumbnailURL: attachment?.thumbnailURL ?? "",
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
            holdsExactPlace: PostPlaceWire.waitsForDeparture(in: request),
            idempotencyKey: request.idempotencyKey
        )

        var response = Post_V1_CreatePostResponse()
        response.postID = postID
        response.profileID = request.profileID
        return .success(response)
    }

    /// The `@handle`s in a caption, without the `@`.
    public static func mentionedHandles(in caption: String) -> [String] {
        var handles: [String] = []
        var scanner = caption[...]
        while let at = scanner.firstIndex(of: "@") {
            let rest = caption[caption.index(after: at)...]
            let handle = rest.prefix { $0.isLetter || $0.isNumber || $0 == "." || $0 == "_" }
            let trimmed = handle.hasSuffix(".") ? String(handle.dropLast()) : String(handle)
            if !trimmed.isEmpty { handles.append(trimmed) }
            scanner = rest
        }
        return handles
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
