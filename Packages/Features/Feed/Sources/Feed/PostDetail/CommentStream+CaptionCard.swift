import CoreModels
import EntityStore
import PostGrid
import ThreadKit
import UIKit

/// The stream's first row: the post, as its card (#2704), wherever its
/// comments are listed (#3174) — a text page, a media post's comments sheet,
/// a text post just published.
extension CommentStream {
    /// The card's post: the panel's entry projected as every surface drawing
    /// a post from a `FeedEntry` does (`GalleryPost(entry:)`), or,
    /// until the post is known, what the opener seeded — the same words, the
    /// same author, so the row moves nothing when the entry lands. With the
    /// panel's counts: the like count it shows and its comment count.
    ///
    /// Never its media (`GalleryPost.withoutMedia`): it is on screen already,
    /// above the comments.
    ///
    /// The seeded age is the `age` role the card spells too (`TimeText`),
    /// returned to be drawn as given when the seed has no date.
    func captionCardPost() -> (post: GalleryPost, seededAge: String?)? {
        var post: GalleryPost
        var seededAge: String?
        if let model = host.latestPost {
            post = GalleryPost(entry: model.entry).withoutMedia()
        } else if let seed = host.seededCaption, let id = host.viewModel.postID {
            let author = host.seededAuthor
            post = GalleryPost(
                id: id, kind: .text, isRepost: false, thumbnailURL: nil, caption: seed.text,
                publishedAtMS: seed.publishedAt.map { Int64($0.timeIntervalSince1970 * 1000) } ?? 0,
                authorID: author?.id, authorName: author?.name, authorHandle: author?.handle,
                authorAvatarURL: author?.avatarURL
            )
            post.voice = host.seededVoice
            post.embed = host.seededEmbed
            if seed.publishedAt == nil { seededAge = seed.timestamp }
        } else {
            return nil
        }
        // Blank words are none: no empty line under the author.
        if post.caption.allSatisfy(\.isWhitespace) { post.caption = "" }
        post.reactionCount = host.captionLikeCount ?? post.reactionCount
        post.commentCount = host.cardCommentCount
        post.shareCount = host.viewModel.livePost?.shareCount ?? post.shareCount
        return (post, seededAge)
    }

    /// Draws the row's post on every render, seed or hydrated entry.
    func makeCaptionCardRegistration() -> UICollectionView.CellRegistration<TextPageCardCell, StreamItem> {
        UICollectionView.CellRegistration<TextPageCardCell, StreamItem> { [weak self] cell, _, _ in
            guard let self, let drawn = captionCardPost() else { return }
            let fold = captionFold
            appliedCaptionFold = fold.map { ($0.limit, $0.unfolded) }
            // Capped at half the room it is read in (#2844, #3174).
            cell.configure(with: drawn.post, imagePipeline: host.imagePipeline, fold: fold)
            host.captionCard?.bind(cell.card)
            // After the binding, which draws the band again.
            if let age = drawn.seededAge { cell.card.overrideAgeText(age) }
        }
    }

    /// The card on screen, bound again by the panel's host: a binding given
    /// once the row was configured.
    func rebindCaptionCard() {
        guard let card = captionCardOnScreen else { return }
        host.captionCard?.bind(card)
    }

    /// The post's card, while its row is on screen.
    var captionCardOnScreen: PostGridListRowCell? {
        guard let indexPath = streamDataSource?.indexPath(for: .caption) else { return nil }
        return (collectionView.cellForItem(at: indexPath) as? TextPageCardCell)?.card
    }
}

extension PostDetailViewController {
    /// The card's 💬: the post's counter (#3253), the opener's until the store
    /// knows it, never how many comments are loaded. Nil while nobody has said.
    var cardCommentCount: Int64? {
        viewModel.livePost?.commentCount ?? knownCommentCount ?? seededCardMetrics?.comments
    }

    /// The store moved (#3253): the card on screen draws its comments and
    /// shares again, as a list's card does.
    func showLiveCounts() {
        guard let live = viewModel.livePost else { return }
        streams.forEach { $0.captionCardOnScreen?.showCounts(of: live) }
    }
}
