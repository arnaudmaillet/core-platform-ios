import CoreModels
import PostSurfaces
import UIKit

/// The screen's side of #2651's layout (the default): its bars handed over
/// again by their writers, and the comments' door from the field.
extension SnapFeedViewController: SnapLayoutBarsHost {
    /// ⚠️ A PAGE NOT KNOWN YET IS A MEDIA POST (#2651): a cold open — from
    /// the map, `-open-post` — has no arrival model, and the bars were lent
    /// nothing until the page landed. Now they are lent dark from the first
    /// appearance call. Text posts open on their own page, known (a cold push
    /// says so, `groundColdOpening`); one that arrives unknown turns its bars
    /// to its own theme at its settle.
    ///
    /// ⚠️ LENT, AND PUSHED DOWN AT ONCE (#2655): an override reaches the
    /// bars' glass only at their next layout, which a present gives them
    /// 0.3–0.6 s in, so they flew in light until the lend pushed the trait
    /// down itself (`SnapChromeThemeLender.applyChromeTheme`,
    /// `dev/snap-bars-dark-2655`).
    ///
    /// ⚠️ UNLESS THE ROUTE SAID TEXT (#2723, `opensOnText`): a map text
    /// marker's plain push knows its page from the marker's face. Read as
    /// media, the whole screen was lent dark, so the text ground it slides in
    /// on resolved to black and its loading page drew white on black.
    var arrivalHasMedia: Bool { arrivalModel.map { $0.mediaURL != nil } ?? !opensOnText }

    func refreshLayoutNavigationRuns(animated: Bool) {
        navigationBarComposer.refreshLayoutRuns(animated: animated)
    }

    func refreshLayoutToolbar(animated: Bool) {
        toolbarComposer.refreshLayoutItems(animated: animated)
    }

    /// The post's comments sheet; `composing`: once it is up, the keyboard
    /// rises into its composer — the sheet's own field, edited over the keys
    /// (`SnapCommentsDetachedComposer`, #2308), never a field in a bar.
    func react(_ text: String, to id: PostID) {
        viewModel.react(text, to: id)
    }

    /// The post's count: the loaded comments', else the card's.
    func commentCount(for id: PostID) -> Int {
        let streams = viewModel.commentStreams(for: id)
        if streams.isLoaded { return streams.commentCount }
        return Int(modelsByID[id]?.cardMetrics?.comments ?? 0)
    }

    func presentComments(for id: PostID, composing: Bool) {
        commentsCoordinator.presentComments(for: id)
        guard composing, let sheet = presentedViewController as? SnapCommentsSheetViewController,
              let detail = sheet.panel as? PostDetailViewController else { return }
        guard let coordinator = sheet.transitionCoordinator,
              coordinator.animate(alongsideTransition: nil, completion: { [weak detail] context in
                  guard !context.isCancelled else { return }
                  detail?.composeBar.focusComposer()
              }) else {
            return detail.composeBar.focusComposer()
        }
    }

    /// The author line (#2651) for `model`: its face and name, bound
    /// to the author's answer — the friends mark and Follow, as every author
    /// name is (`AuthorMarkBinding`) — its taps the screen's: the profile
    /// (#2145), the shared follow, Requested's withdrawal. A text page shows
    /// none.
    func bindAuthorLine(of chrome: SnapChromeView, to model: FeedItemDisplayModel) {
        guard layout == .authorOnTop, model.mediaURL != nil else { return }
        let line = chrome.actionColumn.authorLine
        line.setAuthor(model, pipeline: imagePipeline)
        authorBar.authorMarkBinding.bind(line, to: model.authorID, offersFollow: true)
        let author = model.authorID
        let handle = model.authorHandle
        let name = model.authorName
        line.onAuthorTapped = { [weak self] in
            guard let self else { return }
            viewModel.didTapAuthorPill(author, isViewer: followStore.relation(for: author) == .viewer)
        }
        line.followButton.onFollow = { [weak self, weak line] in
            guard let self, let line else { return }
            followStore.follow(author, handle: handle, name: name, from: line)
        }
        line.followButton.onCancelRequest = { [weak self, weak line] in
            guard let self, let line else { return }
            followStore.cancelRequest(to: author, handle: handle, from: line)
        }
    }
}
