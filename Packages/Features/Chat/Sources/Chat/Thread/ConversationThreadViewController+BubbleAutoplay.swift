import CoreModels
import CoreNavigation
import PostGrid
import ThreadKit
import UIKit

// A shared video's bubble plays muted, on a loop, while it is the one nearest
// the middle of the conversation (#2742): the
// screen's half — which bubbles are on screen, its appearance, its scroll.
// What plays and how is `ConversationBubbleAutoplay`'s.
extension ConversationThreadViewController {
    /// The conversation's autoplay, when the app's reader brings the pool: a
    /// full conversation only (a peek has no reader), the flag on.
    func makeBubbleAutoplay() -> ConversationBubbleAutoplay? {
        guard mode == .full, let reader = driver.postReader, let pool = reader.videoPlayback else { return nil }
        let autoplay = ConversationBubbleAutoplay(pool: pool, host: view, allowsAutoplay: reader.autoplays)
        autoplay.viewportShare.onPlaysChange = { [weak self] plays in self?.viewportPlaysChanged(plays) }
        autoplay.onNeedsReconcile = { [weak self] in self?.reconcileBubbles() }
        return autoplay
    }

    /// The share crossed half (#1914), or a cover came or went (#1970).
    private func viewportPlaysChanged(_ plays: Bool) {
        guard let bubbleAutoplay else { return }
        // ⚠️ NOT UNDER THE POST OPENED FROM A BUBBLE: a sheet over that post
        // ends, and this screen beneath it hears "plays" — its own reconcile
        // would start a second surface on the page's player.
        if plays, let top = navigationController?.topViewController, top !== self { return }
        bubbleAutoplay.setActive(plays)
        if plays { reconcileBubbles() }
    }

    // MARK: - Appearance (the viewport rule's adoption)

    /// Pushed in, or a plain screen popping off it: the bubble starts once
    /// half of the screen is on display.
    func bubbleAutoplayWillAppear() {
        _ = bubbleAutoplay?.viewportShare.screenWillAppear(self)
    }

    /// On screen: the way back from a post opened from a bubble ends its
    /// scope (the landing has run), and the nearest bubble plays.
    func bubbleAutoplayDidAppear() {
        guard let bubbleAutoplay else { return }
        bubbleAutoplay.viewportShare.report(1)
        bubbleAutoplay.endOpen()
        bubbleAutoplay.setActive(true)
        reconcileBubbles(scrolling: false)
    }

    /// A post opened from a bubble keeps its player (the flight carries it);
    /// popped, or under a plain screen, the share follows the transition;
    /// another tab, at once.
    func bubbleAutoplayWillDisappear() {
        guard let bubbleAutoplay else { return }
        if bubbleAutoplay.viewportShare.screenWillDisappear(self) == .flight {
            bubbleAutoplay.setActive(false)
        }
    }

    // MARK: - Measuring

    /// Measures the shared videos' bubbles on screen and lets the nearest the
    /// middle play. `scrolling`: the reader's own scroll, where a fling
    /// defers the start until it settles — read off the list when not said.
    func reconcileBubbles(scrolling: Bool? = nil) {
        guard let bubbleAutoplay, let reader = driver.postReader else { return }
        let list = collectionView
        let scrolling = scrolling ?? (list.isTracking || list.isDecelerating)
        let allowingStarts = bubbleAutoplay.allowsStarts(atOffset: list.contentOffset.y, scrolling: scrolling)
        let bubbles = list.visibleCells.compactMap { cell -> ConversationBubbleAutoplay.Bubble? in
            guard let view = (cell as? ThreadRowCell)?.postView,
                  let preview = view.sharedPost?.preview,
                  case .media(let media) = preview.content, media.kind != .photo,
                  // Its poster drawn first: no black before the first frame.
                  view.renderedCover != nil,
                  // Held: the stream is the full-screen post's. Not held yet,
                  // it waits — the bubble warms it as it is drawn.
                  let held = reader.heldPost(PostID(preview.postID)), held.hasPlayableVideo,
                  let url = held.videoURL
            else { return nil }
            return .init(
                postID: held.id, url: url, view: view,
                mediaFrame: view.convert(view.videoMediaRect, to: list)
            )
        }
        // A shared gallery with video tiles competes for the live place (#2820).
        let galleries = list.visibleCells.compactMap { cell -> ConversationBubbleAutoplay.GalleryBubble? in
            guard let view = (cell as? ThreadRowCell)?.postView, view.galleryHasSheets,
                  let preview = view.sharedPost?.preview else { return nil }
            return .init(postID: PostID(preview.postID), view: view, mediaFrame: view.convert(view.videoMediaRect, to: list))
        }
        // What the conversation shows: under the bars' insets is behind them.
        let viewport = list.bounds.inset(by: list.adjustedContentInset)
        bubbleAutoplay.reconcile(bubbles, galleries: galleries, in: viewport, allowingStarts: allowingStarts)
    }

    /// The hooks a held video's flight carries, when its bubble can play.
    func bubbleLiveMedia(for post: GalleryPost, messageID: String) -> BubbleLiveMedia? {
        guard let bubbleAutoplay, post.hasPlayableVideo, let url = post.videoURL else { return nil }
        return BubbleLiveMedia(autoplay: bubbleAutoplay, id: post.id, url: url) { [weak self] in
            self?.postCell(for: messageID)?.postView
        }
    }
}

// MARK: - The list's half

extension ConversationThreadViewController {
    @objc func collectionView(
        _ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath
    ) {
        guard bubbleAutoplay != nil, (cell as? ThreadRowCell)?.postView.sharedPost != nil else { return }
        // Once the row is among the visible cells.
        DispatchQueue.main.async { [weak self] in self?.reconcileBubbles() }
    }

    @objc func collectionView(
        _ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell, forItemAt indexPath: IndexPath
    ) {
        guard let view = (cell as? ThreadRowCell)?.postView else { return }
        bubbleAutoplay?.stop(view)
    }

    /// A fling settled: the start it deferred.
    @objc func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        reconcileBubbles(scrolling: false)
    }

    @objc func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { reconcileBubbles(scrolling: false) }
    }
}
