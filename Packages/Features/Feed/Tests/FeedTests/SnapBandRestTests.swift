import QuartzCore
import Testing
import UIKit
@testable import Feed

/// The danmaku rests dimmed and comes up to full under a finger (#2759, the
/// owner on the device, 2026-12-06), like the page strip; and a closing
/// comments sheet never leaves the screen's radius on a card that stops
/// above the bar (#2748).
@MainActor
struct SnapBandRestTests {
    /// A view keeps its alpha as a Float: 0.65 reads back 0.6499999761…
    private static func atRest(_ view: UIView) -> Bool {
        abs(view.alpha - SnapBandRest.restingOpacity) < 0.001
    }

    /// At rest a little stronger than the strip; awake at full; back at rest
    /// at once for a new post.
    @Test func theBandRestsAndWakes() {
        let band = UIView()
        let rest = SnapBandRest(band: band)
        #expect(SnapBandRest.restingOpacity == 0.65)
        #expect(SnapBandRest.restingOpacity > SnapMediaPageBarView.restingOpacity)
        #expect(SnapBandRest.wakeDuration == SnapMediaPageBarView.wakeDuration)
        #expect(Self.atRest(band) && !rest.isAwake)
        rest.wake()
        #expect(band.alpha == 1 && rest.isAwake)
        rest.rest(animated: false)
        #expect(Self.atRest(band) && !rest.isAwake)
    }

    /// It watches the band's touches without taking them: the band's tap
    /// and scrub and the page's drags still get every touch.
    @Test func itNeverTakesTheBandsTouches() {
        let band = UIView()
        let rest = SnapBandRest(band: band)
        let touch = rest.debugTouch
        #expect(band.gestureRecognizers?.contains(touch) == true)
        #expect(!touch.cancelsTouchesInView && !touch.delaysTouchesBegan && !touch.delaysTouchesEnded)
        #expect(touch.minimumPressDuration == 0)
        #expect(rest.gestureRecognizer(touch, shouldRecognizeSimultaneouslyWith: UIPanGestureRecognizer()))
    }

    /// A page's band starts at rest, and a reused chrome puts it back there.
    @Test func aPagesBandStartsAtRest() {
        let chrome = SnapChromeView()
        #expect(Self.atRest(chrome.commentTicker))
        chrome.commentSurfaces.bandRest.wake()
        chrome.reset()
        #expect(Self.atRest(chrome.commentTicker))
    }

    /// A card stopping above the bar keeps square bottom corners under the
    /// sheet's bands; one reaching the screen's bottom takes its radius.
    @Test func aCardAboveTheBarKeepsSquareBottomCorners() {
        let above = SnapCommentsSheetPose.bandCorners(noTop: true, noBottom: true, roundsBottom: false)
        #expect(above.bottom.isEmpty)
        #expect(!above.left.contains(.layerMinXMaxYCorner) && !above.right.contains(.layerMaxXMaxYCorner))
        #expect(above.left.contains(.layerMinXMinYCorner) && above.right.contains(.layerMaxXMinYCorner))
        let full = SnapCommentsSheetPose.bandCorners(noTop: true, noBottom: true, roundsBottom: true)
        #expect(full.bottom == [.layerMinXMaxYCorner, .layerMaxXMaxYCorner])
        #expect(full.left.contains(.layerMinXMaxYCorner) && full.right.contains(.layerMaxXMaxYCorner))
    }
}
