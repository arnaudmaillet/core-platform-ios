import Foundation

/// A post shared in a conversation (#2717, #2718): the message names the
/// post, and the server resolves it for the READER when the message is read
/// (core-platform-backend#1003) — what the reader may see of it, or nothing.
///
/// - **Resolved at read time, for the reader:** a post deleted after the
///   send, or one the reader can't see elsewhere (a private author they
///   don't follow, an audience, a block), comes back `unavailable` and
///   reveals nothing — no media, no text, no author.
/// - **A message of its own:** the sender's note, when there is one, is the
///   next message, a plain text one.
public enum SharedPost: Sendable, Equatable, Hashable, Codable {
    /// The post as the reader may see it.
    case available(SharedPostPreview)
    /// Deleted, or not the reader's to see: only the id, which the bubble
    /// never shows.
    case unavailable(postID: String)

    /// The post's id, whatever the reader may see.
    public var postID: String {
        switch self {
        case .available(let preview): preview.postID
        case .unavailable(let postID): postID
        }
    }

    /// The preview, when the post is the reader's to see.
    public var preview: SharedPostPreview? {
        if case .available(let preview) = self { preview } else { nil }
    }

    /// What a surface with no bubble for it says (a quote, the inbox row,
    /// the text fallback until the bubble lands, #2720).
    public static let summary = "Shared a post"
}

/// What a conversation shows of a shared post: who wrote it and its first
/// page — the media, or the opening of its text.
public struct SharedPostPreview: Sendable, Equatable, Hashable, Codable {
    /// The post's first page, as a bubble draws it.
    public enum Content: Sendable, Equatable, Hashable, Codable {
        /// A photo, a video or a carousel: the first page's cover, a video's
        /// length, how many pages a carousel holds and its first pages.
        case media(Media)
        /// A text post: its opening lines, whether its caption is a voice
        /// (#2204), and whether it is a channel's showcase (#2216).
        case text(Text)
    }

    public struct Media: Sendable, Equatable, Hashable, Codable {
        public enum Kind: String, Sendable, Codable, CaseIterable {
            case photo
            case video
            case carousel
        }

        public let kind: Kind
        /// The first page's still: a photo, or a video's poster.
        public let coverURL: URL?
        /// The first page's pixel size, for the bubble's shape; 0 unknown.
        public let pixelWidth: Int
        public let pixelHeight: Int
        /// A video's length in seconds; nil for a photo or unknown.
        public let duration: TimeInterval?
        /// How many pages the post holds: 1 but for a carousel.
        public let pageCount: Int
        /// A carousel's first pages, in order, at most `gridPageLimit` (#2820):
        /// the bubble's grid draws one tile each. Empty: unknown (an old
        /// message, or not a carousel) — the bubble draws the cover alone.
        public let pages: [Page]

        /// The most pages a shared carousel carries: the grid's 3 × 3.
        public static let gridPageLimit = 9

        /// One page of a shared carousel, as its grid tile draws it (#2820).
        public struct Page: Sendable, Equatable, Hashable, Codable {
            public enum Kind: String, Sendable, Codable, CaseIterable {
                case photo
                case video
            }

            public let kind: Kind
            /// The page's still: a photo, or a video's poster.
            public let thumbnailURL: URL?
            /// A video page's baked preview sheet (the map's annotations wear
            /// the same, #2645), played on its grid tile (#2820, the owner
            /// 2026-12-10). Nil for a photo, and for a clip with none: the tile
            /// keeps its still.
            public let previewSheetID: String?

            public init(kind: Kind, thumbnailURL: URL?, previewSheetID: String? = nil) {
                self.kind = kind
                self.thumbnailURL = thumbnailURL
                self.previewSheetID = kind == .video ? previewSheetID : nil
            }
        }

        public init(
            kind: Kind, coverURL: URL?, pixelWidth: Int = 0, pixelHeight: Int = 0,
            duration: TimeInterval? = nil, pageCount: Int = 1, pages: [Page] = []
        ) {
            self.kind = kind
            self.coverURL = coverURL
            self.pixelWidth = pixelWidth
            self.pixelHeight = pixelHeight
            self.duration = duration
            self.pageCount = max(1, pageCount)
            self.pages = Array(pages.prefix(min(Self.gridPageLimit, max(1, pageCount))))
        }

        private enum CodingKeys: String, CodingKey {
            case kind, coverURL, pixelWidth, pixelHeight, duration, pageCount, pages
        }

        /// A preview stored before #2820 has no `pages`: it reads as unknown.
        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.init(
                kind: try container.decode(Kind.self, forKey: .kind),
                coverURL: try container.decodeIfPresent(URL.self, forKey: .coverURL),
                pixelWidth: try container.decode(Int.self, forKey: .pixelWidth),
                pixelHeight: try container.decode(Int.self, forKey: .pixelHeight),
                duration: try container.decodeIfPresent(TimeInterval.self, forKey: .duration),
                pageCount: try container.decode(Int.self, forKey: .pageCount),
                pages: try container.decodeIfPresent([Page].self, forKey: .pages) ?? []
            )
        }
    }

    public struct Text: Sendable, Equatable, Hashable, Codable {
        /// The opening of the text, already cut to what a card shows.
        public let excerpt: String
        /// The caption is a voice (#2204): the card wears the voice glyph.
        public let hasVoice: Bool
        /// A channel's showcase (#2216): drawn as the text card.
        public let isShowcase: Bool
        /// The voice's length, when it has one and it is known (#2720).
        public let voiceDuration: TimeInterval?

        public init(
            excerpt: String, hasVoice: Bool = false, isShowcase: Bool = false, voiceDuration: TimeInterval? = nil
        ) {
            self.excerpt = excerpt
            self.hasVoice = hasVoice
            self.isShowcase = isShowcase
            self.voiceDuration = hasVoice ? voiceDuration : nil
        }
    }

    /// The post's author, as the chip on the bubble shows them.
    public struct Author: Sendable, Equatable, Hashable, Codable {
        public let profileID: ProfileID
        public let handle: String
        public let displayName: String
        public let avatarURL: URL?
        /// The reader and the author follow each other (the friends mark,
        /// #2603).
        public let isFriend: Bool

        public init(profileID: ProfileID, handle: String, displayName: String, avatarURL: URL?, isFriend: Bool) {
            self.profileID = profileID
            self.handle = handle
            self.displayName = displayName
            self.avatarURL = avatarURL
            self.isFriend = isFriend
        }
    }

    public let postID: String
    public let author: Author
    public let content: Content
    /// When the post was published: a text card's author line (#2720).
    public let publishedAt: Date?

    public init(postID: String, author: Author, content: Content, publishedAt: Date? = nil) {
        self.postID = postID
        self.author = author
        self.content = content
        self.publishedAt = publishedAt
    }

    /// The longest excerpt a card carries: a few lines of a bubble.
    public static let excerptLimit = 280
}
