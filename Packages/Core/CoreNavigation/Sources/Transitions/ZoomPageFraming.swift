import UIKit

/// How a destination page draws its picture when it does NOT fill the page —
/// the description a hero needs to fly the page's own composition instead of
/// a full-screen crop of the picture.
///
/// A page that fills answers nil (`ZoomTransitionDestination.zoomPageFraming`)
/// and every flight is exactly the flight that existed before pages could fit:
/// one card, aspect-fill of its own bounds, landing on the page rect.
///
/// A page that FITS shows the whole picture, centred, on a backdrop that fills
/// the rest of the page. The flight then flies a PAGE WINDOW
/// (`ZoomPageWindowCard`): page-shaped at the page end, with this backdrop and
/// the picture already fitted inside it — the composition itself is what
/// animates, never the picture's bare rect with bands painted around it
/// afterwards. (The fitted-rect hero of #255 was rejected on sight: a small
/// landscape rectangle crossing the screen reads as a thumbnail, not as the
/// page the viewer is opening.)
///
/// A page whose picture stops short of the page (#2748, the feed's media
/// page: the picture ends at the progress strip, the bottom bar on black) names its PICTURE AREA, and fills or fits the picture there:
/// a filling picture flies a window too, its picture covering the area, the
/// window's black under it. Nil — every page before it — is the whole page.
public struct ZoomPageFraming {
    /// What fills the page around the fitted picture.
    public enum Backdrop {
        /// Plain black bands — a landscape picture.
        case black
        /// A picture, already prepared by the page exactly as the page draws
        /// it (for a feed page: a stretched, heavily blurred, darkened copy of
        /// the media). Drawn aspect-FILL of the window at every size.
        ///
        /// ⚠️ THE PAGE'S OWN PIXELS, not a second rendition of them. The flight
        /// hands over to the page (and the page to the flight) at full screen,
        /// and two blurs of the same photograph computed two ways differ by
        /// exactly the amount a viewer sees as a flash at the hand-over.
        case picture(UIImage)
        /// The page's own ground colour (#2984): what a page of words stands
        /// on, so a window whose content is not drawn yet, or is between two
        /// runs of words (`ZoomContentRelation.differentLayout`), shows the
        /// page's ground — never a black or an empty window.
        case ground(UIColor)

        /// The colour under everything in the window: black, but for a
        /// page that stands on a ground of its own.
        public var groundColor: UIColor {
            if case .ground(let color) = self { return color }
            return .black
        }
    }

    /// The picture's shape (width : height) — what the page fits.
    public let mediaAspect: CGSize
    public let backdrop: Backdrop
    /// Where the page draws its picture, as a share of the page (0…1 on both
    /// axes), scaled with the window like the chrome replica; nil for the
    /// whole page. The backdrop covers it, and only it (#2748).
    public let pictureArea: CGRect?
    /// The picture COVERS `pictureArea` (aspect-fill) instead of fitting in
    /// it. Only with an area: a page that fills the whole page answers nil.
    public let fillsArea: Bool

    /// Nil for a degenerate aspect: there is no picture to fit, and the caller
    /// flies the filling hero rather than a window around nothing. An area
    /// outside the page, or empty, is no area.
    public init?(mediaAspect: CGSize, backdrop: Backdrop, pictureArea: CGRect? = nil, fillsArea: Bool = false) {
        guard mediaAspect.width > 0, mediaAspect.height > 0,
              mediaAspect.width.isFinite, mediaAspect.height.isFinite
        else { return nil }
        self.mediaAspect = mediaAspect
        self.backdrop = backdrop
        let area = pictureArea.flatMap { area in
            area.width > 0 && area.height > 0 && CGRect(x: 0, y: 0, width: 1, height: 1).contains(area) ? area : nil
        }
        self.pictureArea = area
        self.fillsArea = fillsArea && area != nil
    }

    /// A page whose content covers the whole window, on `backdrop` (#2987):
    /// a mixed close's window on the landing's ground, a page that fills.
    /// Its aspect is unused: the content covers its area, the whole window.
    static func whole(on backdrop: Backdrop) -> ZoomPageFraming {
        ZoomPageFraming(wholeOn: backdrop)
    }

    private init(wholeOn backdrop: Backdrop) {
        mediaAspect = CGSize(width: 1, height: 1)
        self.backdrop = backdrop
        pictureArea = CGRect(x: 0, y: 0, width: 1, height: 1)
        fillsArea = true
    }

    /// The picture's area in a window of `size`: the share, scaled to it.
    public func areaRect(inWindowOfSize size: CGSize) -> CGRect {
        guard let area = pictureArea else { return CGRect(origin: .zero, size: size) }
        return CGRect(
            x: area.minX * size.width, y: area.minY * size.height,
            width: area.width * size.width, height: area.height * size.height
        )
    }

    /// The picture's rect at the PAGE end in a window of `size`: covering its
    /// area, or fitted in it and centred there.
    public func pageEndMediaRect(inWindowOfSize size: CGSize) -> CGRect {
        let area = areaRect(inWindowOfSize: size)
        if fillsArea { return area }
        let fitted = ZoomTransitionGeometry.fittedMediaSize(aspect: mediaAspect, in: area.size)
        return CGRect(
            x: area.midX - fitted.width / 2, y: area.midY - fitted.height / 2,
            width: fitted.width, height: fitted.height
        )
    }

    /// `ZoomTransitionGeometry.pageWindowMediaRect` for this page: from the
    /// window's bounds (`fit == 0`, the tile) to the page end's rect (`1`),
    /// edge by edge. Without an area it IS that function: the centred blend.
    public func mediaRect(inWindowOfSize size: CGSize, fit: CGFloat) -> CGRect {
        guard pictureArea != nil else {
            return ZoomTransitionGeometry.pageWindowMediaRect(window: size, aspect: mediaAspect, fit: fit)
        }
        return Self.blend(CGRect(origin: .zero, size: size), pageEndMediaRect(inWindowOfSize: size), fit)
    }

    /// `ZoomTransitionGeometry.interpolatedWindowMediaRect` for this page: the
    /// blend of the page end's rect in the detached page and the whole landing
    /// tile — the curve the release spring continues on.
    public func interpolatedMediaRect(from startWindow: CGSize, to landing: CGSize, progress: CGFloat) -> CGRect {
        guard pictureArea != nil else {
            return ZoomTransitionGeometry.interpolatedWindowMediaRect(
                from: startWindow, to: landing, aspect: mediaAspect, progress: progress
            )
        }
        return Self.blend(pageEndMediaRect(inWindowOfSize: startWindow), CGRect(origin: .zero, size: landing), progress)
    }

    /// `from` at 0, `to` at 1, edge by edge; `t` clamped.
    private static func blend(_ from: CGRect, _ to: CGRect, _ t: CGFloat) -> CGRect {
        let t = min(max(t, 0), 1)
        return CGRect(
            x: from.minX + (to.minX - from.minX) * t, y: from.minY + (to.minY - from.minY) * t,
            width: from.width + (to.width - from.width) * t, height: from.height + (to.height - from.height) * t
        )
    }
}
