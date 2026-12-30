import UIKit

/// A PAGE OF WORDS IN THE HERO (#3229). The same flight as a picture's, with
/// one difference: the page itself rides it.
///
/// ⚠️ THE LIVE PAGE FOLLOWS THE CARD; NOTHING STANDS IN FOR IT. A text page is
/// its comment stream, a hosted child controller laid out by itself: replicas
/// of it were tried five times and stills once, and each died of the same
/// thing (`SnapZoomDestination.zoomFlightChrome`). It cannot be moved into the
/// card either (UIKit refuses a hosted view outside its parent). So it does on
/// every leg what it has done under the finger since #1915: laid out once at
/// full size, it is drawn over the card at the card's frame, through the seam
/// the grab already had (`setZoomDismissState`).
///
/// The card is the ground: a window of the page's own ground
/// (`ZoomPageFraming.Backdrop.ground`), with the source's face in it. The
/// fades are the window's (`ZoomWordsBlend`).
///
/// The states are told INSIDE the block that poses the card, so UIKit
/// interpolates both on one curve; the held ones are plain calls.
@MainActor
extension ZoomFlight {
    /// The window of a page of words, nil for every other flight.
    private var wordsWindow: ZoomPageWindowCard? {
        guard let window = card as? ZoomPageWindowCard, window.words != nil else { return nil }
        return window
    }

    /// The live page is riding this flight: it is on the screen, at its place,
    /// and nothing has to cover it at the landing. False while the page has
    /// nothing to show yet (a cold open), and for every other flight.
    var wordsAreRiding: Bool { wordsWindow?.wordsAreRiding ?? false }

    /// The page at the source's pose: a present's first frame, and the end a
    /// tap-back flies to.
    func rideAtSource(settling: Bool) {
        ride(progress: 1, card: sourceFrame, corner: card.zoomRestingCornerRadius, settling: settling)
    }

    /// The page at its own pose: a present's end, and a tap-back's first frame.
    func rideAsPage(cornerRadius: CGFloat, settling: Bool) {
        ride(progress: 0, card: pageFrame, corner: cornerRadius, settling: settling)
    }

    /// The present's end, from inside its animator.
    func rideOpens(cornerRadius: CGFloat) {
        rideAsPage(cornerRadius: cornerRadius, settling: true)
        wordsWindow?.startOpeningFades()
    }

    private func ride(progress: CGFloat, card rect: CGRect, corner: CGFloat, settling: Bool) {
        guard let window = wordsWindow else { return }
        window.words?.setZoomDismissState(ZoomDismissState(
            progress: progress, card: rect, cornerRadius: corner, isSettling: settling
        ))
        // A held pose is this turn's frame: its fades are this turn's too,
        // before the display link has seen it.
        if !settling { window.fadeWords(at: rect.size) }
    }
}

extension ZoomPageFraming {
    /// A page of words on `ground`, over a source showing `face` at `size`:
    /// a picture covers the window at every size, a mark keeps its own.
    static func words(on ground: UIColor, over face: ZoomRestingFace, size: CGSize) -> ZoomPageFraming? {
        let whole = CGRect(x: 0, y: 0, width: 1, height: 1)
        guard face != .picture else {
            return ZoomPageFraming(mediaAspect: size, backdrop: .ground(ground), pictureArea: whole, fillsArea: true)
        }
        return ZoomPageFraming(mediaAspect: size, backdrop: .ground(ground), pictureArea: whole, markSize: size)
    }
}
