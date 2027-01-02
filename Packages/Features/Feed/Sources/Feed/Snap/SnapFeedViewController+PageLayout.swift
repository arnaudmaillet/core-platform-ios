import CoreModels
import PostGrid
import PostSurfaces
import UIKit

/// The screen's side of the page layout (#2651): what a page's chrome — a
/// live cell's or the flight's replica — is told about it.
extension SnapFeedViewController {
    /// The display scale this screen's media pages stand their strip on, and
    /// stop their picture under it (#2748, `SnapMediaArea`): midway between the
    /// post's block and the comment field (#3060). Nil when the picture is the
    /// whole page.
    var pictureAreaScale: CGFloat? { mediaAboveBar ? traitCollection.displayScale : nil }

    /// What a post's page keeps clear, the same from the take-off to the close
    /// (#3281): its picture, its chrome and the flight's copies all read it.
    /// ⚠️ NOT `view.safeAreaInsets`, whose foot is the tab bar's while a flight
    /// starts: the picture landed 5 pt short of its place, and jumped there.
    var pageInsets: UIEdgeInsets {
        var insets = view.safeAreaInsets
        if let foot = toolbarComposer.restingFoot { insets.bottom = foot }
        return insets
    }

    /// The picture area of a page of this screen, in points.
    private var pictureAreaSize: CGSize {
        SnapMediaArea.rect(
            in: view.bounds.size, safeAreaBottom: pageInsets.bottom, scale: traitCollection.displayScale
        ).size
    }

    /// `model`'s likes but the viewer's own: what ☆ and ↗ go by while the
    /// server counts neither (#3253).
    func othersLikes(of model: FeedItemDisplayModel) -> Int64? {
        viewModel.visibleLikeCount(for: model).map { stakes?.othersLikes(on: model.id, likes: $0) ?? $0 }
    }

    /// The column and the footer for `model` (#2651): on a media page, the column's sound, the post's saved star
    /// and its tap, the author line with ♥ ☆ ↗ (#3044). The comment row is the
    /// stack's toolbar (`SnapPageToolbar`, #3090).
    /// A text page has its own column, and nothing here shows.
    func applyColumnLayout(to chrome: SnapChromeView, for model: FeedItemDisplayModel) {
        let footerShows = model.mediaURL != nil
        chrome.actionColumn.standColumn(forMedia: footerShows)
        // The footer on a dark band (`SnapBarGround`), under the page strip: the
        // picture's blurred mirror when the picture stops at the strip (#3012).
        SnapBarGround.apply(to: chrome, shows: footerShows, solid: mediaAboveBar)
        if chrome.shortcutRail.isFlightReplica, mediaAboveBar {
            // A flight's replica flies the page's mirror as it stands, a still
            // that the page's own takes over from at the landing — or, before
            // the page has a picture (a cold open), the flying card's own.
            let page = activeSnapCell.map { SnapBarGround.mirrorPicture(in: $0.chrome).image } ?? nil
            SnapBarGround.mirrorPicture(in: chrome).image = page ?? flight.sourcePicture.flatMap {
                let framing = model.headAspectRatio.map { SnapMediaAspect.presentation(forAspect: $0) } ?? .fill
                return MediaBackdrop.blurred($0, framing == .fill ? .reflection(filling: pictureAreaSize) : .band)
            }
        }
        // #3157: the author, the actions and the sound one row, under the
        // caption.
        chrome.setActionsOnAuthorLine(footerShows)
        let id = model.id
        SnapPageFooter.apply(
            to: chrome, shows: footerShows, model: model, likeCount: viewModel.visibleLikeCount(for: model),
            othersLikes: othersLikes(of: model), shareCount: viewModel.visibleShareCount(for: id),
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
