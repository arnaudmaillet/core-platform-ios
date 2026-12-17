import CoreModels
import PostGrid
import ThreadKit
import UIKit

/// The stream's first row as the post's card on a text post's page (#2704),
/// when the screen hosting the panel asks for it (`captionCard`).
extension CommentStream {
    /// Whether the caption row is the card.
    var drawsCaptionCard: Bool { host.captionCard != nil }

    /// The card's post: the panel's entry projected as every surface drawing
    /// a post from a `FeedEntry` does (`DiscoverRepository.galleryPost`), or,
    /// until the post is known, what the opener seeded — the same words, the
    /// same face, so the row moves nothing when the entry lands. With the
    /// panel's counts: the like count it shows and its comment count.
    ///
    /// The seeded age is the compact age the card spells too
    /// (`PostMetadata.compactAge`), returned to be drawn as given.
    func captionCardPost() -> (post: GalleryPost, seededAge: String?)? {
        var post: GalleryPost
        var seededAge: String?
        if let model = host.latestPost {
            post = DiscoverRepository.galleryPost(from: model.entry)
        } else if let seed = host.seededCaption, let id = host.viewModel.postID {
            post = GalleryPost(
                id: id, kind: .text, isRepost: false, thumbnailURL: nil, caption: seed.text, publishedAtMS: 0,
                authorName: host.seededAuthor?.name, authorAvatarURL: host.seededAuthor?.avatarURL
            )
            post.voice = host.seededVoice
            post.embed = host.seededEmbed
            seededAge = seed.timestamp
        } else {
            return nil
        }
        post.reactionCount = host.captionLikeCount ?? post.reactionCount
        post.commentCount = Int64(host.commentCount)
        return (post, seededAge)
    }

    func makeCaptionCardRegistration() -> UICollectionView.CellRegistration<TextPageCardCell, StreamItem> {
        UICollectionView.CellRegistration<TextPageCardCell, StreamItem> { [weak self] cell, _, _ in
            guard let self, let card = host.captionCard, let drawn = captionCardPost() else { return }
            // Capped at half the page on a text page in its feed (#2844).
            cell.configure(with: drawn.post, imagePipeline: host.imagePipeline, fold: captionFold)
            if let age = drawn.seededAge { cell.card.overrideAgeText(age) }
            card.bind(cell.card)
        }
    }

    /// The card's row, when it is realized: what a hero flying the post's
    /// words reads its cap off (#2985).
    var captionCardCell: TextPageCardCell? {
        guard let indexPath = streamDataSource?.indexPath(for: .caption) else { return nil }
        return collectionView.cellForItem(at: indexPath) as? TextPageCardCell
    }

    /// The card on screen, bound again by the panel's host: a card asked for
    /// once the row was configured, drawn again first when the row on screen
    /// is still the caption's.
    func rebindCaptionCard() {
        guard let indexPath = streamDataSource?.indexPath(for: .caption),
              let shown = collectionView.cellForItem(at: indexPath), !redrawCaptionIfItsKindChanged(shown),
              let cell = shown as? TextPageCardCell else { return }
        host.captionCard?.bind(cell.card)
    }

    /// The caption's cell on screen is the wrong kind for what is asked (the
    /// card asked for after the row was drawn): drawn again, as the other
    /// kind. A reload, since a reconfigure keeps the cell it has.
    func redrawCaptionIfItsKindChanged(_ cell: UICollectionViewCell) -> Bool {
        guard drawsCaptionCard != (cell is TextPageCardCell), streamDataSource != nil else { return false }
        var snapshot = streamDataSource.snapshot()
        guard snapshot.itemIdentifiers.contains(.caption) else { return false }
        snapshot.reloadItems([.caption])
        streamDataSource.apply(snapshot, animatingDifferences: false)
        return true
    }
}
