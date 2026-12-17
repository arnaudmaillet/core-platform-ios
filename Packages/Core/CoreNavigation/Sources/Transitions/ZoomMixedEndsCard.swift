import LaunchArguments
import UIKit

/// The hero's content for a close whose two ends differ (#2987, epic #2983):
/// the reader is a pager, so a text post opened from its row can be closed on
/// a photograph, a photograph opened from its tile on a text post, and a row
/// of words on another post's words. ONE flight for all of them: the window
/// flies from the page to the landing as every close does, and carries two
/// operands —
///
/// - the TILE's: the landing's own content as the source built it (the row's
///   live words, the tile's picture, the face), posed at its landing look for
///   the whole flight, so the landing is the same pixels;
/// - the PAGE's: the page's own content (`ZoomTransitionDestination
///   .makeZoomPageContent`) in the page's own composition — its ground,
///   its backdrop, its picture area (`ZoomPageFraming`) — so the first frame
///   is the page.
///
/// And an OPENING whose source's words are laid out at another width than
/// the page's (#2988: a tile of words, a shelf's card — `ZoomTwinContent`):
/// the tile's words fade out over the first 40 %, the ground alone, then the
/// page's come in, the same law the other way round.
///
/// ⚠️ NEVER TWO TEXTS ON SCREEN AT ONCE (the owner, 2026-12-16). Different
/// kinds (`.differentKind`): the tile's operand opaque behind for the whole
/// flight, the page's fading over it, so what departs fades over what it
/// lands on — at most one of them is words. Two posts' words
/// (`.differentLayout`): the page's words fade out over the first 40 %, the
/// ground alone, then the row's words come in — never a cross-fade of two
/// texts (`ZoomContentPose`).
///
/// ⚠️ THE WINDOW TAKES THE LANDING'S GROUND (`windowFraming`), from the
/// first frame of the close: the departing content fades over the colour it
/// lands on, never over black.
///
/// It places itself (`zoomContentPlacesItself`): it fills its window, and
/// it and each operand are placed from every pose, inside the pose's
/// animation block — a picture as the flight places one (`ZoomPageFraming.mediaRect`),
/// words by their own origin and scale (#2985). No layout pass in the air.
/// Its blend rides the flight's progress, so a grab, a scrub, a caught flight
/// and a cancel carry it with them.
@MainActor
final class ZoomMixedEndsCard: UIView, ZoomFlightCard {
    /// The landing's content, as the source built it.
    let tile: any ZoomFlightCard
    /// The page's content, inside the page's composition.
    let page: any ZoomFlightCard
    /// The page's composition around `page`: its ground and backdrop, the
    /// page's own pixels at the first frame (`ZoomPageWindowCard`, no rim).
    let pageWindow: ZoomPageWindowCard
    /// What the page's operand fades in: the page window's alpha is never
    /// written (see `placeOperands`).
    private let pageFade = UIView()
    /// The landing's ground over the tile's operand, while words of two
    /// posts fade through it (`.differentLayout`); clear for a different
    /// kind, whose landing stays opaque behind.
    private let tileVeil = UIView()
    let zoomContentRelation: ZoomContentRelation
    /// The window the flight flies around this content: the landing's
    /// ground, the whole window.
    let windowFraming: ZoomPageFraming
    private let tilePlacesItself: Bool
    private let pagePlacesItself: Bool
    /// The progress last posed: 1 the tile, 0 the page.
    private(set) var blend: CGFloat = 0

