import CoreModels
import DesignSystem
import PostGrid
import ThreadKit
import UIKit

// A shared post opens in place (#2721): a media post grows out of its bubble
// into the full-screen reader and goes back into it; a text post's page is
// pushed sideways. That post alone, never a feed around it.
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
    func openSharedPost(_ post: SharedPost, messageID: String) {
        guard let preview = post.preview else { return }
        guard let reader = driver.postReader else { return driver.openPost(preview.postID) }
        // One opening at a time, and none over a sheet or a moving stack.
        guard view.window != nil, presentedViewController == nil,
              navigationController?.transitionCoordinator == nil else { return }
        let id = PostID(preview.postID)
        let cover = postCell(for: messageID)?.postView.coverImage
        let held = reader.heldPost(id)
        switch Self.opening(for: post, held: held, hasCover: cover != nil) {
        case .fly:
            guard let held, let cover else { return }
            let origin = heroOrigin(for: held, cover: cover, messageID: messageID)
            // The bubble's player is the flight's from here (#2742).
            bubbleAutoplay?.beginOpen(of: id)
            reader.openHero(id, self, origin)
        case .push(let isText):
            reader.push(id, self, isText)
        case .none:
            break
        }
    }

    /// Where the flight leaves from and comes back to: the bubble's media,
    /// asked again at the dismissal. Scrolled away, it fades instead
    /// (`isOnScreen`). A video whose bubble plays takes off playing and
    /// lands back on it, the playhead continuing (#2742).
    func heroOrigin(for post: GalleryPost, cover: UIImage, messageID: String) -> SnapFeedHeroOrigin {
        let tile = AvatarShape.roundedTile
        let live = bubbleLiveMedia(for: post, messageID: messageID)
        return SnapFeedHeroOrigin(
            post: post,
            // That post alone: no feed before or after it.
            stream: [post],
            hasHero: true,
            cover: cover,
            // A list's still: no tile furniture riding the card.
            style: .listMedia,
            frame: { [weak self] space in self?.postMediaFrame(messageID, in: space) },
            isOnScreen: { [weak self] in self?.postMediaIsOnScreen(messageID) ?? false },
            setConcealed: { [weak self] concealed in
                self?.postCell(for: messageID)?.postView.setMediaConcealed(concealed)
            },
            donateLiveMedia: live?.donate,
            // The bubble's tile corners, as a layer can wear them.
            cornerRadius: tile.cornerRadius(side: ThreadSharedPostView.tileCornerSide),
            cornerCurve: tile.cornerCurve,
            adoptLandingLiveMedia: live?.adoptLanding,
            landingMediaIsReady: live?.landingIsReady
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
