import ThreadKit
import UIKit

/// A text page's stream, locked at every arrival (#2844, the owner
/// 2026-12-11, `TextPageScrollLock`): the post and its most popular comments
/// run on under the toolbar to the page's end, and a vertical swipe turns
/// the post until the reader asks for more.
extension CommentStream {
    /// Whether the list holds still for the reader: a text page in its feed,
    /// locked (`PostDetailTextPage.holdsList`).
    var holdsList: Bool { readsFromToolbar && host.textPage.holdsList }

    /// The page arrived again: the stream as it opens — the toolbar's
    /// appends let go, back at its resting end (Popular's top), its card
    /// folded.
    func returnToOpening() {
        pageDrive = nil
        lockedHold = nil
        landsOnThread = nil
        extraThreads = 0
        guard hasAppliedStream else { return }
        // `applyStream` reconfigures the card itself: passing it again would
        // list `.caption` twice, and UIKit aborts on a duplicate identifier.
        applyStream(animated: false)
        scrollToStart(animated: false)
    }

    // MARK: - A drag at the end turns the page (#2844)

    /// ⚠️ A DRAG THAT STARTS AT THE STREAM'S END IS THE FEED'S, AT ONCE
    /// (`TextPageDragRule`, the owner 2026-12-11): on a locked stream, or one
    /// its room holds whole, any vertical drag; on one that scrolls, a drag
    /// starting at its bottom heading up, or at its top heading down. The
    /// feed's own page change follows the finger, as on a media post; down
    /// goes back only on a later post (the feed's router, `pagesBackFromTop`),
    /// so the first post keeps its close (#2058). A drag that reaches an end
    /// while reading stays the list's, and rubber-bands.
    ///
    /// ⚠️ A LOCKED LIST HOLDS EVEN A DRAG THAT TURNS NOTHING (a slant, the
    /// first post's downward pull): it stays where it rests (`lockedHold`),
    /// past its top only, where the first post's close takes the pull.
    func beginEdgeSwipe(_ scrollView: UIScrollView) {
        pageDrive = nil
        lockedHold = nil
        #if DEBUG
        SnapSwipeTrace.log("panel drag joined=\(host.feedPage?.drive != nil) keys=\(host.composeBar.isKeyboardOpen)")
        #endif
        guard let handler = host.feedPage?.drive, !host.composeBar.isKeyboardOpen else { return }
        let pan = scrollView.panGestureRecognizer
        let locked = holdsList
        guard TextPageDragRule.turn(
            locked: locked, fits: streamFitsItsRoom, atTop: streamIsAtTop, atBottom: streamIsAtBottom,
            isMoving: scrollView.isDecelerating,
            velocity: pan.velocity(in: scrollView), translation: pan.translation(in: scrollView),
            pagesBack: pagesBackFromTop
        ) != nil else {
            if locked { lockedHold = scrollView.contentOffset.y }
            return
        }
        pageDrive = (scrollView.contentOffset.y, handler)
        handler(.began, 0, 0)
    }

    /// The page drive's frame: the stream held where it rests, the finger's
    /// travel handed to the feed.
    func drivePage(_ scrollView: UIScrollView) {
        guard let drive = pageDrive, !isHoldingEdge else { return }
        holdOffset(scrollView, at: drive.rest)
        let pan = scrollView.panGestureRecognizer
        drive.handler(.changed, pan.translation(in: scrollView.superview).y, pan.velocity(in: scrollView.superview).y)
    }

    /// A locked list under a drag that turned nothing: held where it rested,
    /// except a pull past its top. True when it was held. ⚠️ THE FINGER'S
    /// ONLY: a drag the screen's close took never ends as the list's, so the
    /// hold goes as soon as no finger holds the list.
    func holdsLockedDrag(_ scrollView: UIScrollView) -> Bool {
        guard let hold = lockedHold else { return false }
        guard scrollView.isTracking else {
            lockedHold = nil
            return false
        }
        let top = -scrollView.adjustedContentInset.top
        let offset = scrollView.contentOffset.y
        guard offset > hold || (offset < hold && hold > top + 0.5) else { return false }
        holdOffset(scrollView, at: hold)
        return true
    }