    /// `pageFraming`: how the page composes its content, nil for a page
    /// that fills (its content the whole window, on black).
    init(tile: Ends, page: Ends, pageFraming: ZoomPageFraming?, pageSize: CGSize) {
        self.tile = tile.content
        self.page = page.content
        zoomContentRelation = tile.drawsWords && page.drawsWords ? .differentLayout : .differentKind
        tilePlacesItself = tile.placesItself
        pagePlacesItself = page.placesItself
        let size = Self.usable(pageSize)
        let composition = pageFraming ?? .whole(on: .black)
        pageWindow = ZoomPageWindowCard(
            media: page.content, framing: composition, frame: CGRect(origin: .zero, size: size),
            contentPlacesItself: page.placesItself
        )
        let ground = tile.content.zoomContentGround ?? composition.backdrop.groundColor
        windowFraming = .whole(on: .ground(ground))
        super.init(frame: CGRect(origin: .zero, size: size))
        isUserInteractionEnabled = false
        clipsToBounds = true
        backgroundColor = ground
        addSubview(tile.content)
        tile.content.zoomCardDidEnterPageWindow()
        // The fades never change size: twice the page, clipped by this view.
        let fadeFrame = CGRect(x: 0, y: 0, width: size.width * 2, height: size.height * 2)
        for fade in [tileVeil, pageFade] {
            fade.frame = fadeFrame
            fade.isUserInteractionEnabled = false
            addSubview(fade)
        }
        tileVeil.backgroundColor = ground
        pageWindow.isUserInteractionEnabled = false
        pageFade.addSubview(pageWindow)
        // Each operand as its own end shows it, for the whole flight: the
        // row's cut at the landing, the page's at the page.
        self.tile.applyZoomContentPose(ZoomContentPose(
            relation: self.tile.zoomContentRelation, tileShare: 1, windowSize: size
        ))
        self.page.applyZoomContentPose(ZoomContentPose(
            relation: self.page.zoomContentRelation, tileShare: 0, windowSize: size
        ))
        placeOperands()
        applyZoomContentPose(ZoomContentPose(relation: zoomContentRelation, tileShare: 0, windowSize: size))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// One operand, as the flight read it.
    struct Ends {
        let content: any ZoomFlightCard
        let drawsWords: Bool
        let placesItself: Bool
        /// Its words are laid out at another width than the page's
        /// (`.differentLayout`, #2988): the page's words are always the
        /// other operand, on the opening as on the close.
        let laidOutApart: Bool

        /// `content` whose relation was read as `relation` (read once, at
        /// staging): words unless a different kind, placed by the flight
        /// when its relation says so — unless it said otherwise.
        @MainActor
        init(_ content: any ZoomFlightCard, relation: ZoomContentRelation) {
            self.content = content
            drawsWords = content.zoomContentDrawsWords ?? (relation != .differentKind)
            placesItself = content.zoomContentPlacesItself ?? !relation.flightPlacesContent
            laidOutApart = relation == .differentLayout
        }
    }

    // MARK: - The wrap

    /// The card a flight flies when its page is not the card's own content
    /// (#2987): `card` and the page's content, or nil — the same kind of the
    /// same post (the card's own flight), two pictures (the card's own
    /// blend), or a page with nothing to give. On a present only for words
    /// laid out apart (#2988): the page's words arrive as the other operand.
    static func wrapping(
        _ tile: Ends, presents: Bool, source: any ZoomTransitionSource,
        destination: (any ZoomTransitionDestination)?, pageFraming: ZoomPageFraming?, pageSize: CGSize
    ) -> ZoomMixedEndsCard? {
        guard let destination else { return nil }
        let pageWords = destination.zoomDismissalKind == .card
        let leaves = !presents && source.zoomDismissalLeavesAnotherPost
        guard pageNeedsItsOwnOperand(
            tileWords: tile.drawsWords, pageWords: pageWords, leavesAnotherPost: leaves,
            laidOutApart: tile.laidOutApart, presents: presents
        ), let content = destination.makeZoomPageContent()
        else { return nil }
        let page = Ends(content, relation: content.zoomContentRelation)
        let mixed = ZoomMixedEndsCard(tile: tile, page: page, pageFraming: pageFraming, pageSize: pageSize)
        #if DEBUG
        if LaunchArgument.zoomLiveLog.isPassed() {
            let ground = mixed.backgroundColor.map { String(describing: $0) } ?? "-"
            print("[mixed] \(presents ? "open" : "close") tileWords=\(tile.drawsWords) pageWords=\(page.drawsWords)"
                + " relation=\(mixed.zoomContentRelation) ground=\(ground)")
        }
        #endif
        return mixed
    }

    /// Whether a flight carries the page's own content beside the card: the
    /// card's words are laid out apart from the page's (#2988), on either
    /// leg; or, on a close, the two ends are different kinds, or both words
    /// of two posts. Two pictures blend inside their card; one post's words
    /// laid out alike are one view (#2985). Pure.
    nonisolated static func pageNeedsItsOwnOperand(
        tileWords: Bool, pageWords: Bool, leavesAnotherPost: Bool,
        laidOutApart: Bool = false, presents: Bool = false
    ) -> Bool {
        if tileWords, laidOutApart { return true }
        if presents { return false }
        return tileWords != pageWords || (tileWords && leavesAnotherPost)
    }

    // MARK: - Placing

    /// Itself and both operands for the window's size now, at `blend`:
    /// called from every pose, inside its animation block, right after the
    /// window's frame.
    ///
    /// ⚠️ A VIEW THAT IS RESIZED IS NEVER FADED, AND THE OTHER WAY ROUND.
    /// The pose's alphas are keyframes drawn after this in the same block
    /// (`ZoomContentPoser`), and keyframes on a view whose frame changed in
    /// that block dropped the frame's animation: the page window jumped to
    /// the landing's size at take-off, its picture cut to a strip in a
    /// full-size window (filmed). So the operands are resized here and
    /// faded through views of a fixed size (`pageFade`, `tileVeil`).
    private func placeOperands() {
        if let window = superview { frame = window.bounds }
        if !tilePlacesItself { tile.frame = bounds }
        // The landing's content as it lands: its own content, whole.
        tile.setZoomContentBlend(1)
        pageWindow.frame = bounds
        let composition = pageWindow.framing
        pageWindow.backdropView.frame = composition.pictureArea == nil
            ? pageWindow.bounds : composition.areaRect(inWindowOfSize: bounds.size)
        if !pagePlacesItself {
            page.frame = composition.mediaRect(inWindowOfSize: bounds.size, fit: 1 - blend)
        }
        // The page's content as the page shows it, riding the window.
        page.setZoomContentBlend(0)
    }

    private static func usable(_ size: CGSize) -> CGSize {
        size.width > 0 && size.height > 0 ? size : CGSize(width: 9, height: 16)
    }

    // MARK: - ZoomFlightContent

    var zoomContentPlacesItself: Bool? { true }
    var zoomContentDrawsWords: Bool? { tile.zoomContentDrawsWords }
    var zoomContentGround: UIColor? { backgroundColor }

    func setZoomContentBlend(_ t: CGFloat) {
        blend = min(max(t, 0), 1)
        placeOperands()
    }

    /// The operands' alphas, on the pose's law: the tile's behind, the
    /// page's over it (`ZoomContentPose`).
    func applyZoomContentPose(_ pose: ZoomContentPose) {
        tileVeil.alpha = 1 - pose.tileEnd
        pageFade.alpha = pose.pageEnd
    }

    /// In the flight's window: it fills it, and follows its size.
    func zoomCardDidEnterPageWindow() {
        guard let window = superview else { return }
        frame = window.bounds
        placeOperands()
    }

    // MARK: - ZoomFlightCard: the landing's answers

    var zoomRestingCornerRadius: CGFloat { tile.zoomRestingCornerRadius }
    var zoomRestingChrome: UIView? { tile.zoomRestingChrome }
    var zoomCoverSurface: UIView? { tile.zoomCoverSurface }
    var zoomRestingRim: ZoomRestingRim? { tile.zoomRestingRim }
    var zoomRestingOutline: ZoomRestingOutline? { tile.zoomRestingOutline }
    func setZoomCornerRadius(_ radius: CGFloat) { tile.setZoomCornerRadius(radius) }
    func applyZoomRestingShadow(to layer: CALayer) { tile.applyZoomRestingShadow(to: layer) }

    #if DEBUG
    /// The operands' alphas as the model holds them, tile's first. Tests.
    var debugAlphas: (tile: CGFloat, page: CGFloat) { (1 - tileVeil.alpha, pageFade.alpha) }
    /// The resized views' alphas, and the faded views' frames. Tests.
    var debugResizedAlphas: [CGFloat] { [tile.alpha, pageWindow.alpha] }
    var debugFadeFrames: [CGRect] { [tileVeil.frame, pageFade.frame] }
    #endif
}
