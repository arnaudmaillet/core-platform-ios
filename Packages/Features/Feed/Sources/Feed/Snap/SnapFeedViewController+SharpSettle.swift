import UIKit

// MARK: - The sharp settle (#3052, part B)

/// The screen's side of `SnapSharpSettle`: the pager delegate's release and
/// its landing, when the pager settles itself. With `-snap-sharp-settle-off`,
/// `sharpSettle` is nil and none of this runs.
extension SnapFeedViewController {
    /// The pager's own settle; nil when the pager pages with UIKit's.
    var sharpSettle: SnapSharpSettle? { (collectionView as? SnapFeedCollectionView)?.sharpSettle }

    /// `scrollViewWillEndDragging` with the sharp settle: the page chosen,
    /// UIKit held where the finger left it, and the release read by the hold
    /// as before (#2855).
    func releaseSharply(
        _ sharp: SnapSharpSettle, _ scrollView: UIScrollView, velocity: CGFloat,
        targetContentOffset: UnsafeMutablePointer<CGPoint>
    ) {
        let from = settledPageIndex
        let landing = sharp.release(
            scrollView, velocity: velocity, ceiling: reachableCeiling(),
            driveTarget: pagerDrive.takeSeizedOrigin(), targetContentOffset: targetContentOffset
        )
        #if DEBUG
        SnapSwipeTrace.log(String(format: "sharp release v=%.2f from=%d landing=%d y=%.0f",
                                  velocity, from, landing, scrollView.contentOffset.y))
        #endif
        // Past the last post loaded, a "next" waits for the page (#2855).
        pageLoaders.pagerReleased(scrollView, velocityY: velocity)
        SnapPageSignposts.released(velocity: velocity, fromPage: from)
    }

    /// `scrollViewDidEndDragging` with the sharp settle: the release settled,
    /// landing as a deceleration does (`scrollViewDidEndDecelerating`). False
    /// when it held none — a release past an end, UIKit's bounce.
    func startSharpSettle(_ sharp: SnapSharpSettle, _ scrollView: UIScrollView) -> Bool {
        sharp.start(scrollView) { [weak self] in
            guard let self else { return }
            #if DEBUG
            SnapSwipeTrace.log("sharp landed y=\(Int(collectionView.contentOffset.y))")
            #endif
            scrollViewDidEndDecelerating(collectionView)
        }
    }
}
