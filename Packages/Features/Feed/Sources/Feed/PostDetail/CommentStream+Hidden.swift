import UIKit

/// What a text page's hidden stream holds until it is shown (#2855).
struct HiddenStreamWork {
    /// The last comments render asked for, not drawn yet.
    var heldRender: PostDetailViewModel.CommentsState?
    /// An apply was asked for while hidden.
    var appliesWhenShown = false
    /// Shown once: never held again.
    var wasShown = false
}

/// ⚠️ A TEXT PAGE'S HIDDEN STREAM DRAWS NOTHING UNTIL IT IS SHOWN (#2855).
///
/// A text page opens on Popular (#2844), and Recent sat beside it holding
/// the warm's first page — 50 comments — rendered and revealed in the
/// panel's `viewDidLoad`, laid out where nobody could see it: 0.4–1.5 s of
/// main thread (Debug, simulator) in every text page built ahead, the
/// longest stage of the feed's staged builds. The hidden stream now keeps
/// the render it was asked for, and the applies, and draws them the moment
/// it is shown: the tab's switch, the pager's first move toward it, a
/// notification's landing on Recent (#2715). Its count still goes to the
/// panel at once — the sort and the post's count do not wait.
///
/// Only a text page's (`TextPageCaptionCard.standsOnTextPage`): the comments
/// sheet draws both streams as before. Never under
/// VoiceOver, which may read a stream the screen does not show.
extension CommentStream {
    /// Whether this stream holds its work: a text page's stream the panel
    /// does not show, never shown yet.
    var holdsWhileHidden: Bool {
        !hiddenWork.wasShown && host.captionCard?.standsOnTextPage == true && host.isViewLoaded && host.stream !== self
            && !UIAccessibility.isVoiceOverRunning
    }

    /// An apply asked for while hidden: kept for the showing. True when kept.
    func deferApplyIfHidden() -> Bool {
        guard holdsWhileHidden else {
            // Drawn on screen once: it never holds again.
            if !hiddenWork.wasShown, host.isViewLoaded, host.stream === self { hiddenWork.wasShown = true }
            return false
        }
        hiddenWork.appliesWhenShown = true
        return true
    }

    /// A render asked for while hidden: kept, its count told. True when kept.
    func holdRenderIfHidden(_ state: PostDetailViewModel.CommentsState) -> Bool {
        guard holdsWhileHidden else { return false }
        hiddenWork.heldRender = state
        if kind == .recent, case .loaded(let models) = state { host.noteCommentCount(models.count) }
        return true
    }

    /// The stream is about to be shown: what it held is drawn now, from the
    /// held data, in this turn — no bones' minimum, nothing asked.
    func showHeldWork() {
        guard !hiddenWork.wasShown else { return }
        let held = hiddenWork
        hiddenWork = HiddenStreamWork(wasShown: true)
        if let render = held.heldRender, render != .loading {
            renderCommentsNow(render)
        } else if held.appliesWhenShown || held.heldRender != nil {
            // Nothing landed yet: its bones, until it does.
            applyStream(animated: false)
        }
    }

    #if DEBUG
    /// Whether this stream holds work for its showing. Tests.
    var debugHoldsHiddenWork: Bool { hiddenWork.heldRender != nil || hiddenWork.appliesWhenShown }
    #endif
}

extension PostDetailViewController {
    /// The streams' pager moved: a stream coming into view draws what it held
    /// before its first pixel shows; the selector follows.
    func streamPagerMoved(_ progress: CGFloat) {
        if progress > 0.001, progress < 0.999 { streams.forEach { $0.showHeldWork() } }
        onStreamProgress?(progress)
    }
}
