import UIKit

/// The flying unit for a page that FITS its picture (`ZoomPageFraming`): a
/// page window — clipped, rounded, page-shaped at the page end — holding the
/// page's backdrop and, over it, the source's own card as the picture.
///
/// ⚠️ THE WINDOW IS WHAT FLIES. Its frame runs between the source's tile rect
/// and the page rect exactly as the filling hero's card always has, so every
/// driver that moves "the card" — the present and tap-back springs, the grab's
/// centre and dip, the mid-air catch's transform and scrub, the landing cover,
/// every teardown — moves the whole composition by construction, and none of
/// them had to learn a second rect. (#255 flew the picture's FITTED rect
/// instead, inside an unclipped page-shaped box; on screen that is a small
/// letterboxed rectangle crossing the screen, and it was rejected.)
///
/// **What is inside, end to end.**
///
/// - At the TILE end the picture's card is the whole window: the source's own
///   aspect-fill crop, pixel for pixel the tile it takes off from. The backdrop
///   is behind it and entirely covered.
/// - At the PAGE end the picture's card is the fitted rect, centred, and the
///   backdrop fills the rest: the page's composition, pixel for pixel the page
///   it lands on (square picture corners; the window carries the display's).
/// - Between the two the picture's card moves linearly from one rect to the
///   other on the flight's own spring, so the crop OPENS UP as the window
///   grows and the backdrop is revealed in the bands as they appear.
///
/// ⚠️ WHY A CROP THAT OPENS, and not a cross-dissolve from the tile's crop to
/// the fitted composition. A dissolve between two framings of ONE picture is a
/// double exposure — every feature drawn twice at two scales, the whole window
/// long — which is precisely the defect `ZoomFlightCard
/// .holdAdoptedLiveMediaUntilLanding` records as "le média se redimensionne".
/// It would also need the picture twice, and a live clip exists once: the
/// surface the page is watching is the one flying. One picture, one geometry,
/// and no fade is the only version with nothing to hide at either end.
///
/// ⚠️ NO LAYOUT PASS PLACES THE PICTURE (the lesson #255 paid for twice). Only
/// the poses in `ZoomFlight` write `media.frame`, always inside the same
/// animation block as the window's own frame. A frame written from
/// `layoutSubviews` under a running property animator replaces the model the
/// animator's additive animations ride on, and the picture then jumps to its
/// landing position while its size is still in flight. The backdrop is a plain
/// autoresized view: it is not the picture, and it has no position of its own
/// to lose.
@MainActor
final class ZoomPageWindowCard: UIView, ZoomFlightCard {
    /// The source's own card, which draws the picture.
    let media: any ZoomFlightCard
    /// The page's shape and backdrop, fixed for the flight.
    let framing: ZoomPageFraming
    /// The page's ground — black bands, or the page's own prepared picture.
    let backdropView = UIImageView()
    /// The source's resting rim on the WINDOW's edge (#2773): the picture's
    /// card leaves its own off, so the viewer reads one outline — the window
    /// — with the white rim the face wore, fading as the window grows.
    let rimView = UIView()
    /// The window's width at the tile and at the page: what the rim's fade
    /// is measured against (`ZoomFlight.build` sets it).
    var rimWidths: (tile: CGFloat, page: CGFloat)?
    private var rimLink: CADisplayLink?
    /// The page of words riding over this window (#3229): told how much of it
    /// shows, from the window's drawn size. Nil for a page with a picture.
    weak var words: (any ZoomTransitionDestination)?
    /// The live page is on the screen over this window — false until it has
    /// something to show (a cold open).
    private(set) var wordsAreRiding = false
    /// The window's size at the source and at the page: what its drawn size
    /// is measured between (`ZoomWordsBlend.share`).
    var sizes: (source: CGSize, page: CGSize)?