    private func holdOffset(_ scrollView: UIScrollView, at offset: CGFloat) {
        guard abs(scrollView.contentOffset.y - offset) > 0.01 else { return }
        isHoldingEdge = true
        scrollView.contentOffset.y = offset
        isHoldingEdge = false
    }
}

// MARK: - The stream's room (#2298)

extension CommentStream {
    /// Whether the stream's room holds it whole: it does not scroll (#2298
    /// § 1). Read from the geometry, never from the offset, so it holds
    /// through a bounce.
    var streamFitsItsRoom: Bool {
        let insets = collectionView.adjustedContentInset
        return collectionView.contentSize.height + insets.top + insets.bottom <= collectionView.bounds.height + 0.5
    }

    #if DEBUG
    /// A drag beginning at the stream's offset now, at `velocity`: whether
    /// it turned the page. The drive's phases go to the feed. Tests.
    func debugBeginDrag(velocity: CGPoint, isMoving: Bool = false) -> TextPageTurn? {
        guard host.feedPage != nil else { return nil }
        return TextPageDragRule.turn(
            locked: holdsList, fits: streamFitsItsRoom, atTop: streamIsAtTop, atBottom: streamIsAtBottom,
            isMoving: isMoving, velocity: velocity, translation: .zero, pagesBack: pagesBackFromTop
        )
    }

    /// The offset that shows the last row. Tests.
    var debugTailOffset: CGFloat { tailOffset }
    #endif
}

// MARK: - The post, capped at half its comments' room (#2844, #3174)

extension CommentStream {
    /// The card's fold (`TextPagePostCap`): half the room its comments have,
    /// unfolded once the reader tapped "… See more". On a text page in its
    /// feed, the room between the bar and the toolbar; in the comments sheet,
    /// the one Popular's cut is measured in, which the sheet keeps when it
    /// grows (`cutRoom`) — so a post never folds or unfolds by itself. Nil
    /// for a text post just published: whole.
    var captionFold: TextPageCardCell.Fold? {
        let room: CGFloat
        let unfolded: Bool
        if readsFromToolbar {
            room = availableStreamHeight
            unfolded = host.textPage.lock.unfoldsPost
        } else if host.cutsStreamsToRoom {
            room = cutRoom
            unfolded = host.unfoldsSheetPost
        } else {
            return nil
        }
        guard room > 0 else { return nil }
        return TextPageCardCell.Fold(limit: room / 2, unfolded: unfolded) { [weak self] in self?.unfoldPost() }
    }

    /// The card drawn before its room was known, or in another one, folded
    /// again in this one: asked with `refitCut`, on every layout pass. A text
    /// page has its room before its rows.
    func refitCaptionFold() {
        guard !readsFromToolbar, host.cutsStreamsToRoom, hasAppliedStream, let fold = captionFold else { return }
        if let applied = appliedCaptionFold, abs(applied.limit - fold.limit) < 0.5 { return }
        reconfigureCaption()
    }

    /// What the caption row's measure depends on past its words: the fold's
    /// cap. ⚠️ FOLDED, ALWAYS: Popular's opening cut is decided on the page as
    /// it opens, so unfolding the post never takes a thread away.
    var captionFoldKey: String {
        guard let fold = captionFold else { return "" }
        return "\u{1}fold\(Int(fold.limit))"
    }

    /// The caption row's height at `width`, its words capped as the page
    /// opens, or 0 when this stream has no post yet (a draft). Sized through
    /// the real cell so the answer cannot drift from what the layout will
    /// produce.
    func captionRowHeight(width: CGFloat) -> CGFloat {
        guard width > 0, let drawn = captionCardPost() else { return 0 }
        let cell = cardSizingCell
        var fold = captionFold
        fold?.unfolded = false
        cell.configure(with: drawn.post, imagePipeline: host.imagePipeline, fold: fold)
        return cell.height(atWidth: width)
    }

    /// "… See more" tapped: the post unfolds in place, and a text page's list
    /// unlocks.
    private func unfoldPost() {
        host.unfoldsSheetPost = true
        host.textPage.unlock(.seeMore)
        // The row grows where it stands: its self-sizing asked again.
        collectionView.performBatchUpdates(nil)
        host.syncTextPageToolbar()
    }
}
