import CoreModels
import PostSurfaces
import UIKit

/// The screen's side of #2651's layout (the default): its bars handed over
/// again by their writers, and the comments' door from the field.
extension SnapFeedViewController: SnapLayoutBarsHost {
    /// ⚠️ A PAGE NOT KNOWN YET IS A MEDIA POST (#2651): a cold open — from
    /// the map, `-open-post` — has no arrival model, and the bars were lent
    /// nothing until the page landed. Now they are lent dark from the first
    /// appearance call. Text posts open on their own page, known
    /// (`TextRevealInstaller`); one that arrives unknown turns its bars to its
    /// own theme at its settle.
    ///
    /// ⚠️ NOT ENOUGH FOR THE GLASS (measured, iOS 27.2 simulator): with every
    /// view from the toolbar's container down already dark, the bar items'
    /// glass still flies in LIGHT over a light screen behind it (the map, the
    /// launch screen) and darkens over the dark page within ~0.1–0.5 s —
    /// classic and #2651's alike. Neither the container found
    /// before hosting nor iOS 27's `UIBarAppearance.overrideUserInterfaceStyle`
    /// changed a frame (recordings in `dev/snap-layouts-2651`).
    var arrivalHasMedia: Bool { arrivalModel.map { $0.mediaURL != nil } ?? true }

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
