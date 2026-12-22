import CoreModels
import DesignSystem
import Foundation
import MediaPlayback
import PostGrid

/// What of a post a viewer saves to Photos (#3111).
public enum PostSaveChoice: Hashable, Sendable {
    /// One of its pages, by index.
    case page(Int)
    /// Every page.
    case all
}

/// The "Save to Photos" rows a post offers this viewer, for every surface that
/// lists them: the post's share sheet and its "…" menu.
///
/// ⚠️ **ONE RULE, AND A REFUSED POST HAS NO ROW AT ALL.** The author's word
/// comes with the post (`allowsSaving`), and only a yes shows a row: a refusal
/// and an answer nobody gave look the same, like nothing. A row that said no
/// would tell a reader about a setting that is the author's business.
///
/// - One photograph or one clip: "Save to Photos".
/// - A collection: "Save this photo" (or "video") for the page in front, then
///   "Save all (5)".
/// - A text post: nothing to save.
/// - A clip served only as a stream: no row, since no file can be made of it.
public struct PostSaveOffer: Equatable, Sendable {
    public let title: String
    public let choice: PostSaveChoice

    /// The glyph every one of them wears.
    public static var symbol: String { AppSymbol.download.rawValue }

    /// - Parameters:
    ///   - allowed: `Post.allowsSaving`, nil when nobody said.
    ///   - page: the page in front of the viewer.
    public static func rows(
        allowed: Bool?, pages: [GalleryPost.MediaPage], page: Int
    ) -> [PostSaveOffer] {
        guard allowed == true, !pages.isEmpty else { return [] }
        guard pages.count > 1 else {
            return isFile(pages[0]) ? [PostSaveOffer(title: "Save to Photos", choice: .page(0))] : []
        }
        let front = min(max(page, 0), pages.count - 1)
        var rows: [PostSaveOffer] = []
        if isFile(pages[front]) {
            let kind = pages[front].videoURL == nil ? "photo" : "video"
            rows.append(PostSaveOffer(title: "Save this \(kind)", choice: .page(front)))
        }
        if pages.allSatisfy(isFile) {
            rows.append(PostSaveOffer(title: "Save all (\(pages.count))", choice: .all))
        }
        return rows
    }

    private static func isFile(_ page: GalleryPost.MediaPage) -> Bool {
        page.videoURL.map { !MediaSaver.isStream($0) } ?? (page.thumbnailURL != nil)
    }
}

/// What a save of `entry` asks of the saver, for this viewer.
enum PostSaveOrder {
    /// Why a post asked for cannot be saved after all.
    enum Refusal: Error, Equatable {
        /// Its author doesn't allow it (any more), or it has nothing to save.
        case notAllowed
    }

    /// ⚠️ **THE SOUND STAYS ONLY WHEN IT IS KNOWN TO BE THE AUTHOR'S** (#3111).
    /// A post linked to its own original sound says so; one linked to somebody
    /// else's says that; one linked to nothing says nothing, and may well carry
    /// a song burned into its video: the clip is then saved without its sound.
    /// The author's own post keeps everything, as the copy they can ask for when
    /// they publish does.
    static func make(_ choice: PostSaveChoice, of entry: FeedEntry, isOwn: Bool) throws -> MediaSaveOrder {
        guard isOwn || entry.post.allowsSaving == true else { throw Refusal.notAllowed }
        let attachments: [MediaAttachment]
        switch choice {
        case .all:
            attachments = entry.post.attachments
        case .page(let index):
            guard entry.post.attachments.indices.contains(index) else { throw Refusal.notAllowed }
            attachments = [entry.post.attachments[index]]
        }
        let pieces = try attachments.map(piece)
        guard !pieces.isEmpty else { throw Refusal.notAllowed }
        return MediaSaveOrder(
            pieces: pieces,
            credit: isOwn ? nil : MediaCredit(handle: entry.author.handle),
            keepsSound: isOwn || entry.post.soundReference?.origin == .original
        )
    }

    private static func piece(_ attachment: MediaAttachment) throws -> MediaSaveOrder.Piece {
        guard let url = attachment.url ?? attachment.thumbnailURL else { throw MediaSaveError.unreadable }
        let kind = attachment.mimeType.lowercased()
        // A manifest is a stream whatever its URL ends with.
        if kind.contains("mpegurl") { throw MediaSaveError.streamOnly }
        return kind.hasPrefix("video/") ? .film(url) : .picture(url)
    }
}
