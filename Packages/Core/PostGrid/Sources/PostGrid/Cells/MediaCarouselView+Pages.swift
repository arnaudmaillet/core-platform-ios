import UIKit

/// What a host draws BESIDE the pages, in step with them (#3012): the media
/// page's bar stands on a blurred mirror of the picture, and in a collection
/// that mirror is a strip of every page's picture, moved by the same scroll
/// (`onScrollPosition`) — never a picture that changes once the page has
/// landed.
extension MediaCarouselView {
    /// The distance between two pages' origins: the page and its gutter.
    public var pageStride: CGFloat { stride }

    /// The image page `index` is showing, nil before it has one.
    public func renderedCover(onPage index: Int) -> UIImage? {
        pageViews.indices.contains(index) ? pageViews[index].cover.image : nil
    }

    /// How page `index` frames its picture, nil for a page that is not there.
    public func framing(onPage index: Int) -> MediaFraming? {
        pageViews.indices.contains(index) ? pageViews[index].framing : nil
    }
}
