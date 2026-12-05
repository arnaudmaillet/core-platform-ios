import CoreContracts
import CoreModels
import CoreNetworking
import Foundation

/// Posts shared in conversations (#2718), as the mock's chat serves them:
/// a message stores the post's id, and every read resolves it for the
/// READER (core-platform-backend#1003) — the post as they may see it, or
/// unavailable.
public struct MockSharedPosts: Sendable {
    /// One kind of seeded share, for the screenshots and the device check.
    public enum SeedKind: String, Sendable, CaseIterable {
        case photo
        case video
        case carousel
        case text
        case voiceText
        /// A channel's showcase (#2216), drawn as a text card (#2720).
        case showcase
        case unavailable
    }

    /// The post `postID` as `reader` may see it now.
    public let resolve: @Sendable (_ postID: String, _ reader: String) -> SharedPost
    /// The post each seeded share names: one the viewer may read for every
    /// kind the corpus holds, and a deleted one for `.unavailable`.
    public let seeds: [SeedKind: String]

    public init(
        seeds: [SeedKind: String] = [:],
        resolve: @escaping @Sendable (_ postID: String, _ reader: String) -> SharedPost
    ) {
        self.seeds = seeds
        self.resolve = resolve
    }

    /// The id the `.unavailable` seed names: a post that was deleted, so no
    /// record holds it.
    public static let deletedPostID = "post-shared-deleted"

    /// Resolved from the corpus: a post `mayRead` lets the reader see, by its
    /// record; anything else — deleted, taken down, a private author the
    /// reader doesn't follow, a block — unavailable. Only the seeded corpus:
    /// a post published this session reads as unavailable until the share
    /// sheet needs it (#2721).
    public static func corpus(
        _ dataset: MockSocialDataset,
        mayRead: @escaping @Sendable (_ postID: String, _ reader: String) -> Bool,
        areFriends: @escaping @Sendable (_ reader: String, _ author: String) -> Bool
    ) -> MockSharedPosts {
        let showcases = dataset.channelShowcases()
        let resolve: @Sendable (String, String) -> SharedPost = { postID, reader in
            guard let record = dataset.post(for: postID), mayRead(postID, reader),
                  let author = dataset.author(for: record.authorProfileID) else {
                return .unavailable(postID: postID)
            }
            let chip = SharedPostPreview.Author(
                profileID: ProfileID(author.profileID), handle: author.handle, displayName: author.displayName,
                avatarURL: URL(string: author.avatarURL),
                isFriend: author.profileID != reader && areFriends(reader, author.profileID)
            )
            let shown = content(of: record, in: dataset, showcases: showcases)
            let published = Date(timeIntervalSince1970: TimeInterval(record.publishedAtMS) / 1000)
            return .available(SharedPostPreview(postID: postID, author: chip, content: shown, publishedAt: published))
        }
        let viewer = MockSocialDataset.viewerProfileID
        var seeds: [SeedKind: String] = [.unavailable: deletedPostID]
        for record in dataset.posts where record.authorProfileID != viewer && record.parentID.isEmpty {
            guard mayRead(record.postID, viewer), let kind = seedKind(of: record, in: dataset, showcases: showcases),
                  seeds[kind] == nil else { continue }
            seeds[kind] = record.postID
            if seeds.count == SeedKind.allCases.count { break }
        }
        return MockSharedPosts(seeds: seeds, resolve: resolve)
    }

    /// What the bubble shows of `record`: its first page, or its opening.
    /// - Parameter showcases: the corpus's channel showcases
    ///   (`channelShowcases()`): such a post is a card with its own words.
    static func content(
        of record: MockSocialDataset.PostRecord, in dataset: MockSocialDataset,
        showcases: [String: MockSocialDataset.ChannelShowcase] = [:]
    ) -> SharedPostPreview.Content {
        guard let media = record.media else {
            let voice = dataset.seededVoice(forPostID: record.postID)?.voice
            let showcase = showcases[record.postID]
            return .text(SharedPostPreview.Text(
                excerpt: String((showcase?.text ?? record.caption).prefix(SharedPostPreview.excerptLimit)),
                hasVoice: voice != nil, isShowcase: showcase != nil, voiceDuration: voice?.duration
            ))
        }
        let isVideo = MockMediaFixtures.isVideoURL(media.url)
        let kind: SharedPostPreview.Media.Kind = !record.extraMedia.isEmpty ? .carousel : isVideo ? .video : .photo
        let cover = isVideo ? MockMediaFixtures.frameZeroURL(for: media.url) : media.url
        return .media(SharedPostPreview.Media(
            kind: kind, coverURL: URL(string: cover), pixelWidth: media.width, pixelHeight: media.height,
            duration: isVideo ? URL(string: media.url).flatMap { MockClipCatalog.shared.clip(for: $0)?.duration } : nil,
            pageCount: 1 + record.extraMedia.count
        ))
    }

