import DesignSystem
import PostGrid
import ThreadKit
import UIKit

/// The full-screen media page's PICTURE AREA (#2748, the owner 2026-12-05;
/// the default since 2026-12-06, #2747's thread): the picture runs from the screen's top to the page
/// strip's line, the top of the bottom bar, and the bar stands on the
/// picture's blurred mirror (#3012, as Instagram's Reels; black until #3012).
///
/// ```
///   ┌──────────┐
///   │ picture  │  the area: the screen's top (under the status bar and ‹)
///   │          │  down to the strip's BOTTOM edge; framed in it
///   │══════════│  ← the page strip (#2252), drawn ON the picture
///   │( Add… )💬│  ← the comment row on the picture's mirror (`SnapBarGround`)
///   └──────────┘
/// ```
///
/// - **One source.** The page's card (`SnapMediaAreaPin`), the flight's
///   window (`SnapZoomDestination.zoomPageFraming`) and the tests read the
///   area here, from the same inputs the chrome places its strip with: the
///   screen's frozen safe-area bottom (the toolbar's zone and the home
///   indicator, `applyChromeInsets`) and the strip's line (`StripLine`):
///   midway between the caption and the comment field on the default
///   layout (#3060, `SnapChromeGeometry.midwayPageBarCenterOffset`), its own
///   seat over the bar otherwise (`SnapChromeGeometry.pageBarCenterOffset`).
///   The band and the mirror start at the strip's drawn bottom
///   (`SnapBarGround`), so they follow it.
/// - **The framing rule is unchanged** (`SnapMediaAspect`): the same
///   thresholds, measured inside the area instead of the screen. A 9:16 clip
///   loses about 9 % of its width instead of 18 % on an iPhone 18 Pro; on a
///   screen shorter than 9:16 once the bar is taken away (the iPhone SE) it
///   still fills, cropping a sliver at the top and bottom instead.
/// - **Off (a screen's `mediaAboveBar = false`, tests):** the whole page, as
///   before #2748 — every call site asks `isOn` first and changes nothing
///   when it is false.
@MainActor
enum SnapMediaArea {
    /// How far under the strip's bottom edge the picture runs, hidden by the
    /// black band, which starts at the strip's DRAWN bottom
    /// (`SnapBarGround`): the black edge is the strip's own, and a fraction
    /// of a point between this arithmetic and the strip's frame can never
    /// put a row of the track on the black (the owner's device, 2026-12-05:
    /// the track read half on the picture, half on the black).
    static let underStripOverlap: CGFloat = 1

    /// Where the page's chrome draws its strip, which the picture's bottom
    /// follows: the screen's layout decides (`SnapPageLayout.hasPageFooter`).
    enum StripLine: Equatable {
        /// Its own seat over the bar (#2301): the classic layout, a page no
        /// screen laid out (no footer).
        case own
        /// Midway between the caption's letters and the comment field (#3056,
        /// the owner 2026-12-21): the default layout's media page, on
        /// `scale`'s pixels, as the chrome centres it.
        case midway(scale: CGFloat)
    }

    /// Where the page strip's BOTTOM edge stands above the page's bottom,
    /// for a screen whose frozen safe-area bottom is `safeAreaBottom`.
    ///
    /// The chrome centres its strip below its margins line, which is the
    /// safe area plus the breath over the bar (`SnapActionColumn.bottomBreath`,
    /// in the frozen margins), by the line's offset; the strip's bottom is
    /// half its thickness below that centre.
    static func stripBottomInset(safeAreaBottom: CGFloat, strip: StripLine) -> CGFloat {
        let marginsAboveBottom = max(0, safeAreaBottom) + SnapActionColumn.bottomBreath
        let offset: CGFloat = switch strip {
        case .own: SnapChromeGeometry.pageBarCenterOffset()
        case let .midway(scale):
            SnapChromeGeometry.midwayPageBarCenterOffset(safeAreaBottom: safeAreaBottom, scale: scale)
        }
        return marginsAboveBottom - offset - SnapMediaPageBarView.thickness / 2
    }

    /// How far above the page's bottom the picture's card stops: the strip
    /// draws entirely over the picture, which runs `underStripOverlap` past
    /// its bottom edge, under the band.
    static func bottomInset(safeAreaBottom: CGFloat, strip: StripLine) -> CGFloat {
        max(0, stripBottomInset(safeAreaBottom: safeAreaBottom, strip: strip) - underStripOverlap)
    }

