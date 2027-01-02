import UIKit

/// When a sideways drag belongs to the stack's back swipe rather than to the
/// carousel under the finger: at its first item, where a rightward drag would
/// only stretch it (the owner's decision 4, #2843). The stack's pan covers the
/// whole surface; the carousel, which alone knows whether it has somewhere to
/// go, declines its own.
///
/// ⚠️ THE OTHER HALF IS THE SCREEN'S CLAIM (`UploadSwipes`): past its first
/// item the carousel keeps the drag, and the stack must not take it.
enum CarouselBackSwipe {
    /// Whether this drag belongs to the stack rather than to the carousel.
    ///
    /// The vertical test matters on the finalisation screen, where the strip
    /// sits inside a list: a mostly vertical drag that leans right is someone
    /// scrolling the page.
    static func yields(translation: CGPoint, isAtLeadingEdge: Bool) -> Bool {
        guard isAtLeadingEdge, abs(translation.x) > abs(translation.y) else { return false }
        return translation.x > 0
    }

    /// ⚠️ **NOT `contentOffset.x == 0`.** The finalisation strip centres its
    /// thumbnails with a computed `contentInset`, so at rest it sits at MINUS
    /// that inset; comparing against zero would call a resting strip scrolled and
    /// it would never yield at all.
    static func isAtLeadingEdge(_ scroller: UIScrollView) -> Bool {
        scroller.contentOffset.x + scroller.adjustedContentInset.left <= 0.5
    }

    /// Shared by both hosts below, which differ only in what they inherit from.
    static func shouldBegin(_ pan: UIPanGestureRecognizer, in scroller: UIScrollView) -> Bool {
        !yields(translation: pan.translation(in: scroller), isAtLeadingEdge: isAtLeadingEdge(scroller))
    }
}

/// The editor's full-bleed paging canvas.
final class CarouselCollectionView: UICollectionView {
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === panGestureRecognizer,
              let pan = gestureRecognizer as? UIPanGestureRecognizer
        else { return super.gestureRecognizerShouldBegin(gestureRecognizer) }

        guard CarouselBackSwipe.shouldBegin(pan, in: self) else { return false }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }
}

/// The finalisation screen's media strip, which is a plain scroll view holding a
/// stack rather than a collection view.
final class CarouselScrollView: UIScrollView {
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === panGestureRecognizer,
              let pan = gestureRecognizer as? UIPanGestureRecognizer
        else { return super.gestureRecognizerShouldBegin(gestureRecognizer) }

        guard CarouselBackSwipe.shouldBegin(pan, in: self) else { return false }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }
}
