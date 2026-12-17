import CoreModels
import EmoteKit
import LaunchArguments
import PostGrid
import PostSurfaces
import Transitions
import UIKit

/// A text page as the end of a hero that flies a row's WORDS (#2985): where
/// its card is for the flight's live twin, the window it stands in, and the
/// card itself put aside while the twin is the one copy of the words.
extension SnapFeedViewController {
    /// Where the settled text page draws its post's card, for the twin a row
    /// of words flies (`ExternalHeroZoomSource`, `WordsPageEnd`): the card's
    /// rect in this screen's space, wherever the page has scrolled it, and
    /// the cap the page puts on its words (#2844). Nil over a media page.
    ///
    /// ⚠️ ASKED BY A FLIGHT BEING BUILT, so it also says one is: the page's
    /// card steps aside under a grab while the twin carries its words
    /// (`carryTextPageWords`), until the flight ends.
    func wordsPageEnd() -> WordsPageEnd? {
        guard let id = flightPageID, pageStandsOnWords(id) else { return nil }
        let anchor = textPagePanel(for: id)?.revealCaptionAnchor(in: view)
            ?? commentsCoordinator.standInCardFrame(for: id, in: view)
        #if DEBUG
        if LaunchArgument.zoomLiveLog.isPassed() {
            print("[words] page end post=\(id.rawValue) anchor=\(anchor.map { NSCoder.string(for: $0) } ?? "nil")")
        }
        #endif
        guard let anchor else { return nil }
        flight.carriesWords = true
        let cell = textPageCardCell(for: id)
        // The card reaches past the stream's margin by its bleed.
        let card = cell.map { $0.card.convert($0.card.bounds, to: view) }
            ?? anchor.offsetBy(dx: -TextPageCardCell.bleed, dy: 0)
        return WordsPageEnd(
            cardFrame: card, pageSize: view.bounds.size,
            captionLines: cell?.captionCap, revealTitle: TextPagePostCap.revealTitle, cardView: cell
        )
    }

    /// The page a flight lands on or leaves from: the active one, else the
    /// settled one (a page not on screen yet, at a present).
    var flightPageID: PostID? {
        let index = lifecycle.activeIndex ?? settledPageIndex
        return orderedIDs.indices.contains(index) ? orderedIDs[index] : nil
    }

    /// Whether `id`'s page stands on words: a text post, or — its model not
    /// held yet — a page its route said was text.
    func pageStandsOnWords(_ id: PostID) -> Bool {
        modelsByID[id].map { $0.mediaURL == nil } ?? !arrivalHasMedia
    }

    /// How a page of words frames a hero (#2985): a window on the page's own
    /// ground — never black — whatever it carries; a picture in it (the map's
    /// text tile, #2952) fills it, as a filling flight's card does. Nil over
    /// a media page, which frames its own picture.
    func wordsFraming(model: FeedItemDisplayModel?) -> ZoomPageFraming? {
        guard model.map({ $0.mediaURL == nil }) ?? !arrivalHasMedia else { return nil }
        let whole = CGRect(x: 0, y: 0, width: 1, height: 1)
        let size = view.bounds.size
        return ZoomPageFraming(
            mediaAspect: size.width > 0 && size.height > 0 ? size : CGSize(width: 9, height: 16),
            backdrop: .ground(textPageFloor), pictureArea: whole, fillsArea: true
        )
    }

    /// The text page `id`'s card row, realized: its engaged or previewed
    /// panel's, else its stand-in's (#2855).
    func textPageCardCell(for id: PostID) -> TextPageCardCell? {
        textPagePanel(for: id)?.stream.captionCardCell ?? commentsCoordinator.standInCardCell(for: id)
    }

    /// Puts the settled text page's card aside while a hero carries its
    /// words (#2985), or back: under a grab the live page follows the window
    /// (#1915) over the flight's twin, and two copies of the words — the
    /// page's, fading on the release, and the twin's, flying home — must
    /// never show at once. So the card leaves the live page and the panel's
    /// ground clears, the window's ground (the page's own colour) and the
    /// twin standing in their place at the same pixels.
    ///
    /// The keyboard leaves with any close (the grab, the chevron): never
    /// after the landing.
    func carryTextPageWords(_ carried: Bool) {
        if carried, isKeyboardOnScreen { view.window?.endEditing(true) }
        // A page fading over another kind's landing (#2987): its interface
        // is cut at the release too, never faded over the landing's content.
        if carried, flight.departsMixed { activeSnapCell?.pageGrab.cutsOnRelease = true }
        guard flight.carriesWords || !carried, let id = flightPageID else { return }
        let panel = textPagePanel(for: id)
        textPageCardCell(for: id)?.alpha = carried ? 0 : 1
        if carried { activeSnapCell?.pageGrab.cutsOnRelease = true }
        if carried {
            flight.carriedPanelGround = panel?.view.backgroundColor
            panel?.view.backgroundColor = .clear
        } else if let ground = flight.carriedPanelGround {
            panel?.view.backgroundColor = ground
            flight.carriedPanelGround = nil
        }
    }

    /// The flight that carried words has ended: the card is back for good.
    func wordsFlightEnded() {
        let carried = flight.carriesWords
        carryTextPageWords(false)
        flight.carriesWords = false
        flight.departsMixed = false
        // The page's card takes the emotes over from the twin in this very
        // transaction, on the shared clock (#2986), not on the monitor's tick.
        if carried { EmoteLabel.recheckVisibility() }
    }

    /// Whether the settled text page's comments show a tab past their first
    /// (Recent, #2985): a rightward drag there pages back to Popular first,
    /// the nested-pager rule iOS keeps, and only the next one closes.
    var textPageCommentsPastFirstTab: Bool {
        guard let id = flightPageID, isTextPage(id), let panel = textPagePanel(for: id) else { return false }
        return panel.streamPager.activeIndex > PostDetailViewController.popularPage
    }
}