    private static func seedKind(
        of record: MockSocialDataset.PostRecord, in dataset: MockSocialDataset,
        showcases: [String: MockSocialDataset.ChannelShowcase]
    ) -> SeedKind? {
        switch content(of: record, in: dataset, showcases: showcases) {
        case .media(let media):
            switch media.kind {
            case .photo: .photo
            case .video: .video
            case .carousel: .carousel
            }
        case .text(let text):
            text.excerpt.isEmpty ? nil : text.isShowcase ? .showcase : text.hasVoice ? .voiceText : .text
        }
    }
}

extension MockChatService {
    /// conv-1's seeded share lands a minute after its just-arrived reply
    /// (`justArrived`, five minutes ahead): its last message.
    static let sharedPostArrival: Int64 = -6

    /// The shares seeded in `conversationID` (#2718), behind
    /// `-chat-post-share`: in conv-0 ten — every readable kind, sent and
    /// received, for the bubble (#2720) — older than its last message; in conv-1 a text post with a voice,
    /// and a deleted post as its LAST message. The inbox rows (#2722) read a
    /// share last in conv-1 (unavailable: no tile), conv-2 (a received
    /// photo), conv-6 (the viewer's text post), conv-4 (a video, then the
    /// sender's note, which wins), Weekend hike (a member's carousel) and
    /// Print fair crew (the viewer's photo). Each a reference, resolved at
    /// every read; a note a plain text message.
    static func seededSharedPosts(
        in conversationID: String, seeds: [MockSharedPosts.SeedKind: String],
        other: String, viewer: String, now nowMs: Int64, minute: Int64
    ) -> [Chat_V1_MessageView] {
        let picks: [(kind: MockSharedPosts.SeedKind, sender: String, minutesAgo: Int64)] = switch conversationID {
        case "conv-0": [
            (.voiceText, viewer, 52), (.photo, viewer, 51), (.video, other, 50), (.carousel, viewer, 49),
            (.text, viewer, 48),
            (.photo, other, 47), (.video, viewer, 46), (.carousel, other, 45), (.text, other, 44),
            (.showcase, viewer, 43),
        ]
        case "conv-1": [(.voiceText, other, 57), (.unavailable, other, Self.sharedPostArrival)]
        case "conv-2": [(.photo, other, Self.sharedPostArrival)]
        // Under conv-6's last line (242 minutes ago): conv-3 keeps its arrival.
        case "conv-6": [(.text, viewer, 240)]
        case "conv-4": [(.video, other, Self.sharedPostArrival)]
        case "grp-hike": [(.carousel, other, 5)]
        case "grp-printfair": [(.photo, viewer, 60)]
        default: []
        }
        var note: [Chat_V1_MessageView] = []
        if conversationID == "conv-4", !picks.isEmpty {
            var view = Chat_V1_MessageView()
            view.messageID = "\(conversationID)-share-note"
            view.senderID = other
            view.contentType = .text
            view.body = "This is so you 😂"
            view.createdAtMs = nowMs - (Self.sharedPostArrival - 1) * minute
            note = [view]
        }
        return note + picks.enumerated().compactMap { index, pick in
            guard let postID = seeds[pick.kind] else { return nil }
            var view = Chat_V1_MessageView()
            view.messageID = "\(conversationID)-share-\(index)-\(pick.kind.rawValue)"
            view.senderID = pick.sender
            view.contentType = .text
            view.createdAtMs = nowMs - pick.minutesAgo * minute
            SharedPostWire.writeReference(postID, to: &view)
            return view
        }
    }

    /// `view` as `reader` reads it: a shared post's reference replaced by
    /// the post resolved for them. Every other message as stored.
    static func resolvingSharedPost(
        _ view: Chat_V1_MessageView, for reader: String, with sharedPosts: MockSharedPosts?
    ) -> Chat_V1_MessageView {
        guard case .reference(let postID) = SharedPostWire.value(in: view) else { return view }
        var resolved = view
        resolved.unknownFields = .init()
        SharedPostWire.write(sharedPosts?.resolve(postID, reader) ?? .unavailable(postID: postID), to: &resolved)
        return resolved
    }
}
