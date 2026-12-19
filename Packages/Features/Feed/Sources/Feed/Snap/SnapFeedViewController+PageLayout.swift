import CoreModels
import PostSurfaces
import UIKit

/// The screen's side of the page layout (#2651): what a page's chrome — a
/// live cell's or the flight's replica — is told about it.
extension SnapFeedViewController {
    /// The column and the footer for `model` under the screen's layout
    /// (#2651): on a media page, the column's bubbles, the post's saved star
    /// and its tap, the author line and the page's `[↗ ☆ 💬 ♥] │ emotes` bar.
    /// Classic, the column is the classic one and nothing here shows.
    func applyColumnLayout(to chrome: SnapChromeView, for model: FeedItemDisplayModel) {
        chrome.actionColumn.setLayout(layout)
        // One comment surface above the author line, the footer below (#2759).
        let line = layout.hasPageFooter ? chrome.actionColumn.authorLine : nil
        chrome.commentSurfaces.setOnePerPage(layout.hasPageFooter, above: line)
        // …on a dark band (`SnapBarGround`), under the page strip: solid
        // black when the picture stops at the strip (#2748).
        let footerShows = layout.hasPageFooter && model.mediaURL != nil
        SnapBarGround.apply(to: chrome, shows: footerShows, solid: mediaAboveBar)
        // #3044: the actions beside Follow, the caption and the sound one row.
        let besideFollow = footerShows && layoutBars.actionsBesideFollow
        chrome.setActionsBesideFollow(besideFollow)
        let id = model.id
        SnapPageFooter.apply(
            to: chrome, shows: footerShows, model: model, likeCount: viewModel.visibleLikeCount(for: model),
            onEmote: { [weak self] emote in self?.layoutBars.react(with: emote, to: id) },
            // 💬 (#2779): the sheet at rest, its own field.
            onCommentsTap: { [weak self] in self?.layoutBars.openComments(for: id) },
            actionsBesideFollow: besideFollow
        )
        // A page configured with the side list open takes its pose.
        SnapFooterReveal.apply(sideList?.progress ?? 0, to: chrome)
        bindAuthorLine(of: chrome, to: model)
        chrome.actionColumn.setSaved(bookmarks.isSaved(model.id.rawValue))
        chrome.actionColumn.onSaveRequested = { [weak self] in self?.toolbarComposer.toggleBookmark(for: id) }
    }
}
