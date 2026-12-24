import CoreModels
import DesignSystem
import MediaCore
import PostGrid
import Foundation
import UIKit

extension UIFont {
    func withWeight(_ weight: UIFont.Weight) -> UIFont {
        let descriptor = fontDescriptor.addingAttributes([
            .traits: [UIFontDescriptor.TraitKey.weight: weight]
        ])
        return UIFont(descriptor: descriptor, size: 0)
    }
}

/// Everything the snap feed cell renders for one post. Full-screen cells are
/// bounds-sized, so there is no precomputed geometry — just the content.
///
/// `Equatable` is load-bearing, not a convenience. The pager is a diffable data
/// source keyed by `PostID`, and a snapshot whose identifiers are unchanged
/// re-renders nothing — so a page that arrives as a projection and is later
/// replaced by the real entry needs someone to notice the CONTENT changed under
/// a stable identity. `SnapFeedViewController.render` compares models to decide
/// what to reconfigure; without this it could only compare ids, and a seeded
/// page would keep its seed for the rest of its life.
public struct FeedItemDisplayModel: Identifiable, Sendable, Equatable {
    public let id: PostID
    public let authorID: ProfileID
    public let authorName: String
    public let metaText: String // "@handle · 3m"
    /// When the post was published: what its meta line's age follows on the
    /// minute clock (#3028, `metaText(now:)`). Nil for a model built without
    /// one (tests), which keeps `metaText` as given.
    public let publishedAt: Date?
    /// The author's raw @handle, without the "@" — nil when unknown. Read
    /// where the handle itself is wanted (a follow failure's toast, #802)
    /// rather than parsed back out of `metaText`.
    public let authorHandle: String?
    public let avatarURL: URL?
    /// The author's avatar frame (#943); nil for none.
    public let avatarFrameID: String?
    public private(set) var caption: String?
    public let mediaURL: URL?
    public let mediaKind: MediaKind
    /// Poster/thumbnail; for a video it's shown under the player until the first
    /// frame is ready.
    public let thumbnailURL: URL?
    /// The media toolbar's audio attribution line ("Original sound · @handle").
    /// Derived — the BFF exposes no track metadata yet; swap for the real
    /// track title/artist once the post proto carries audio. Nil for
    /// non-video posts (the toolbar falls back to `metaText`).
    public let audioText: String?
    /// The like count at hydration time (the feed entry's snapshot; live
    /// updates supersede it via the realtime plane). Rendered by the
    /// engaged card's metrics row.
    public let likeCount: Int64
    /// The post's age as a compact relative string ("now"/"3m"/"5h"/"5d"),
    /// the design system's timestamp form (the nav pill and comment rows
    /// use the same). Rendered leading on the engaged info card's actions
    /// row. Empty only for models built outside the feed builder (tests).
    public let timestampText: String
    /// The gallery card's metric line, when the opener knew it — views,
    /// reactions, comments, each optional because absent and zero are
    /// different claims (`PostMetricLabel` hides a `nil` and renders a `0`).
    ///
    /// `nil` for a model built from a `FeedEntry`, which carries a like count
    /// and nothing else. Only a grid knows all three, so only a grid-seeded
    /// model can fill this — see `GalleryPostProjection`.
    public let cardMetrics: PostCardMetrics?
    /// Pages two and up of a COLLECTION post, empty for everything else.
    ///
    /// The head stays in `mediaURL` / `thumbnailURL` / `mediaKind` above rather
    /// than folding into an array, because everything on this page that shows
    /// ONE piece of a post reads those: the video surface, the poster, the hero
    /// landing, the media toolbar's attribution. An array would have made each
    /// of them say `.first`, which is the shape of the bug this undoes.
    ///
    /// PHOTOS only, which follows the contract's own line between `carousel`
    /// and `main_video`: a page carries one video surface, and a collection of
    /// clips would need one per page plus a playback owner per page.
    public let extraMedia: [GalleryPost.MediaPage]
    /// The head attachment's declared width / height, nil when the contract
    /// carried no dimensions.
    ///
    /// ⚠️ NOT FOLDED INTO `mediaPages`' head page, whose aspect stays the
    /// historical 1. A carousel rebuilds whenever its pages stop comparing
    /// equal, and a seeded model and a hydrated one computing this from two
    /// different sources could disagree in the last bit — resetting a viewer's
    /// carousel to page one mid-open. The page frames a single picture by this
    /// (`SnapMediaCardView.setDeclaredAspect`) until the picture can be
    /// measured, and a hero composes with it on a cold open
    /// (`SnapFeedViewController.zoomPageFraming`).
    public let headAspectRatio: Double?
    /// The caption's voice (#2206): a voice post is a TEXT post — `mediaURL`
    /// stays nil — whose caption speaks.
    public let voice: PostVoice?

