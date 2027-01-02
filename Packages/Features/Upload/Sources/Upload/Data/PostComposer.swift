import AuthInterface
import FeedInterface
import CoreContracts
import CoreNetworking
import EntityStore
import MediaCore
import MediaPlayback
import CoreModels
import Foundation
import UIKit

/// A picked image ready to compose. Boxed so it can cross into the composer
/// actor; picked images are immutable.
public struct PickedImage: @unchecked Sendable {
    public let image: UIImage
    /// media.v1's idempotency key for this picture's upload (#795).
    ///
    /// ⚠️ **ONE PER PICTURE THE AUTHOR CHOSE, NOT ONE PER PUBLISH.** A screen
    /// that offers a retry hands the SAME key back on the retry
    /// (`PublishKeyring.uploadKey(for:edits:)`), so an upload whose answer
    /// was lost is not reserved and sent a second time.
    public let uploadKey: String

    /// A one-shot picture, with no retry to keep a key for: a key of its own.
    /// (Its own initialiser, not a defaulted parameter, so `PickedImage.init`
    /// still reads as `(UIImage) -> PickedImage` where it is passed along.)
    public init(_ image: UIImage) {
        self.init(image, uploadKey: UUID().uuidString)
    }

    public init(_ image: UIImage, uploadKey: String) {
        self.image = image
        self.uploadKey = uploadKey
    }
}

/// A picked video (a local file URL from the photo library) ready to compose.
public struct PickedVideo: Sendable, Equatable {
    public let sourceURL: URL

    /// The pieces of the clip to publish, in order, each with the rate it plays
    /// at. Empty is the whole of it, untouched.
    ///
    /// ⚠️ **SECONDS, NOT A `MediaTimeline` — AND THE BOUNDARY IS THE POINT.** A cut
    /// is an editor idea: handles, a minimum length, a stored value that can
    /// outlive the clip it was made for. None of that is the composer's
    /// business. What crosses is the answer, already resolved against the real
    /// duration, in the only unit an exporter accepts.
    ///
    /// ⚠️ **AND IT IS A LIST, WHICH IT WAS NOT.** It carried ONE range, so a
    /// timeline of several pieces could only ever publish its first — a split
    /// that looked like it worked and silently threw the rest away. The list is
    /// what makes the split safe to offer at all.
    ///
    /// Empty rather than one piece covering everything, for the reason
    /// `VideoExportPlan.segments` gives: the two are different instructions, and
    /// only empty takes the passthrough.
    public let keptPieces: [VideoExportSegment]

    /// What is drawn over the whole clip — its crop, its look and its
    /// overlays — as the editor showed it.
    public let finish: FrameFinish

    /// The author's own song under the clip, if any.
    public let soundtrack: VideoSoundtrack?

    /// The baked frames of the stickers the finish lays over the clip.
    public let artwork: (any OverlayArtwork)?

    /// media.v1's idempotency key for this clip's upload (#795). Kept across
    /// a retry for the reason `PickedImage.uploadKey` gives, and NOT compared
    /// by `==`: equality is about what is published, not which attempt it is.
    public let uploadKey: String

    /// The poster still's key: its own asset, so its own key — but derived,
    /// so a retried clip retries its poster under the same one too.
    var posterUploadKey: String { uploadKey + ".poster" }

    /// Its author asked for a copy of the film in Photos: made even when the
    /// server has all of it already (#3158).
    var isKeptByItsAuthor = false

    public init(
        sourceURL: URL, keptPieces: [VideoExportSegment] = [], finish: FrameFinish = .none,
        soundtrack: VideoSoundtrack? = nil, artwork: (any OverlayArtwork)? = nil,
        uploadKey: String = UUID().uuidString
    ) {
        self.uploadKey = uploadKey
        self.sourceURL = sourceURL
        self.keptPieces = keptPieces
        self.finish = finish
        self.soundtrack = soundtrack
        self.artwork = artwork
    }

    /// ⚠️ **THE ARTWORK IS NOT COMPARED.** It is a cache of pictures baked from
    /// the sticker identifiers the finish already names; two clips with equal
    /// finishes show the same stickers.
    public static func == (lhs: PickedVideo, rhs: PickedVideo) -> Bool {
        lhs.sourceURL == rhs.sourceURL && lhs.keptPieces == rhs.keptPieces
            && lhs.finish == rhs.finish && lhs.soundtrack == rhs.soundtrack
    }

    /// The export this clip asks for.
    ///
    /// ⚠️ **EVERY FIELD, OR THE PUBLISHED FILM IS NOT THE ONE WATCHED.** This
    /// crossed with the pieces alone: a whole-clip look, a crop, the text and
    /// the song were all shown in the editor and published as if never made.
    var plan: VideoExportPlan {
        VideoExportPlan(
            sourceURL: sourceURL, segments: keptPieces, finish: finish, soundtrack: soundtrack,
            artwork: artwork
        )
    }
}