    /// The area in a page of `page` size: full width, from the top to the
    /// strip's bottom edge and the overlap under it. Empty for a page
    /// shorter than its bar.
    static func rect(in page: CGSize, safeAreaBottom: CGFloat, strip: StripLine) -> CGRect {
        let height = max(0, page.height - bottomInset(safeAreaBottom: safeAreaBottom, strip: strip))
        return CGRect(x: 0, y: 0, width: max(0, page.width), height: height)
    }

    /// The area as a share of the page (0…1), what a flight's page window
    /// scales with it (`ZoomPageFraming.pictureArea`). Nil for a degenerate
    /// page or area.
    static func unitRect(in page: CGSize, safeAreaBottom: CGFloat, strip: StripLine) -> CGRect? {
        let area = rect(in: page, safeAreaBottom: safeAreaBottom, strip: strip)
        guard page.width > 0, page.height > 0, area.height > 0 else { return nil }
        return CGRect(x: 0, y: 0, width: 1, height: area.height / page.height)
    }

    /// Where a picture of `aspect` (width : height) lands in `area` under the
    /// framing rule: aspect-fill for `.fill`, fitted and centred otherwise —
    /// what the page's card draws (`SnapMediaCardView.wholePictureRect`).
    static func pictureRect(aspect: CGSize, in area: CGRect) -> CGRect {
        guard aspect.width > 0, aspect.height > 0, area.width > 0, area.height > 0 else { return area }
        let framing = SnapMediaAspect.presentation(for: aspect)
        let fill = max(area.width / aspect.width, area.height / aspect.height)
        let fit = min(area.width / aspect.width, area.height / aspect.height)
        let scale = framing.fits ? fit : fill
        let size = CGSize(width: aspect.width * scale, height: aspect.height * scale)
        return CGRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2,
                      width: size.width, height: size.height)
    }

    /// The share of a filling picture the area crops away, width and height:
    /// how much of a 9:16 clip the viewer loses, for the issue's numbers.
    static func cropShare(aspect: CGSize, in area: CGRect) -> (width: CGFloat, height: CGFloat) {
        let picture = pictureRect(aspect: aspect, in: area)
        guard picture.width > 0, picture.height > 0 else { return (0, 0) }
        return (max(0, 1 - area.width / picture.width), max(0, 1 - area.height / picture.height))
    }
}

/// The page's card held to the picture area (#2748): pinned to the page's
/// stage as it always was, its bottom pin raised by the area's inset on a
/// media page when the flag is on. Off, or on a text page, the pin's
/// constant is never touched.
///
/// ⚠️ BY THE BOTTOM PIN'S CONSTANT, AND RELATIVE: the comments sheet spreads
/// the card past the page on every side through the same pins
/// (`SnapCommentsSheetPose.spreadCommentsSheetCard`), so the area moves the
/// constant by its own change and the sheet adds its spread to the area's
/// inset (`bottomInset`), never one overwriting the other.
@MainActor
final class SnapMediaAreaPin {
    /// The screen's answer (`SnapFeedViewController.pictureAreaStrip`),
    /// handed over with the insets (`SnapFeedCell.applyChromeInsets`): the
    /// strip's line the area stops under, nil when it is the whole page.
    var strip: SnapMediaArea.StripLine?
    var isOn: Bool { strip != nil }
    /// The inset the card stands at now: 0 when the area is the page.
    private(set) var bottomInset: CGFloat = 0
    private weak var card: UIView?
    private weak var stage: UIView?

    /// Pins `card` to `stage` edge to edge (`pin(to:)`), as the page always did.
    func install(_ card: UIView, in stage: UIView) {
        card.pin(to: stage)
        self.card = card
        self.stage = stage
    }

    /// The area for a page whose screen's frozen safe-area bottom is
    /// `safeAreaBottom`, on a media page (`hasMedia`) with the flag on; the
    /// whole page otherwise. `relayout` runs the change's layout, in one
    /// settled pass where a live surface needs one.
    func apply(safeAreaBottom: CGFloat, hasMedia: Bool, relayout: (() -> Void) -> Void = { $0() }) {
        var inset: CGFloat = 0
        if hasMedia, let strip { inset = SnapMediaArea.bottomInset(safeAreaBottom: safeAreaBottom, strip: strip) }
        guard inset != bottomInset, let card, let stage,
              let pin = stage.constraints.first(where: {
                  $0.firstItem === card && $0.secondItem === stage && $0.firstAttribute == .bottom
              })
        else { return }
        let previous = bottomInset
        bottomInset = inset
        relayout {
            pin.constant += previous - inset
            if card.window != nil { stage.layoutIfNeeded() }
        }
    }
}
