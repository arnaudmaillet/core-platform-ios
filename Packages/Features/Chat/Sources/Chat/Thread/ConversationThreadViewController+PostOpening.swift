import CoreModels
import DesignSystem
import PostGrid
import ThreadKit
import UIKit

// A shared post opens in place (#2721): a media post grows out of its bubble
// into the full-screen reader and goes back into it; a text post's page is
// pushed sideways. That post alone, never a feed around it. A carousel's grid
// (#2820) opens at the tapped tile's page and lands back on the tile of the
// page showing at the close.
extension ConversationThreadViewController {
    /// How a tapped shared post opens. Pure: decided with nothing awaited.
    enum PostOpening: Equatable {
        /// The zoom flight from the bubble: a media post the app holds, with
        /// its picture drawn.
        case fly
        /// The sideways push: a text post's page, or a media post not held
        /// yet (it loads inside the reader) or still drawing its cover.
        case push(isText: Bool)
        /// Nothing: an unavailable post goes nowhere.
        case none
    }

    static func opening(for post: SharedPost, held: GalleryPost?, hasCover: Bool) -> PostOpening {
        guard let preview = post.preview else { return .none }
        guard case .media = preview.content else { return .push(isText: true) }
        guard let held, held.kind != .text, hasCover else { return .push(isText: false) }
        return .fly
    }

    /// The bubble tapped: the reader with that post alone. Without a reader
    /// (a peek, the flag off), the post's route, as before.
    /// - Parameter page: a carousel grid's tile (#2820), 0-based: the reader
    ///   opens on it, and the close lands on the tile of the page it ends on.
    func openSharedPost(_ post: SharedPost, messageID: String, page: Int? = nil) {
        guard let preview = post.preview else { return }
        guard let reader = driver.postReader else { return driver.openPost(preview.postID) }
        // One opening at a time, and none over a sheet or a moving stack.
        guard view.window != nil, presentedViewController == nil,
              navigationController?.transitionCoordinator == nil else { return }
        let id = PostID(preview.postID)
        let cover = postCell(for: messageID)?.postView.coverImage(page: page)
        let held = reader.heldPost(id)
        // A grid's video tile plays no clip of its own: its page's player
        // starts now, off screen, and the page joins it on arrival (#2820).
        let warm = page.flatMap { reader.warmPlayback(id, $0) }
        switch Self.opening(for: post, held: held, hasCover: cover != nil) {
        case .fly:
            guard let held, let cover else {
                warm?(false)
                return
            }
            let origin = heroOrigin(for: held, cover: cover, messageID: messageID, page: page)
            // The bubble's player is the flight's from here (#2742).
            bubbleAutoplay?.beginOpen(of: id)
            reader.openHero(id, self, origin)
            warm?(true)
        case .push(let isText):
            reader.push(id, self, isText)
            warm?(true)
        case .none:
            warm?(false)
        }
    }

    /// Where the flight leaves from and comes back to: the bubble's media,
    /// asked again at the dismissal. Scrolled away, it fades instead
    /// (`isOnScreen`). A video whose bubble plays takes off playing and
    /// lands back on it, the playhead continuing (#2742).
    ///
    /// A carousel's grid (#2820, `page`): the flight leaves from the tapped
    /// tile, the reader opens on its page, and the bubble follows the pages
    /// the viewer turns, so the close lands on the tile of the one showing —
    /// the veiled last past it. A page behind the veil shows another
    /// picture, so the close dissolves from the page into the tile's
    /// (`showsMediaPage`, the owner 2026-12-10).
    func heroOrigin(for post: GalleryPost, cover: UIImage, messageID: String, page: Int? = nil) -> SnapFeedHeroOrigin {
        let tile = AvatarShape.roundedTile
        // A grid's tile never plays (#2820): the bubble's clip is the post's
        // FIRST page, and handed to the flight it covered the tapped page
        // with page 1's video (traced, 2026-12-10).
        let live = page == nil ? bubbleLiveMedia(for: post, messageID: messageID) : nil
        let shown = SharedGalleryPage(page)
        return SnapFeedHeroOrigin(
            post: post,
            // That post alone: no feed before or after it.
            stream: [post],
            hasHero: true,
            cover: cover,
            // A list's still: no tile furniture riding the card.
            style: .listMedia,
            frame: { [weak self] space in
                self?.postCell(for: messageID)?.postView.mediaFrame(in: space, page: shown.page)
            },
            isOnScreen: { [weak self] in self?.postMediaIsOnScreen(messageID) ?? false },
            setConcealed: { [weak self] concealed in
                self?.postCell(for: messageID)?.postView.setMediaConcealed(concealed, page: shown.page)
            },
            donateLiveMedia: live?.donate,
            // The bubble's tile corners, as a layer can wear them; a grid's
            // tile wears them scaled to its side (#2820).
            cornerRadius: tile.cornerRadius(side: page.map { page in
                ThreadSharedGalleryLayout.cornerSide(
                    tileSide: postCell(for: messageID)?.postView.mediaFrame(in: view, page: page)?.width ?? 0
                )
            } ?? ThreadSharedPostView.tileCornerSide),
            cornerCurve: tile.cornerCurve,
            adoptLandingLiveMedia: live?.adoptLanding,
            landingMediaIsReady: live?.landingIsReady,
            mediaPage: page,
            followMediaPage: page == nil ? nil : { id, turned in
                guard id == post.id else { return }
                shown.page = turned
            },
            // The grid shows the pages its shape has tiles for; the veiled
            // last stands for the rest with its own picture.
            showsMediaPage: page == nil ? nil : { [weak self] shown in
                self?.postCell(for: messageID)?.postView.galleryShows(page: shown) ?? true
            },
            // A tile plays a baked sheet, never a clip: the page decodes from
            // take-off, its first frame flies in mid-air.
            fliesNoPlayer: page != nil,
            // What a close dissolves into: the tile that stands for the page.
            currentCover: page == nil ? nil : { [weak self] in
                self?.postCell(for: messageID)?.postView.coverImage(page: shown.page)
            }
        )
    }

    /// The row drawing `messageID`, if it is on screen.
    func postCell(for messageID: String) -> ThreadRowCell? {
        guard let path = dataSource.indexPath(for: .message(messageID)) else { return nil }
        return collectionView.cellForItem(at: path) as? ThreadRowCell
    }

    /// `messageID`'s bubble media in `space`, while its row is drawn.
    func postMediaFrame(_ messageID: String, in space: UICoordinateSpace) -> CGRect? {
        postCell(for: messageID)?.postView.mediaFrame(in: space)
    }

    /// Whether `messageID`'s bubble media shows in the conversation: a row
    /// the list still draws but has scrolled under the bars is off screen.
    func postMediaIsOnScreen(_ messageID: String) -> Bool {
        guard let frame = postMediaFrame(messageID, in: collectionView) else { return false }
        let visible = collectionView.bounds.inset(by: collectionView.adjustedContentInset)
        return frame.intersects(visible)
    }
}

/// The page a carousel's grid stands for while its post is open (#2820):
/// the tapped tile's, then each page the viewer turns to.
@MainActor
final class SharedGalleryPage {
    var page: Int?

    init(_ page: Int?) { self.page = page }
}