/// The media attached to a compose draft.
public enum ComposeMedia: Sendable {
    case image(PickedImage)
    case video(PickedVideo)
}

public enum ComposeError: Error, Equatable, Sendable {
    case notAuthenticated
    case noViewerProfile
    case emptyPost
    /// The media could not be prepared or uploaded. `failure` keeps WHY an
    /// upload failed (#794); nil when it never reached the network.
    case media(String, failure: NetworkFailure? = nil)
    /// A video that can not be uploaded as it is, with what to do about it
    /// (#3114). Posting it again changes nothing.
    case videoRefused(String)
    /// PST-1009: someone the post mentions doesn't allow mentions from the
    /// author ("Who Can Mention", #397). Nothing was created.
    case mentionRefused
    /// PST-1008: the author of the sound the post names doesn't let others use
    /// it (#3113). Nothing was created.
    case soundRefused
    /// More photos and videos, or more words, than a post can hold
    /// (`PostRules`), in words for the author. Nothing was sent.
    case overLimit(String)
    /// A post.v1 / profile.v1 call failed. `failure` keeps WHY (#794):
    /// offline, a timeout, a refusal, a server fault. Defaulted, so every
    /// `.transport("…")` still builds and every `case .transport:` matches.
    case transport(String, failure: NetworkFailure? = nil)
    /// CreatePost or PublishPost went out and its answer never came back: a
    /// timeout, or a connection lost mid-request (#794).
    ///
    /// ⚠️ THE POST MAY EXIST, so the author is told to look first, not to
    /// try again. CreatePost now carries the screen's key (#795), so a retry
    /// of the same post from the same screen is answered with the post that
    /// exists; but PublishPost has none and keys live in memory only.
    /// Apart from `transport`, whose failures never reached the server.
    case unconfirmed(String, failure: NetworkFailure? = nil)
}

extension ComposeError: NetworkFailureCarrying {
    public var networkFailure: NetworkFailure? {
        switch self {
        case .media(_, let failure), .transport(_, let failure), .unconfirmed(_, let failure): failure
        case .notAuthenticated, .noViewerProfile, .emptyPost, .mentionRefused, .videoRefused, .soundRefused,
             .overLimit: nil
        }
    }
}

extension ComposeError {
    /// What an `unconfirmed` publish says: look before posting again.
    public static let unconfirmedMessage =
        "Couldn\u{2019}t confirm your post. Check your profile before posting again."
    /// What a refused sound says: the way out is without it.
    public static let soundRefusedMessage = "This sound can't be used in other posts. Remove it to post."
}

extension ComposeError: LocalizedError {
    /// Said to the author by any screen, including those that don't import
    /// this module (the Text Post page). Only the refused mention has words
    /// of its own; the rest keep each screen's generic message.
    public var errorDescription: String? {
        switch self {
        case .mentionRefused: "Someone you mentioned doesn't allow mentions from you. Remove the mention and try again."
        case .unconfirmed: Self.unconfirmedMessage
        case .soundRefused: Self.soundRefusedMessage
        case .overLimit(let words): words
        default: nil
        }
    }
}

/// What the compose screens drive.
public protocol PostComposing: Sendable {
    /// The account's profile `id`, as the author of a post it was writing
    /// (#3107): a post goes out as the profile it was made under, whoever the
    /// viewer has become since. Nil `id`: the active one. Throws when the
    /// signed-in account holds no such profile, so nothing goes out.
    func author(profile id: String?) async throws -> AuthorSummary?

    /// What `author` has posted already (#3108); nil when it could not be read.
    func earlierPosts(of author: ProfileID) async -> EarlierPosts?

    /// Runs the full media.v1 upload + post.v1 create/publish flow as `author`
    /// — one of the signed-in account's profiles; nil means its first — and,
    /// on success, publishes the new entry to the shared `ComposedPostChannel`
    /// so the feed prepends it. Returns that same entry, so a screen can show
    /// the post it just made without fetching it back. Throws on any failed
    /// step; nothing partial is broadcast.
    ///
    /// `media` in the author's order, `PostLimits.items` at most.
    ///
    /// ⚠️ **`caption` IS THE SERVER'S (#3134), HERE AND IN EVERY PUBLISH BELOW**:
    /// the people it mentions are links (`MentionText`), as the caption fields
    /// and the drafts hold it. The entry that comes back reads `@handle`.
    @discardableResult
    func publish(media: [ComposeMedia], caption: String, as author: AuthorSummary?) async throws -> FeedEntry

    /// `publish(media:caption:as:)` under the screen's `idempotencyKey` for
    /// this post (#795): minted once per publish intent and handed back by
    /// every retry of the same post — a new one when its content changes —
    /// so a CreatePost whose answer was lost is answered with the post it
    /// created instead of creating a second.
    @discardableResult
    func publish(
        media: [ComposeMedia], caption: String, as author: AuthorSummary?, idempotencyKey: String
    ) async throws -> FeedEntry

