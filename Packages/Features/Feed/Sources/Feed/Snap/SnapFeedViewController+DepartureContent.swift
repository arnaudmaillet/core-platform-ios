import CoreModels
import LaunchArguments
import PostGrid
import Transitions
import UIKit

/// The page's own content as a close's departing operand (#2987): a close
/// whose landing is another kind — a photograph's page onto a row of words, a
/// text page onto a photograph's tile or a map face — or another post's words
/// carries the page as the page shows it, fading over the landing's content
/// (`ZoomMixedEndsCard`). Asked by the flight once it has decided so.
extension SnapFeedViewController {
    /// A text page's card as a live twin, its emotes playing (#2986) — or the
    /// page's ground alone while its card cannot be drawn; a media page's
    /// picture as the page draws it.
    public func makeZoomDepartureContent() -> (any ZoomFlightCard)? {
        guard let id = flightPageID else { return nil }
        flight.departsMixed = true
        // A grab already holding the page: its interface is cut at the
        // release (`carryTextPageWords` arms it for a grab still to come).
        if flight.isEngagedDismissalActive { activeSnapCell?.pageGrab.cutsOnRelease = true }
        guard pageStandsOnWords(id) else { return ZoomStillContent(picture: settledCoverImage) }
        let twin = departingWords(of: id)
        #if DEBUG
        if LaunchArgument.zoomLiveLog.isPassed() {
            print("[mixed] page post=\(id.rawValue) words=\(twin != nil ? "twin" : "ground only")")
        }
        #endif
        return twin ?? ZoomStillContent(picture: nil, drawsWords: true)
    }

    /// The text page `id`'s card, twinned where the page draws it and riding
    /// the window as it shrinks (both ends the page's: never re-laid out,
    /// scaled with the window), as the card is drawn now — its cap, its
    /// controls, its count. Nil while the card is not drawn.
    private func departingWords(of id: PostID) -> PostGridWordsFlightCard? {
        // Asked first: it says a flight carries the page's words, so a grab
        // puts the card aside while the twin is the one copy of them.
        guard let end = wordsPageEnd(), let cell = textPageCardCell(for: id),
              var post = cell.drawnPost, cell.card.bounds.width > 0
        else { return nil }
        post.reactionCount = cell.card.postLikeCount ?? post.reactionCount
        let pageEnd = PostGridWordsFlightCard.End(
            origin: end.cardFrame.origin, windowSize: end.pageSize,
            captionLines: end.captionLines, revealTitle: end.revealTitle
        )
        return PostGridWordsFlightCard(
            post: post, width: cell.card.bounds.width, imagePipeline: imagePipeline,
            scenery: PostGridRowScenery(drawnBy: cell.card), tile: pageEnd, page: pageEnd,
            pageCardIsOnScreen: true, playsAlongside: [cell]
        )
    }
}