    init(media: any ZoomFlightCard, framing: ZoomPageFraming, frame: CGRect) {
        self.media = media
        self.framing = framing
        super.init(frame: frame)
        // Clipped and rounded: this view IS the window now, and the card
        // inside it no longer reaches the window's edges at the page end.
        clipsToBounds = true
        layer.cornerCurve = .continuous
        isUserInteractionEnabled = false
        // Black under everything, so a backdrop picture that has not been
        // decoded yet shows the band colour a landscape page shows, not a hole.
        backgroundColor = ground
        backdropView.frame = bounds
        backdropView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        if framing.pictureArea != nil {
            // #2748: the backdrop covers the picture's area only, the window's
            // black under it; every margin flexible, so it keeps its share of
            // the window at every size, as the chrome replica's band does.
            backdropView.frame = framing.areaRect(inWindowOfSize: bounds.size)
            backdropView.autoresizingMask = [
                .flexibleWidth, .flexibleHeight, .flexibleLeftMargin, .flexibleRightMargin,
                .flexibleTopMargin, .flexibleBottomMargin,
            ]
        }
        backdropView.contentMode = .scaleAspectFill
        backdropView.clipsToBounds = true
        backdropView.backgroundColor = ground
        if case .picture(let image) = framing.backdrop { backdropView.image = image }
        addSubview(backdropView)
        media.autoresizingMask = []
        media.isUserInteractionEnabled = false
        media.frame = bounds
        addSubview(media)
        // Its ground is black now, not the source: see the requirement.
        media.zoomCardDidEnterPageWindow()
        rimView.frame = bounds
        rimView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        rimView.isUserInteractionEnabled = false
        rimView.layer.cornerCurve = .continuous
        if let rim = media.zoomRestingRim {
            rimView.layer.borderColor = rim.color.cgColor
            rimView.layer.borderWidth = rim.width
        } else {
            rimView.isHidden = true
        }
        addSubview(rimView)
    }

    // MARK: - The rim

    /// How much of the rim shows at `progress` from the tile (0) to the page
    /// (1): whole at the tile, gone a third of the way — so it rides the
    /// lift-off and is never a white frame round the page, and on the way
    /// back it comes in over the last third. Pure.
    nonisolated static func rimOpacity(progress: CGFloat) -> CGFloat {
        min(max(1 - 3 * progress, 0), 1)
    }

