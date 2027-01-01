import CoreModels
import Foundation
import MediaCore
import PostGridSeam

public extension GalleryPost {
    /// One hydrated timeline entry as a grid post — the projection every
    /// surface that draws or flies a post from a `FeedEntry` shares (For You's
    /// pages, the wallet sheet's stakes, the author's own new post, #3108), so
    /// a card and the feed it opens can never disagree about what the post is.
    init(entry: FeedEntry) {
        let attachment = entry.post.attachments.first
        let kind: Kind = switch attachment.map({ MediaKind(mimeType: $0.mimeType) }) {
        case .video: .video
        case .image: .photo
        case nil: .text
        }
        // ALL of them, in the author's order. `post.v1.PostView`
        // has always carried a repeated `attachments`; this projection
        // took `.first` and the collection died here rather than on the
        // wire. The kind above still reads the first page, because a
        // post is one thing in a filter even when it is five photos.
        self.init(
            id: entry.post.id,
            kind: kind,
            isRepost: false,
            pages: entry.post.attachments.map { attachment in
                let isVideo = MediaKind(mimeType: attachment.mimeType) == .video
                return MediaPage(
                    thumbnailURL: attachment.thumbnailURL ?? attachment.url,
                    // `url` is the stream itself, so a tile and the
                    // full-screen viewer open the same asset — see
                    // `GalleryPost.videoURL`.
                    videoURL: isVideo ? attachment.url : nil,
                    // Already 1 when the contract carried no dimensions,
                    // which reads as square and so withholds autoplay —
                    // see `GalleryPost.aspectRatio`.
                    aspectRatio: attachment.aspectRatio,
                    assetID: attachment.assetID
                )
            },
            caption: entry.post.caption,
            publishedAtMS: Int64(entry.post.publishedAt.timeIntervalSince1970 * 1000),
            // Carried so a tile tap can seed the full-screen page with
            // a COMPLETE projection; the grid renders none of it.
            authorID: entry.author.id,
            authorName: entry.author.displayName,
            authorHandle: entry.author.handle,
            authorAvatarURL: entry.author.avatarURL,
            reactionCount: entry.likeCount
        )
        // A text post's voice (#2206): the tile stays `.text`.
        voice = entry.post.voice
        // …and a showcase's card (#2216): the tile stays `.text`.
        embed = entry.post.embed
        allowsSaving = entry.post.allowsSaving
    }

    /// The same post without its media (#3174): who, when, its words and its
    /// counts — the card at the head of its comments, whose media is on
    /// screen above them already. A text post is itself.
    func withoutMedia() -> GalleryPost {
        guard kind != .text else { return self }
        var words = GalleryPost(
            id: id, kind: .text, isRepost: isRepost, pages: [], caption: caption, publishedAtMS: publishedAtMS,
            authorID: authorID, authorName: authorName, authorHandle: authorHandle, authorAvatarURL: authorAvatarURL,
            reactionCount: reactionCount, commentCount: commentCount
        )
        words.voice = voice
        words.embed = embed
        words.allowsSaving = allowsSaving
        words.shareCount = shareCount
        return words
    }

    /// A post its author has just published (#3108): nobody has liked it or
    /// commented on it yet, and the tile says 0 until the real numbers come.
    init(published entry: FeedEntry) {
        self.init(entry: entry)
        reactionCount = 0
        commentCount = 0
        shareCount = 0
    }
}
