import CoreModels
import Transitions
import UIKit

/// A TEXT PAGE IN THE HERO (#3229): what this screen answers when the source
/// it was opened from takes pages of words (`ZoomTransitionSource
/// .zoomTakesPageOfWords`, the map). From any other opener nothing here
/// answers, and a text page keeps the stack's push and pop (#3019).
///
/// The page is never copied: the live page rides the flying window, both
/// ways, as it has under the finger since #1915 (`SnapPageGrab`).
extension SnapZoomDestination {
    /// Said at every hero present, before the screen is laid out.
    func zoomSourceTakesWords(_ takes: Bool, opensOnWords: Bool) {
        host.flight.sourceTakesWords = takes
        guard takes, opensOnWords, let feed = host as? SnapFeedViewController else { return }
        // A post not held yet flies on the text page's floor, never black
        // (#2723): the plain push's own rule.
        SnapFeedAssembly.groundColdOpening(feed, opening: .text)
    }

    /// The page the flight carries: the one on screen, or the one it opens.
    private var flownIndex: Int { host.lifecycle.activeIndex ?? host.settledPageIndex }

    /// Its cell. A present asks before the page is active.
    var flownCell: SnapFeedCell? {
        host.activeSnapCell
            ?? host.collectionView.cellForItem(at: IndexPath(item: flownIndex, section: 0)) as? SnapFeedCell
    }

    /// Whether the page the flight carries is one of words, and the source
    /// takes it.
    var fliesWords: Bool {
        guard host.flight.sourceTakesWords else { return false }
        guard host.orderedIDs.indices.contains(flownIndex),
              let model = host.modelsByID[host.orderedIDs[flownIndex]] else { return !host.arrivalHasMedia }
        return model.mediaURL == nil
    }

    func zoomWordsGround() -> UIColor? {
        fliesWords ? host.textPageFloor : nil
    }

    /// False until a page is riding: a cold open's post lands under the
    /// window's ground, and shows at the landing.
    func setZoomWordsOpacity(_ opacity: CGFloat) -> Bool {
        guard host.flight.isEngagedDismissalActive, let cell = flownCell, cell.pageGrab.carriesWords else { return false }
        cell.pageGrab.setWordsOpacity(opacity)
        return true
    }

    func animateZoomWords(_ fade: CAKeyframeAnimation?) {
        guard host.flight.isEngagedDismissalActive else { return }
        flownCell?.pageGrab.animateWords(fade)
    }
}

extension SnapFeedViewController {
    public func zoomSourceTakesWords(_ takes: Bool, opensOnWords: Bool) {
        zoomDestination.zoomSourceTakesWords(takes, opensOnWords: opensOnWords)
    }

    public func zoomWordsGround() -> UIColor? { zoomDestination.zoomWordsGround() }

    public func setZoomWordsOpacity(_ opacity: CGFloat) -> Bool { zoomDestination.setZoomWordsOpacity(opacity) }

    public func animateZoomWords(_ fade: CAKeyframeAnimation?) { zoomDestination.animateZoomWords(fade) }
}