    /// Whether the caption speaks: the one test a surface reads (#2206).
    public var hasVoice: Bool { voice != nil }
    /// What the post shows as a card in its caption's place (#2216): a
    /// showcase is a TEXT post — `mediaURL` stays nil.
    public let embed: PostEmbed?
    /// Whether the viewer may save its media (#3111, `Post.allowsSaving`):
    /// nil, not known, offers nothing.
    public let allowsSaving: Bool?
    /// The sound the post names, where it comes from, and whether others may
    /// use the post's own (#3113): `Post`'s, for the feed's sound rules.
    public let soundReference: PostSoundReference?
    public let soundOrigin: PostSoundOrigin?
    public let allowsSoundReuse: Bool?

    init(
        id: PostID,
        authorID: ProfileID,
        authorName: String,
        metaText: String,
        avatarURL: URL?,
        caption: String?,
        mediaURL: URL?,
        mediaKind: MediaKind,
        thumbnailURL: URL?,
        audioText: String?,
        likeCount: Int64 = 0,
        timestampText: String = "",
        cardMetrics: PostCardMetrics? = nil,
        extraMedia: [GalleryPost.MediaPage] = [],
        headAspectRatio: Double? = nil,
        authorHandle: String? = nil,
        avatarFrameID: String? = nil,
        voice: PostVoice? = nil,
        embed: PostEmbed? = nil,
        publishedAt: Date? = nil,
        allowsSaving: Bool? = nil,
        soundReference: PostSoundReference? = nil,
        soundOrigin: PostSoundOrigin? = nil,
        allowsSoundReuse: Bool? = nil
    ) {
        self.allowsSaving = allowsSaving
        self.soundReference = soundReference
        self.soundOrigin = soundOrigin
        self.allowsSoundReuse = allowsSoundReuse
        self.publishedAt = publishedAt
        self.voice = voice
        self.embed = embed
        self.avatarFrameID = avatarFrameID
        self.authorHandle = authorHandle.flatMap { $0.isEmpty ? nil : $0 }
        self.headAspectRatio = headAspectRatio.flatMap { $0 > 0 && $0.isFinite ? $0 : nil }
        self.id = id
        self.authorID = authorID
        self.authorName = authorName
        self.metaText = metaText
        self.avatarURL = avatarURL
        self.caption = caption
        self.mediaURL = mediaURL
        self.mediaKind = mediaKind
        self.thumbnailURL = thumbnailURL
        self.audioText = audioText
        self.likeCount = likeCount
        self.timestampText = timestampText
        self.cardMetrics = cardMetrics
        self.extraMedia = extraMedia
    }

    /// The same page saying `caption` (#3109): as the builder reads one, an
    /// empty caption is none.
    public func replacingCaption(_ caption: String) -> FeedItemDisplayModel {
        let trimmed = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        var copy = self
        copy.caption = trimmed.isEmpty ? nil : trimmed
        return copy
    }

    /// Every page of the post, head included — what a carousel is built from.
    public var mediaPages: [GalleryPost.MediaPage] {
        guard mediaURL != nil || thumbnailURL != nil else { return [] }
        return [GalleryPost.MediaPage(
            thumbnailURL: thumbnailURL ?? mediaURL,
            videoURL: mediaKind == .video ? mediaURL : nil
        )] + extraMedia
    }

    /// Whether this post is a collection — the only question the page's
    /// carousel asks.
    public var isCollection: Bool { !extraMedia.isEmpty }

    /// "@handle": the author's handle, or the meta line's for a model built
    /// without one; empty when there is none.
    public var handleText: String {
        if let authorHandle { return "@" + authorHandle }
        let first = metaText.components(separatedBy: " · ").first ?? ""
        return first.hasPrefix("@") ? first : ""
    }

