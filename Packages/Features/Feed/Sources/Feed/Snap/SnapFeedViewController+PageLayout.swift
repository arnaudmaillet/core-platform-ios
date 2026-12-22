import CoreModels
import PostGrid
import PostSurfaces
import UIKit

/// The screen's side of the page layout (#2651): what a page's chrome — a
/// live cell's or the flight's replica — is told about it.
extension SnapFeedViewController {
    /// The strip's line this screen's media pages stop their picture under
    /// (#2748, `SnapMediaArea`), the one its chromes draw: midway between the
    /// caption and the comment field where the layout has the page's footer
    /// (#3060), its own seat otherwise. Nil when the picture is the whole page.
    var pictureAreaStrip: SnapMediaArea.StripLine? {
        guard mediaAboveBar else { return nil }
        return layout.hasPageFooter ? .midway(scale: traitCollection.displayScale) : .own
    }

    /// The column and the footer for `model` under the screen's layout
    /// (#2651): on a media page, the column's sound, the post's saved star
    /// and its tap, the author line with ♥ ☆ ↗ (#3044) and the page's comment
    /// row (#3056).
    /// Classic, the column is the classic one and nothing here shows.
    func applyColumnLayout(to chrome: SnapChromeView, for model: FeedItemDisplayModel) {
        chrome.actionColumn.setLayout(layout)
        // One comment surface above the author line, the footer below (#2759).
        let line = layout.hasPageFooter ? chrome.actionColumn.authorLine : nil
        chrome.commentSurfaces.setOnePerPage(layout.hasPageFooter, above: line)
        // …on a dark band (`SnapBarGround`), under the page strip: the
        // picture's blurred mirror when the picture stops at the strip (#3012).
        let footerShows = layout.hasPageFooter && model.mediaURL != nil
        SnapBarGround.apply(to: chrome, shows: footerShows, solid: mediaAboveBar)
        if chrome.shortcutRail.isFlightReplica, mediaAboveBar {
            // A flight's replica flies the page's mirror as it stands, a still
            // that the page's own takes over from at the landing — or, before
            // the page has a picture (a cold open), the flying card's own.
            let page = activeSnapCell.map { SnapBarGround.mirrorPicture(in: $0.chrome).image } ?? nil
            SnapBarGround.mirrorPicture(in: chrome).image = page ?? flight.sourcePicture.flatMap(MediaBackdrop.blurred)
        }
        // #3044: the actions on the author line, the caption and the sound
        // one row.
        chrome.setActionsOnAuthorLine(footerShows)
        let id = model.id
        SnapPageFooter.apply(
            to: chrome, shows: footerShows, model: model, likeCount: viewModel.visibleLikeCount(for: model),
            // The comment field (#3056): the quick composer over the post.
            onCommentsTap: { [weak self] in self?.layoutBars.openComments(for: id) },
            // The comments item (#3056): the sheet.
            onCommentsSheet: { [weak self] in self?.layoutBars.openCommentsSheet(for: id) },
            // ♥ held (#3077): the reaction rail.
            onLikeHold: { [weak self] group in self?.openReactionRail(for: id, from: group) }
        )
        // A page configured with the side list open takes its pose.
        SnapFooterReveal.apply(sideList?.progress ?? 0, to: chrome)
        bindAuthorLine(of: chrome, to: model)
        chrome.actionColumn.setSaved(bookmarks.isSaved(model.id.rawValue))
        chrome.actionColumn.onSaveRequested = { [weak self] in self?.toolbarComposer.toggleBookmark(for: id) }
    }
}