    /// The rim for the window as drawn at `width`, between the tile's width
    /// and the page's. Read off the presentation layer each frame
    /// (`rimTick`), so every driver — the springs, the grab, the catch, a
    /// scrub — fades it the same way with no pose of its own.
    func updateRim(width: CGFloat) {
        guard let widths = rimWidths, widths.page > widths.tile else { return }
        let progress = (width - widths.tile) / (widths.page - widths.tile)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rimView.layer.opacity = Float(Self.rimOpacity(progress: progress))
        CATransaction.commit()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        rimLink?.invalidate()
        rimLink = nil
        guard window != nil, (!rimView.isHidden && rimWidths != nil) || words != nil else { return }
        let link = CADisplayLink(target: ZoomRimLinkTarget(self), selector: #selector(ZoomRimLinkTarget.tick))
        link.add(to: .main, forMode: .common)
        rimLink = link
        rimTick()
    }

    fileprivate func rimTick() {
        let drawn = layer.presentation() ?? layer
        updateRim(width: drawn.frame.width)
        fadeWords(at: drawn.bounds.size)
    }

    // MARK: - A page of words (#3229)

    /// The window's own colour under everything: the page's ground for a page
    /// of words, else the black the page shows round a picture.
    private var ground: UIColor {
        if case .ground(let color) = framing.backdrop { color } else { .black }
    }

    /// The words and the source's face for a window drawn at `size`
    /// (`ZoomWordsBlend`). Never animated: it is set again each frame.
    func fadeWords(at size: CGSize) {
        guard let words, let sizes else { return }
        let face = media.zoomRestingFace
        let share = ZoomWordsBlend.share(of: size, source: sizes.source, page: sizes.page)
        UIView.performWithoutAnimation {
            wordsAreRiding = words.setZoomWordsOpacity(ZoomWordsBlend.words(at: share, over: face))
            media.alpha = ZoomWordsBlend.face(at: share, face)
        }
    }

    /// The fades of a present, handed to the render server with the flight.
    ///
    /// ⚠️ THE FRAMES AFTER A TAP ARE THE BUSIEST the main thread has: the page
    /// is laid out in them, the flight already moving. A fade written by the
    /// display link alone came 2 to 5 frames late — the mark stood alone in a
    /// large empty window, then the words all at once. The link still writes
    /// the same values underneath, so a flight caught mid-air
    /// (`stopOpeningFades`) goes on from its size.
    func startOpeningFades() {
        guard let words else { return }
        let face = media.zoomRestingFace
        media.layer.add(ZoomWordsBlend.opening { ZoomWordsBlend.face(at: $0, face) }, forKey: Self.openingFade)
        words.animateZoomWords(ZoomWordsBlend.opening { ZoomWordsBlend.words(at: $0, over: face) })
    }

    /// The present is no longer on its curve: a finger caught it.
    func stopOpeningFades() {
        guard media.layer.animation(forKey: Self.openingFade) != nil else { return }
        media.layer.removeAnimation(forKey: Self.openingFade)
        words?.animateZoomWords(nil)
    }

    private static let openingFade = "zoom.words.opening"

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - ZoomFlightCard

    /// The WINDOW's corner. The picture's card is rounded separately by the
    /// poses (its resting radius at the tile end, square on the page), so a
    /// driver that rounds "the card" rounds what the viewer reads as the card.
    func setZoomCornerRadius(_ radius: CGFloat) {
        layer.cornerRadius = radius
        rimView.layer.cornerRadius = radius
    }

    // Everything else is the picture's answer: a driver asking the window
    // whether it is drawing, what its surface is or what radius it rests at is
    // asking about the tile it impersonates.
    var zoomLiveMediaIsDrawing: Bool { media.zoomLiveMediaIsDrawing }
    var zoomLiveMediaDebugState: String { media.zoomLiveMediaDebugState }
    var zoomCoverSurface: UIView? { media.zoomCoverSurface }
    var zoomLiveMediaContentRect: CGRect? { media.zoomLiveMediaContentRect }
    var zoomLiveMediaNativeSize: CGSize? { media.zoomLiveMediaNativeSize }
    var zoomRestingCornerRadius: CGFloat { media.zoomRestingCornerRadius }
    var zoomRestingChrome: UIView? { media.zoomRestingChrome }
    var zoomLiveMediaSurface: UIView? { media.zoomLiveMediaSurface }
    func adoptZoomLiveMedia(_ mirror: (UIView) -> Bool) { media.adoptZoomLiveMedia(mirror) }
    func adoptZoomLiveMediaView(_ view: UIView) { media.adoptZoomLiveMediaView(view) }
    func zoomLiveMediaDidStall() { media.zoomLiveMediaDidStall() }
    /// While the source still shows the post under the window (a present's
    /// take-off, #3003), the window's black grounds would be the flash: clear
    /// until the frame-0 gate hides the source.
    func zoomSourceShowsUnderCard(_ shows: Bool) {
        // A page of words has no surface to wait for (#3229): its ground is
        // drawn from the first frame, or the window takes off clear.
        let clear = shows && words == nil
        backgroundColor = clear ? .clear : ground
        backdropView.backgroundColor = clear ? .clear : ground
        backdropView.isHidden = clear
        media.zoomSourceShowsUnderCard(shows)
    }
    func fadeInAdoptedLiveMedia(over duration: TimeInterval) { media.fadeInAdoptedLiveMedia(over: duration) }
    func holdAdoptedLiveMediaUntilLanding() { media.holdAdoptedLiveMediaUntilLanding() }
    func setZoomContentBlend(_ t: CGFloat) { media.setZoomContentBlend(t) }
    func setZoomLandingLiveMedia(_ view: UIView) { media.setZoomLandingLiveMedia(view) }
    var zoomPresentedContentBlend: CGFloat? { media.zoomPresentedContentBlend }
    func prepareZoomLiveMediaForFlight(destinationSize: CGSize) {
        media.prepareZoomLiveMediaForFlight(destinationSize: destinationSize)
    }
    var zoomStillMediaSurface: UIView? { media.zoomStillMediaSurface }
    var zoomStillMediaNativeSize: CGSize? { media.zoomStillMediaNativeSize }
    func prepareZoomStillMediaForFlight(destinationSize: CGSize) {
        media.prepareZoomStillMediaForFlight(destinationSize: destinationSize)
    }
    var zoomRestingRim: ZoomRestingRim? { media.zoomRestingRim }
    var zoomRestingFace: ZoomRestingFace { media.zoomRestingFace }
    var zoomRestingOutline: ZoomRestingOutline? { media.zoomRestingOutline }

    /// The WINDOW is the outline (#2949): it wears the mask, and its rim
    /// follows the outline rather than a circular corner.
    func applyZoomOutline(_ corner: ZoomOutlineCorner?) {
        ZoomOutlineLayers.mask(self, corner: corner)
        let rim = rimView.isHidden ? nil : media.zoomRestingRim
        ZoomOutlineLayers.stroke(rimView, corner: corner, width: rim?.width ?? 0, color: rim?.color.cgColor)
        rimView.layer.borderWidth = corner == nil ? rim?.width ?? 0 : 0
    }
}

/// The rim's display link target, weak: the link must not keep the window.
private final class ZoomRimLinkTarget: NSObject {
    weak var window: ZoomPageWindowCard?
    init(_ window: ZoomPageWindowCard) { self.window = window }
    @MainActor @objc func tick() { window?.rimTick() }
}