    /// The meta line read at `now` (the minute clock's tick): the handle and
    /// the `age` of `publishedAt`, "@handle · 3m". `metaText` without a date.
    public func metaText(now: Date) -> String {
        guard let publishedAt else { return metaText }
        let age = TimeText.string(publishedAt, as: .age, now: now)
        return handleText.isEmpty ? age : "\(handleText) · \(age)"
    }

    /// The post's age alone at `now`, short ("3m") and as VoiceOver says it
    /// ("3 minutes ago"): the media page's author line (#3157). Nil without a
    /// date.
    public func age(now: Date) -> (short: String, spoken: String)? {
        publishedAt.map { (TimeText.string($0, as: .age, now: now), TimeText.spoken($0, as: .age, now: now)) }
    }

    /// The meta line as VoiceOver says it: "@handle, 3 minutes ago".
    public func spokenMetaText(now: Date) -> String {
        guard let publishedAt else { return metaText }
        let age = TimeText.spoken(publishedAt, as: .age, now: now)
        return handleText.isEmpty ? age : "\(handleText), \(age)"
    }
}

/// Builds display models from hydrated feed entries. Pure, deterministic, and
/// `Sendable`.
public struct FeedDisplayModelBuilder: Sendable {
    public init() {}

    public func build(_ entries: [FeedEntry], relativeTo now: Date) -> [FeedItemDisplayModel] {
        entries.map { build($0, now: now) }
    }

    public func build(_ entry: FeedEntry, now: Date) -> FeedItemDisplayModel {
        let trimmed = entry.post.caption.trimmingCharacters(in: .whitespacesAndNewlines)
        let attachment = entry.post.attachments.first
        let mediaKind = attachment.map { MediaKind(mimeType: $0.mimeType) } ?? .image
        return FeedItemDisplayModel(
            id: entry.post.id,
            authorID: entry.author.id,
            authorName: entry.author.displayName,
            // The meta line's age and the caption's readable one (#3028): the
            // same roles as every list and sentence, a date past a week.
            metaText: "@\(entry.author.handle) · \(TimeText.string(entry.post.publishedAt, as: .age, now: now))",
            avatarURL: entry.author.avatarURL,
            caption: trimmed.isEmpty ? nil : trimmed,
            mediaURL: attachment?.url,
            mediaKind: mediaKind,
            thumbnailURL: attachment?.thumbnailURL,
            audioText: (attachment != nil && mediaKind == .video)
                ? "Original sound · @\(entry.author.handle)" : nil,
            likeCount: entry.likeCount,
            timestampText: TimeText.string(entry.post.publishedAt, as: .spokenAge, now: now),
            // Everything after the head. `attachments` is a repeated field and
            // this builder kept only its first element — the page showed one
            // photograph of a collection and nothing said there were more.
            extraMedia: entry.post.attachments.dropFirst().map { attachment in
                GalleryPost.MediaPage(
                    thumbnailURL: attachment.thumbnailURL ?? attachment.url,
                    // ⚠️ The page's OWN stream, and it was dropped here.
                    //
                    // This mapped a thumbnail and an aspect and nothing else, so
                    // every page after the head arrived as a still whatever its
                    // MIME said — a clip on page two of a collection reached the
                    // post page as a photograph, with no badge and nothing to
                    // play. The two grid projections already carry it; this one
                    // is where the page's model is built and it did not.
                    //
                    // Routed through `MediaKind`, not a `video/` prefix: an HLS
                    // manifest declares `application/vnd.apple.mpegurl`, which a
                    // prefix test reads as a still.
                    videoURL: MediaKind(mimeType: attachment.mimeType) == .video
                        ? attachment.url : nil,
                    aspectRatio: attachment.aspectRatio
                )
            },
            // Nil for missing dimensions rather than `aspectRatio`'s 1: a
            // square is a claim, and a letterbox built on a guessed square is
            // a landing that snaps once the real picture arrives.
            headAspectRatio: attachment.flatMap {
                $0.pixelWidth > 0 && $0.pixelHeight > 0 ? $0.aspectRatio : nil
            },
            authorHandle: entry.author.handle,
            avatarFrameID: entry.author.avatarFrameID,
            voice: entry.post.voice,
            embed: entry.post.embed,
            publishedAt: entry.post.publishedAt,
            allowsSaving: entry.post.allowsSaving,
            soundReference: entry.post.soundReference,
            soundOrigin: entry.post.soundOrigin,
            allowsSoundReuse: entry.post.allowsSoundReuse
        )
    }
}