    /// The same, saying how far along it is (#1775): `progress` gets the
    /// share of the work done, 0…1 — each attachment uploaded, then the post
    /// created and published — so the screen shows the long work moving.
    @discardableResult
    func publish(
        media: [ComposeMedia], caption: String, as author: AuthorSummary?, idempotencyKey: String,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> FeedEntry

    /// The same, standing on the map as `place` says (#3100): what the
    /// author chose, or was given. And set to a sound of the app's (#3113): the
    /// link rides the create request (`audio_ref`), so the post carries the
    /// sound's own name and stands on its page. The ones above send neither.
    @discardableResult
    func publish(
        media: [ComposeMedia], caption: String, sound: PostSoundLink?, as author: AuthorSummary?, place: PostPlaceChoice,
        idempotencyKey: String, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> FeedEntry

    /// The same, going on from what an earlier try did (#3158): `memory` says
    /// which files the server has and which clips are made, and is told of each
    /// one as it is done.
    @discardableResult
    func publish(
        media: [ComposeMedia], caption: String, sound: PostSoundLink?, as author: AuthorSummary?, place: PostPlaceChoice,
        idempotencyKey: String, memory: (any PostFileMemory)?, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> FeedEntry

    /// `publishVoicePost` going on from an earlier try the same way, its
    /// recording sent under `uploadKey`.
    @discardableResult
    func publishVoicePost(
        caption: String, voice: TextPostVoice, place: PostPlaceChoice, as author: AuthorSummary?,
        idempotencyKey: String, uploadKey: String, memory: (any PostFileMemory)?
    ) async throws -> FeedEntry

    /// A voice post (#2209): `voice` uploaded as an audio asset, then a TEXT
    /// post created with it as its caption's voice and `caption` (possibly
    /// empty) as its words — no attachment, no `audio_ref` — on the map as
    /// `place` says.
    @discardableResult
    func publishVoicePost(
        caption: String, voice: TextPostVoice, place: PostPlaceChoice, as author: AuthorSummary?,
        idempotencyKey: String
    ) async throws -> FeedEntry

    /// A showcase (#2216): a TEXT post carrying `embed` — a channel's card —
    /// with `caption` above it, on the map as `place` says. No attachment,
    /// no `audio_ref`: the embed and the place ride the create request.
    @discardableResult
    func publishShowcasePost(
        caption: String, embed: PostEmbed, place: PostPlaceChoice, as author: AuthorSummary?, idempotencyKey: String
    ) async throws -> FeedEntry
}

/// What a composer that cannot send a kind of post throws: the fakes' answer.
struct PostKindUnsupported: Error {}

public extension PostComposing {
    /// Composers with no account behind them (fakes): whoever they post as.
    func author(profile id: String?) async throws -> AuthorSummary? { nil }

    /// Composers that read nothing back (fakes).
    func earlierPosts(of author: ProfileID) async -> EarlierPosts? { nil }

    /// Composers that send no voice (fakes).
    @discardableResult
    func publishVoicePost(
        caption: String, voice: TextPostVoice, place: PostPlaceChoice, as author: AuthorSummary?,
        idempotencyKey: String
    ) async throws -> FeedEntry {
        throw PostKindUnsupported()
    }

    /// Composers that send no embed (fakes).
    @discardableResult
    func publishShowcasePost(
        caption: String, embed: PostEmbed, place: PostPlaceChoice, as author: AuthorSummary?, idempotencyKey: String
    ) async throws -> FeedEntry {
        throw PostKindUnsupported()
    }

    /// Composers with no key to send (fakes): the publish as it was.
    @discardableResult
    func publish(
        media: [ComposeMedia], caption: String, as author: AuthorSummary?, idempotencyKey: String
    ) async throws -> FeedEntry {
        try await publish(media: media, caption: caption, as: author)
    }

    /// Composers with nothing to report on the way (fakes): done at the end.
    @discardableResult
    func publish(
        media: [ComposeMedia], caption: String, as author: AuthorSummary?, idempotencyKey: String,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> FeedEntry {
        let entry = try await publish(media: media, caption: caption, as: author, idempotencyKey: idempotencyKey)
        progress(1)
        return entry
    }

    /// Composers that send no place and name no sound (fakes).
    @discardableResult
    func publish(
        media: [ComposeMedia], caption: String, sound: PostSoundLink?, as author: AuthorSummary?, place: PostPlaceChoice,
        idempotencyKey: String, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> FeedEntry {
        try await publish(
            media: media, caption: caption, as: author, idempotencyKey: idempotencyKey, progress: progress
        )
    }

    /// Composers that remember nothing (fakes).
    @discardableResult
    func publish(
        media: [ComposeMedia], caption: String, sound: PostSoundLink?, as author: AuthorSummary?, place: PostPlaceChoice,
        idempotencyKey: String, memory: (any PostFileMemory)?, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> FeedEntry {
        try await publish(
            media: media, caption: caption, sound: sound, as: author, place: place, idempotencyKey: idempotencyKey,
            progress: progress
        )
    }

    /// Composers that remember nothing (fakes).
    @discardableResult
    func publishVoicePost(
        caption: String, voice: TextPostVoice, place: PostPlaceChoice, as author: AuthorSummary?,
        idempotencyKey: String, uploadKey: String, memory: (any PostFileMemory)?
    ) async throws -> FeedEntry {
        try await publishVoicePost(
            caption: caption, voice: voice, place: place, as: author, idempotencyKey: idempotencyKey
        )
    }

    /// One item, or none — what the text-post path and every caller before the
    /// carousel says. Kept so widening the requirement churned nothing.
    @discardableResult
    func publish(media: ComposeMedia?, caption: String, as author: AuthorSummary?) async throws -> FeedEntry {
        try await publish(media: media.map { [$0] } ?? [], caption: caption, as: author)
    }

    /// As the account's first profile — what every post was published as before
    /// a screen could say who its author is.
    @discardableResult
    func publish(media: ComposeMedia?, caption: String) async throws -> FeedEntry {
        try await publish(media: media, caption: caption, as: nil)
    }
}

/// Orchestrates the create-post flow end to end:
/// IssueUploadTicket → background byte upload → CommitUpload → ResolveDelivery
/// → CreatePost(draft) → PublishPost, then the optimistic local insert.
public actor PostComposer: PostComposing {
    private let postClient: any Post_V1_PostServiceClientInterface
    private let profileClient: any Profile_V1_ProfileServiceClientInterface
    private let authSession: any AuthSessionProviding
    private let imagePipeline: ImagePipeline
    private let composedChannel: ComposedPostChannel
    /// Makes and sends the pictures and the clips (#3107).
    private let mediaSender: PostMediaSender
    /// The app's posts: a new one is there, whole, before any screen hears of it.
    private let entities: any PostEntityWriting
    /// Where the author sees their new post before the server lists it: their
    /// profile and the map (#3108). Done before the post is said to be out.
    private let onPublished: @Sendable (FeedEntry) async -> Void
    /// Where a published clip goes for the author's own playback (#898).
    private let publishedVideos: PublishedVideoFiles
    private let now: @Sendable () -> Date
    /// What every post's place goes through before it is sent (#3100).
    private let places: PostPlaceGate
    /// The waits before a keyed CreatePost asks again while its first call
    /// is still in flight on the server (ABORTED, PST-1010).
    private let inFlightRetryDelays: [Duration]
    /// The short calls of a post under a key, when the network went (#3107).
    private let retry: NetworkRetry

    /// The signed-in account and every profile it holds — the set a post may be
    /// published as. Cached after the first read; refreshed once when asked to
    /// publish as a profile it does not contain (one created since).
    private var cachedAccount: (accountID: AccountID, profiles: [AuthorSummary])?
    /// Who is signed in and as which profile — the author a post takes when
    /// the screen names none. Shared with every repository (`ViewerSession`).
    private let viewer: any ViewerProviding

    public init(
        mediaClient: any Media_V1_MediaServiceClientInterface,
        postClient: any Post_V1_PostServiceClientInterface,
        profileClient: any Profile_V1_ProfileServiceClientInterface,
        authSession: any AuthSessionProviding,
        viewer: (any ViewerProviding)? = nil,
        uploadTransport: any MediaUploadTransport,
        imagePipeline: ImagePipeline,
        composedChannel: ComposedPostChannel,
        entities: any PostEntityWriting,
        onPublished: @escaping @Sendable (FeedEntry) async -> Void,
        encoder: MediaEncoder = MediaEncoder(),
        videoExporter: VideoExporter = VideoExporter(),
        posterFrame: @escaping @Sendable (ExportedVideo) async -> UIImage? = {
            await VideoExporter().posterImage(for: $0)
        },
        publishedVideos: PublishedVideoFiles,
        resolveMaxAttempts: Int = 6,
        resolvePollSeconds: Double = 1,
        now: @escaping @Sendable () -> Date = { Date() },
        inFlightRetryDelays: [Duration] = IdempotencyKey.inFlightRetryDelays,
        retry: NetworkRetry = .none,
        isMinor: @escaping @Sendable () -> Bool = { true },
        placeAreas: PostPlaceAreas = PostPlaceAreas(cities: [], country: { _, _ in nil }),
        serverKeepsPlaceLevels: Bool = false
    ) {
        self.places = PostPlaceGate(
            profileClient: profileClient, isMinor: isMinor, serverKeepsLevels: serverKeepsPlaceLevels, areas: placeAreas
        )
        self.inFlightRetryDelays = inFlightRetryDelays
        self.retry = retry
        self.postClient = postClient
        self.profileClient = profileClient
        self.authSession = authSession
        // Nil only outside the app (tests, previews): a session of its own,
        // resolving through this composer's profile client.
        self.viewer = viewer ?? ViewerSession(authSession: authSession) { [profileClient] account in
            try await AccountProfilesReader.profileIDs(ofAccount: account.rawValue, using: profileClient)
                .map { ProfileID($0) }
        }
        self.imagePipeline = imagePipeline
        self.composedChannel = composedChannel
        self.entities = entities
        self.onPublished = onPublished
        self.publishedVideos = publishedVideos
        self.mediaSender = PostMediaSender(
            encoder: encoder, videoExporter: videoExporter, posterFrame: posterFrame,
            uploader: MediaAssetUploader(
                mediaClient: mediaClient, transport: uploadTransport,
                resolveMaxAttempts: resolveMaxAttempts, resolvePollSeconds: resolvePollSeconds, retry: retry
            )
        )
        self.now = now
    }

    /// Keyless: no deduplication. The compose screens always send a key.
    @discardableResult
    public func publish(media: [ComposeMedia], caption: String, as author: AuthorSummary?) async throws -> FeedEntry {
        try await publish(media: media, caption: caption, as: author, idempotencyKey: "")
    }

    @discardableResult
    public func publish(
        media: [ComposeMedia], caption: String, as author: AuthorSummary?, idempotencyKey: String
    ) async throws -> FeedEntry {
        try await publish(media: media, caption: caption, as: author, idempotencyKey: idempotencyKey, progress: { _ in })
    }

    @discardableResult
    public func publish(
        media: [ComposeMedia], caption: String, as author: AuthorSummary?, idempotencyKey: String,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> FeedEntry {
        try await publish(
            media: media, caption: caption, sound: nil, as: author, place: .offMap, idempotencyKey: idempotencyKey,
            progress: progress
        )
    }

    @discardableResult
    public func publish(
        media: [ComposeMedia], caption: String, sound: PostSoundLink?, as author: AuthorSummary?, place: PostPlaceChoice,
        idempotencyKey: String, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> FeedEntry {
        try await publish(
            media: media, caption: caption, sound: sound, as: author, place: place, idempotencyKey: idempotencyKey,
            memory: nil, progress: progress
        )
    }

    @discardableResult
    public func publish(
        media: [ComposeMedia], caption: String, sound: PostSoundLink?, as author: AuthorSummary?, place: PostPlaceChoice,
        idempotencyKey: String, memory: (any PostFileMemory)?, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> FeedEntry {
        let trimmedCaption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !media.isEmpty || !trimmedCaption.isEmpty else {
            throw ComposeError.emptyPost
        }
        try PostRules.check(items: media.count, caption: trimmedCaption)
        let viewer = try await resolveViewer(as: author)

        // `server` is what CreatePost references (the delivery URL); `optimistic`
        // is what the feed renders right away — for video that's the local file
        // so the author's own clip plays instantly, before any network fetch.
        //
        // What is done, for the author (#1775, #3107): the media, by their
        // bytes, then the post's creation and publication.
        let landing = PostPublisher.landingShare
        let delivery = try await mediaSender.send(media, ownerID: viewer.accountID, memory: memory) { share in
            // Short of `landing` until everything is in, not only sent.
            progress(min(share, 0.99) * landing)
        }
        let sent = delivery.pieces
        progress(landing)
        var optimisticAttachments = sent.map(\.attachment)
        // Each clip's export, by its index in the carousel: what the entry
        // plays once the post is out (`keepPublishedClips`).
        let exports = Dictionary(uniqueKeysWithValues: sent.enumerated().compactMap { index, piece in
            piece.exported.map { (index, $0) }
        })

        let attachmentInputs = sent.map { makeAttachmentInput(from: $0.attachment) }
        PublishTrace.note("creating the post")
        // ⚠️ ASKED AGAIN ONLY UNDER A KEY: the server answers with the post it
        // made, never with a second one (#795).
        let created = try await (idempotencyKey.isEmpty ? NetworkRetry.none : retry).run("the post's creation") {
            // ⚠️ THE UPLOAD TOOK A WHILE, AND ITS AUTHOR MAY HAVE SIGNED OUT (#3107):
            // under another account's session, nothing is created.
            guard try await resolveAccount(refresh: false).accountID == viewer.accountID else {
                throw ComposeError.notAuthenticated
            }
            let draft = try await createDraft(
                profileID: viewer.author.id, caption: trimmedCaption, attachments: attachmentInputs, place: place,
                idempotencyKey: idempotencyKey, sound: sound?.reference, isFromBefore: delivery.isPartlyFromBefore
            )
            try await publishDraft(postID: draft.id, profileID: viewer.author.id)
            return draft
        }
        PublishTrace.note("post created and published, \(created.id.rawValue)")
        progress(1)
        keepPublishedClips(exports, in: &optimisticAttachments)

        let entry = FeedEntry(
            post: Post(
                id: created.id,
                authorID: viewer.author.id,
                caption: MentionText.shown(trimmedCaption),
                attachments: optimisticAttachments,
                publishedAt: now(),
                allowsSaving: true,
                soundReference: sound?.reference,
                soundOrigin: sound?.origin
            ).with(mapPoint: created.point),
            author: viewer.author,
            likeCount: 0
        )

        // Seed the just-picked images — and each video's poster — under their
        // CDN URLs so the feed renders them instantly, before any network fetch.
        // (The clip itself plays from the local file URL carried on the
        // optimistic attachment.)
        for piece in sent {
            if let url = piece.attachment.thumbnailURL, let face = piece.face { imagePipeline.store(face, for: url) }
        }
        await announce(entry)
        return entry
    }

    /// The post is out: every screen may show it at once (#3108), its numbers
    /// at 0 until a read brings the real ones.
    private func announce(_ entry: FeedEntry) async {
        entities.upsert([entry], tier: .recent, counts: .ifUnknown)
        entities.mergeCounts(
            [entry.post.id: PostCounts(likes: 0, comments: 0)], tier: .recent, freshness: .ifUnknown
        )
        await onPublished(entry)
        await composedChannel.publish(entry)
    }

    public func earlierPosts(of author: ProfileID) async -> EarlierPosts? {
        var request = Post_V1_ListPostsByProfileRequest()
        request.profileID = author.rawValue
        request.limit = 10
        guard let body = await postClient.listPostsByProfile(request: request, headers: [:]).message else { return nil }
        return EarlierPosts(newest: Set(body.posts.map { PostID($0.postID) }), hasMore: !body.nextToken.isEmpty)
    }

    // MARK: - Voice posts (#2209)

    public func publishVoicePost(
        caption: String, voice: TextPostVoice, place: PostPlaceChoice, as author: AuthorSummary?,
        idempotencyKey: String
    ) async throws -> FeedEntry {
        try await publishVoicePost(
            caption: caption, voice: voice, place: place, as: author, idempotencyKey: idempotencyKey,
            uploadKey: idempotencyKey + "-voice", memory: nil
        )
    }

    public func publishVoicePost(
        caption: String, voice: TextPostVoice, place: PostPlaceChoice, as author: AuthorSummary?,
        idempotencyKey: String, uploadKey: String, memory: (any PostFileMemory)?
    ) async throws -> FeedEntry {
        guard voice.duration > 0 else { throw ComposeError.emptyPost }
        let trimmedCaption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        try PostRules.check(items: 0, caption: trimmedCaption)
        let viewer = try await resolveViewer(as: author)
        let (asset, isFromBefore) = try await mediaSender.send(
            recording: voice.fileURL, key: uploadKey, ownerID: viewer.accountID, memory: memory
        )
        // A tenth of a second, as the server keeps it.
        let duration = (voice.duration * 10).rounded() / 10
        let served = PostVoice(assetID: asset.assetID, url: asset.url, duration: duration, waveform: voice.waveform)
        let created = try await createDraft(
            profileID: viewer.author.id, caption: trimmedCaption, attachments: [],
            place: place, idempotencyKey: idempotencyKey, voice: served, isFromBefore: isFromBefore
        )
        try await publishDraft(postID: created.id, profileID: viewer.author.id)
        // The author's own voice plays at once, from the take (#2209).
        let local = PostVoice(assetID: asset.assetID, url: voice.fileURL, duration: duration, waveform: voice.waveform)
        let entry = FeedEntry(
            post: Post(
                id: created.id, authorID: viewer.author.id, caption: MentionText.shown(trimmedCaption), attachments: [],
                publishedAt: now(), voice: local
            ).with(mapPoint: created.point),
            author: viewer.author,
            likeCount: 0
        )
        await announce(entry)
        return entry
    }

    // MARK: - Showcases (#2216)

    public func publishShowcasePost(
        caption: String, embed: PostEmbed, place: PostPlaceChoice, as author: AuthorSummary?, idempotencyKey: String
    ) async throws -> FeedEntry {
        // The card is the post's content: the words above it may be empty.
        let trimmedCaption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        try PostRules.check(items: 0, caption: trimmedCaption)
        let viewer = try await resolveViewer(as: author)
        let created = try await createDraft(
            profileID: viewer.author.id, caption: trimmedCaption, attachments: [],
            place: place, idempotencyKey: idempotencyKey, embed: embed
        )
        try await publishDraft(postID: created.id, profileID: viewer.author.id)
        // The card as the author's screen knew it, until the next read
        // hydrates it for whoever reads the post.
        let entry = FeedEntry(
            post: Post(
                id: created.id, authorID: viewer.author.id, caption: MentionText.shown(trimmedCaption), attachments: [],
                publishedAt: now(), embed: embed
            ).with(mapPoint: created.point),
            author: viewer.author,
            likeCount: 0
        )
        await announce(entry)
        return entry
    }

    // MARK: - Steps

    /// The post is out: each clip's export becomes what the entry plays.
    ///
    /// The optimistic entry plays the exported file itself, so the author's
    /// clip starts at once, before any fetch, and wears the poster's CDN URL
    /// so the face it asks for is the one the seed puts in the pipeline (the
    /// image path's trick). ⚠️ **MOVED, NOT LEFT IN THE TEMPORARY DIRECTORY
    /// (#898).** The export used to stay in `tmp` for good; it now goes into
    /// the device cache (`PublishedVideoFiles`), and its temporary file is
    /// gone. A clip the cache cannot take (a nearly full disk) plays from its
    /// delivery URL, and the export goes with its last copy, or with the post's
    /// stored copy when it waited there (`PostFileMemory`).
    private func keepPublishedClips(_ exports: [Int: ExportedVideo], in attachments: inout [MediaAttachment]) {
        for (index, exported) in exports where attachments.indices.contains(index) {
            let server = attachments[index]
            guard let delivery = server.url, let kept = publishedVideos.keep(exported, for: delivery) else { continue }
            attachments[index] = MediaAttachment(
                url: kept,
                thumbnailURL: server.thumbnailURL,
                mimeType: server.mimeType,
                pixelWidth: server.pixelWidth,
                pixelHeight: server.pixelHeight,
                assetID: server.assetID
            )
        }
    }

    /// ⚠️ **UNDER THE SCREEN'S KEY, SO A RETRY IS THE SAME POST (#795).**
    /// The server mints the post id; without `idempotency_key` a retry after
    /// a lost CreatePost answer created a second post. With it, a repeat from
    /// the same profile within 24 hours is answered with the post the first
    /// call created. (PublishPost carries no key; see `publishDraft` for a
    /// repeat of it.)
    ///
    /// ⚠️ **THIS ABORTED IS "NOT YET", NOT "NO".** While the first call is
    /// still in flight a repeat fails ABORTED (PST-1010,
    /// `IdempotencyKey.isInFlight`; any other ABORTED fails): it waits and asks again
    /// under the same key (`inFlightRetryDelays`), and only after the last
    /// wait fails like any other.
    private func createDraft(
        profileID: ProfileID, caption: String, attachments: [Post_V1_MediaAttachmentInput],
        place: PostPlaceChoice, idempotencyKey: String, voice: PostVoice? = nil, embed: PostEmbed? = nil,
        sound: PostSoundReference? = nil, isFromBefore: Bool = false
    ) async throws -> (id: PostID, point: PostPlacePoint?) {
        var request = Post_V1_CreatePostRequest()
        request.profileID = profileID.rawValue
        request.kind = PostRules.kind(of: attachments)
        request.caption = caption
        request.attachments = attachments
        request.idempotencyKey = IdempotencyKey.wire(idempotencyKey)
        // A voice post's voice (#2209), on the proposed field until backend
        // #994: never an attachment, never `audio_ref`.
        if let voice { PostVoiceWire.write(voice, to: &request) }
        // A showcase's embed (#2216), on the proposed field until backend
        // #995 — never an attachment.
        if let embed { PostEmbedWire.write(embed, to: &request) }
        // Where it stands on the map (#3100), whatever its kind: never finer
        // than the author's level and the ceilings above it.
        let point = await places.write(place, by: profileID, to: &request)
        // The app's own sound it is set to (#3113). ⚠️ Never a song from the
        // author's files: that one is in their video, and nobody's to claim.
        if let sound { request.audioRef = PostSoundWire.message(for: sound) }

        var waits = inFlightRetryDelays[...]
        while true {
            let response = await postClient.createPost(request: request, headers: [:])
            if IdempotencyKey.isInFlight(response.error, code: "PST-1010"), !request.idempotencyKey.isEmpty,
               let wait = waits.popFirst() {
                // A publish cancelled while it waits is a publish that failed,
                // in the feature's words.
                do { try await Task.sleep(for: wait) } catch {
                    throw ComposeError.transport("cancelled", failure: .cancelled)
                }
                continue
            }
            if (response.error?.message ?? "").contains("PST-1009") { throw ComposeError.mentionRefused }
            if (response.error?.message ?? "").contains("PST-1008") { throw ComposeError.soundRefused }
            // PST-3005: a file of an earlier try, there when the server was
            // asked and not any more. Its words don't say which one, nor always
            // its code (`IdempotencyKey.isInFlight`).
            if isFromBefore, response.error?.code == .failedPrecondition { throw PostFilesGone() }
            let body = try unwrapWrite(
                response.message, errorMessage: response.error?.message, exception: response.error?.exception,
                failure: response.error.flatMap { NetworkFailure.of($0) }
            )
            return (PostID(body.postID), point)
        }
    }

    /// ⚠️ **"ALREADY PUBLISHED" IS A SUCCESS (#795).** PublishPost carries no
    /// key: after a lost PublishPost answer, the retry's CreatePost replays
    /// the same draft — now published — and post.v1 refuses to publish it
    /// again, ALREADY_EXISTS "post … is already published" (PST-1002). That
    /// refusal says the post is up, which is all the author asked for.
    /// ("Already deleted" is ALREADY_EXISTS too, and stays a failure.)
    private func publishDraft(postID: PostID, profileID: ProfileID) async throws {
        var request = Post_V1_PublishPostRequest()
        request.postID = postID.rawValue
        request.profileID = profileID.rawValue
        let response = await postClient.publishPost(request: request, headers: [:])
        if let error = response.error, error.code == .alreadyExists,
           let message = error.message, message.contains("PST-1002") || message.contains("already published") {
            return
        }
        _ = try unwrapWrite(
            response.message, errorMessage: response.error?.message, exception: response.error?.exception,
            failure: response.error.flatMap { NetworkFailure.of($0) }
        )
    }

    /// The profile a post is published as: `author` when the account holds it,
    /// otherwise — nil — the active profile (the account's first until a switch).
    ///
    /// An author the cached list does not contain (a profile created since) is
    /// looked for once more before being refused: publishing as a profile this
    /// account does not hold is exactly what the check exists to stop.
    private func resolveViewer(as author: AuthorSummary?) async throws -> (accountID: AccountID, author: AuthorSummary) {
        var account = try await resolveAccount(refresh: false)
        guard let author else {
            let active = try? await viewer.activeProfileID()
            guard let profile = account.profiles.first(where: { $0.id == active }) ?? account.profiles.first else {
                throw ComposeError.noViewerProfile
            }
            return (account.accountID, profile)
        }
        if !account.profiles.contains(where: { $0.id == author.id }) {
            account = try await resolveAccount(refresh: true)
        }
        guard account.profiles.contains(where: { $0.id == author.id }) else {
            throw ComposeError.noViewerProfile
        }
        // The screen's own rendering of its author, verbatim: the post arrives
        // wearing exactly the face it was written under.
        return (account.accountID, author)
    }

    public func author(profile id: String?) async throws -> AuthorSummary? {
        guard let id else { return try await resolveViewer(as: nil).author }
        for refresh in [false, true] {
            let account = try await resolveAccount(refresh: refresh)
            if let author = account.profiles.first(where: { $0.id.rawValue == id }) { return author }
        }
        throw ComposeError.noViewerProfile
    }

    private func resolveAccount(refresh: Bool) async throws -> (accountID: AccountID, profiles: [AuthorSummary]) {
        guard case .authenticated(let accountID) = await authSession.currentState() else {
            throw ComposeError.notAuthenticated
        }
        // Keyed by account: after a sign-out and another sign-in, the previous
        // account's profiles must never be offered as authors.
        if !refresh, let cachedAccount, cachedAccount.accountID == accountID {
            return cachedAccount
        }
        var request = Profile_V1_ListProfilesByAccountRequest()
        request.accountID = accountID.rawValue
        let response = await profileClient.listProfilesByAccount(request: request, headers: [:])
        let body = try unwrap(
            response.message, errorMessage: response.error?.message,
            failure: response.error.flatMap { NetworkFailure.of($0) }
        )
        let profiles = body.profiles.map { profile in
            AuthorSummary(
                id: ProfileID(profile.profileID),
                handle: profile.handle,
                displayName: profile.displayName,
                avatarURL: URL(string: profile.avatarURL),
                avatarFrameID: profile.avatarFrameID.isEmpty ? nil : profile.avatarFrameID
            )
        }
        let resolved = (accountID, profiles)
        cachedAccount = resolved
        return resolved
    }

    private func makeAttachmentInput(from attachment: MediaAttachment) -> Post_V1_MediaAttachmentInput {
        var input = Post_V1_MediaAttachmentInput()
        input.cdnURL = attachment.url?.absoluteString ?? ""
        input.mimeType = attachment.mimeType
        input.width = UInt32(attachment.pixelWidth)
        input.height = UInt32(attachment.pixelHeight)
        input.thumbnailURL = attachment.thumbnailURL?.absoluteString ?? ""
        // The server ties the post to its asset (#990): the account's own
        // upload, checked server-side (PST-3005 otherwise).
        input.assetID = attachment.assetID ?? ""
        return input
    }

    /// `unwrap` for CreatePost / PublishPost: a request that went out and
    /// never got its answer — timed out, or its connection dropped mid-way
    /// (`networkConnectionLost`, which `NetworkFailure` counts as offline) —
    /// is `unconfirmed`, not a failure to retry (#794, #795). Offline before
    /// the request left (`notConnectedToInternet`...) stays `transport`.
    private func unwrapWrite<T>(
        _ message: T?, errorMessage: String?, exception: (any Error)?, failure: NetworkFailure?
    ) throws -> T {
        if message == nil, failure == .timeout || (exception as? URLError)?.code == .networkConnectionLost {
            throw ComposeError.unconfirmed(errorMessage ?? "no answer", failure: failure)
        }
        return try unwrap(message, errorMessage: errorMessage, failure: failure)
    }

    /// The answer's body, or a `transport` failure that keeps why the call
    /// failed (#794).
    private func unwrap<T>(_ message: T?, errorMessage: String?, failure: NetworkFailure?) throws -> T {
        guard let message else {
            throw ComposeError.transport(errorMessage ?? "unknown error", failure: failure)
        }
        return message
    }
}
