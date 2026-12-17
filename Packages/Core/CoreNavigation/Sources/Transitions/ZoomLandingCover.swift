import CoreNavigation
import LaunchArguments
import UIKit

/// ⚠️ A PRESENT THAT TOOK OFF BEFORE ITS PAGE KNEW HOW IT FRAMES (#2633).
///
/// The destination is asked how it frames its picture ONCE, when the flight
/// is built (`ZoomFlight.build` → `zoomPageFraming`). A page that already
/// holds its post answers, and the flight is a page window from take-off. A
/// COLD open does not: the post is still being fetched (a map marker opens a
/// feed of ids, and the tapped post is held only when a viewport warm happened
/// to reach it), so the page has no shape to give, answers nil, and the
/// flight is the filling hero. The post then lands, mid-flight or under the
/// landing cover, and the page lays it out FITTED on its blurred ground. The
/// cover is dropped onto that page and the picture jumps from the page's crop
/// to the whole picture in one frame: filmed on the owner's iPhone from a
/// marker, reproduced in the simulator with `-feed-cold-open` from the map
/// (on both of the map's engines of the time).
///
/// The flight's own animator cannot be retargeted mid-air: an animation added
/// to a running property animator restarts the curve over the time left, and
/// a picture on a second curve parts from its window (#2033 filmed exactly
/// that). So the late answer is taken where nothing else moves: on the
/// landing COVER, which already waits for the page to be ready. When the page
/// fits and the flight did not, the cover becomes the page window it would
/// have been (`lateFramed(by:)`), at fit 0 — the picture covering the window,
/// pixel for pixel the cover as it was — and the crop opens to the fitted
/// picture on the flight's spring (`settleIntoFraming`). The cover is then
/// the page's composition and is dropped onto an identical page.
///
/// A warm open, a filling page and every dismissal never reach this: their
/// flight already has the framing the page has.
extension ZoomFlight {
    /// This flight as a page window around its picture, built in place of the
    /// filling card, when it took off filling and the page now FITS. Nil when
    /// nothing changes: the flight is already a window, the page fills
    /// (`framing` nil), or the card is in no view.
    ///
    /// The window takes the card's frame and place, and the card goes inside
    /// it covering it (fit 0), so the screen does not change. The chrome
    /// replica moves to the window, which spans the page as the card did: in
    /// the card it would shrink with the picture.
    ///
    /// #2748: a flight that took off COVERING its page's picture area (a post
    /// not held yet) is re-framed too when the page
    /// fits after all: a new window takes the old one's place, the picture
    /// kept exactly where it stands, and the old window goes.
    func lateFramed(by framing: ZoomPageFraming?) -> ZoomFlight? {
        guard let framing, let host = card.superview else { return nil }
        let refits = isFramed && self.framing?.fillsArea == true && framing.pictureArea != nil && !framing.fillsArea
        guard !isFramed || refits else { return nil }
        let index = host.subviews.firstIndex(of: card) ?? host.subviews.count
        let frame = card.frame
        let resizing = card.autoresizingMask
        let corner = card.layer.cornerRadius
        let standing = mediaCard.frame
        let window = ZoomPageWindowCard(
            media: mediaCard, framing: framing, frame: frame, contentPlacesItself: contentPoser.placesItself
        )
        window.autoresizingMask = resizing
        window.isUserInteractionEnabled = false
        window.accessibilityElementsHidden = true
        window.setZoomCornerRadius(corner)
        window.rimWidths = (sourceFrame.width, pageFrame.width)
        host.insertSubview(window, at: min(index, host.subviews.count))
        if let chrome { window.addSubview(chrome) }
        // The window is the outline now (#2949): the card inside it is not.
        ZoomFlightOutline.transfer(from: card, to: window, outline: mediaCard.zoomRestingOutline)
        if refits {
            // The same place in a window of the same frame: nothing moves.
            mediaCard.frame = standing
            card.removeFromSuperview()
        }
        let fitted = framing.mediaRect(inWindowOfSize: frame.size, fit: 1)
            .offsetBy(dx: frame.minX, dy: frame.minY)
        return ZoomFlight(
            card: window, mediaCard: mediaCard, framing: framing,
            chrome: chrome, shadow: shadow,
            sourceFrame: sourceFrame, pageFrame: frame, mediaFrame: fitted,
            liveMediaSize: liveMediaSize, reservedLiveMediaSurface: reservedLiveMediaSurface,
            contentPoser: contentPoser
        )
    }

    /// Opens a late-framed cover's picture from the page's crop to the page's
    /// fitted composition, on the flight's spring without its overshoot: the
    /// page waits underneath, and the picture comes to rest on it rather than
    /// past it. The same page pose every present lands on.
    func settleIntoFraming(then done: @escaping () -> Void) {
        let radius = ZoomFlight.screenCornerRadius(behind: card)
        let animator = UIViewPropertyAnimator(
            duration: ZoomFlight.springDuration,
            timingParameters: UISpringTimingParameters(dampingRatio: 1)
        )
        animator.addAnimations { poseAsPage(cornerRadius: radius) }
        animator.addCompletion { _ in done() }
        animator.startAnimation()
    }
}

/// The present's landing cover, from the moment the page is ready to the
/// moment it is gone: settled into the page's framing if that arrived after
/// take-off, then its live surface handed to the page and the cover dropped.
@MainActor
enum ZoomLandingCover {
    /// `lease` is the cover's (`ZoomLandingLeftovers`): a late-framed cover is
    /// a new view, so it is leased in its place, and a lease ended while the
    /// picture settles (a close began, the page was re-pointed) has already
    /// taken the window away and hands nothing over. `done` runs once the
    /// cover is gone, whichever way.
    static func settle(
        _ flight: ZoomFlight, lease: ZoomLandingLeftovers.Lease?,
        destination: (any ZoomTransitionDestination)?, then done: @escaping () -> Void = {}
    ) {
        let picture = (flight.mediaCard.zoomCoverSurface as? UIImageView)?.image
        guard let framed = flight.lateFramed(by: destination?.zoomPageFraming(sourcePicture: picture)),
              let host = framed.card.superview
        else {
            drop(flight.card, lease: lease, destination: destination)
            done()
            return
        }
        #if DEBUG
        if LaunchArgument.zoomLiveLog.isPassed() {
            let aspect = framed.framing.map { NSCoder.string(for: $0.mediaAspect) } ?? "-"
            print("[zoom-live] cover late-framed \(aspect): settling before the drop")
        }
        #endif
        lease?.end(removingCard: false)
        let windowLease = ZoomLandingLeftovers.lease(framed.card, over: host)
        framed.settleIntoFraming {
            if windowLease.isLive { drop(framed.card, lease: windowLease, destination: destination) }
            done()
        }
    }

    /// `ZoomPresentSettlement.whenDestinationReady`, carried out.
    private static func drop(
        _ cover: any ZoomFlightCard, lease: ZoomLandingLeftovers.Lease?,
        destination: (any ZoomTransitionDestination)?
    ) {
        for action in ZoomPresentSettlement.whenDestinationReady(
            cardHasLiveSurface: cover.zoomLiveMediaSurface != nil
        ) {
            switch action {
            case .adoptSurfaceToDestination:
                if let surface = cover.zoomLiveMediaSurface {
                    destination?.zoomAdoptLiveMediaView(surface)
                }
            case .dropCover:
                lease?.end(removingCard: false)
                cover.removeFromSuperview()
            default:
                break // the scheduled phase's business
            }
        }
    }
}
