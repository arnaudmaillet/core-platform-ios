import CoreNavigation
import DesignSystem
import Instrumentation
import LaunchArguments
import MediaPlayback
import PostGrid
import Transitions
import UIKit

/// The For You grid's hero card: what a mosaic brick looks like, as a
/// free-standing view the transition can fly.
///
/// The map pin can hand the hero its *actual* face (`PinCardView` is both the
/// pin and the card). A grid tile can't — its face is a `UICollectionViewCell`
/// the collection view owns and recycles — so this is a deliberate twin, and it
/// only stays a twin because it borrows the same constants from `PostGrid`
/// rather than restating them: the brick's 10pt continuous rounding, and the
/// counter overlay's glyphs, font and inset.
///
/// Layer order (bottom → top): cover image, DEPARTURE cover image, live video
/// surface, resting chrome (the brick's like count, or a row card's caption).
/// The flight fades the resting chrome out as the card leaves the grid and back
/// in as it returns, so a landed brick never pops its furniture on.
///
/// **Which half of the card belongs to which end of the flight.** The card's own
/// cover, its floor colour and its rounding are the TILE — the source end, and
/// `setZoomContentBlend`'s `t == 1`. The departure cover and the live surface are
/// both the PAGE at the other end (`t == 0`): on a dismissal the surface is the
/// picture the viewer is actually watching and the cover is that page's poster,
/// which is why the cover sits beneath it. Only the cover is in the FADE, though
/// — the surface owns its own alpha and needs no help covering the card, so the
/// blend leaves it alone (`applyBlend`). The counter belongs to neither end.
final public class PostGridFlightCard: UIView {
    /// Which surface the card is impersonating. The two pages present media
    /// differently, and a hero that flew from both with one set of constants
    /// would be a twin of neither.
    public enum Style {
        /// A grid brick: the layout's tile corners, its like count overlaid on
        /// the media.
        case tile
        /// The preview inside a timeline row: 12pt corners, and NO counters —
        /// that row shows its metrics in a line *below* the media, so overlaying
        /// them on the flight would conjure furniture the source never had.
        case listMedia

        public var cornerRadius: CGFloat {
            switch self {
            case .tile: PostGridFlightCard.tileCornerRadius
            case .listMedia: PostGridListRowCell.mediaCornerRadius
            }
        }

        var showsCounters: Bool { self == .tile }
    }

    /// Matches the rounding the Discover grid gives its tiles, so the card is
    /// the brick's twin rather than its approximation.
    ///
    /// Sourced from the layout rather than restated as a literal: the card, the
    /// tile and the hoisted dismissal surface (For You's root, until #2453) all
    /// had to round identically, and three copies of one number is how they
    /// drift apart. When this was written every flight this card served
    /// departed from the For You grid — the profile gallery had no zoom source
    /// — so the chaotic layout's pairing was unconditionally the right one.
    static public let tileCornerRadius = ChaoticSliceLayout.harmonisedCornerRadius

    private let style: Style
    /// The source's own rounding when it is not the style's — a disc's half
    /// side (`SnapFeedHeroOrigin.cornerRadius`). Nil keeps the style's.
    private let restingCornerRadius: CGFloat?
    /// Whether a live surface has been adopted, tracked explicitly rather than
    /// inferred from `videoRenderView.isHidden`.
    ///
    /// `isHidden` used to carry both meanings at once, and they have since
    /// diverged: `VideoRenderView.revealOnFirstFrame()` keeps a surface hidden
    /// until it has a frame, so "hidden" now means "not ready YET" as well as
    /// "no media at all". Reading the flag for the second meaning made the card
    /// disown a surface it genuinely had — and `ZoomFlight` gates
    /// `prepareZoomLiveMediaForFlight` on this, which is what gives the surface
    /// its size. The card then flew a zero-sized layer over a dark background,
    /// which is a black frame at the moment the feed hands over.
    fileprivate var hasAdoptedLiveMedia = false
    private let imageView = UIImageView()
    /// The half of the blend that MOVES: everything the landing draws, above
    /// everything the departure draws (a donated live surface included), faded
    /// in as one unit. See the note where it is added.
    private let landingPane = UIView()
    /// The landing's still, at the bottom of the pane — the floor under a live
    /// surface that has not produced its first frame, and the whole operand
    /// when the landing has no clip.
    private let landingCoverView = UIImageView()
    /// The landing's own moving picture, when one could be joined.
    private weak var landingLiveView: UIView?
    /// The size `landingLiveView` was laid out at, once — see where it is set.
    private var landingLayoutSize: CGSize = .zero
    /// The PAGE's cover — the blend's second operand, empty and hidden until a
    /// flight hands one in (`setDeparturePicture`).
    ///
    /// ABOVE the tile's cover because the blend only ever moves the alpha of
    /// whichever operand is on TOP and leaves the other fully opaque beneath it
    /// (see `applyBlend`). BELOW the live surface because on a dismissal that
    /// surface is the departing page's own moving picture and this is nothing
    /// but its poster — burying the video under a still would fly a frozen frame
    /// for the whole flight, which is the regression the live media work exists
    /// to prevent.
    private let departureCoverView = UIImageView()
    /// The floor the card rests on, kept so `applyContentFloor` can put it back.
    ///
    /// Not re-derivable from `backgroundColor`: the hot-adopt path clears that
    /// property, so by the time anything needs the resting value it is gone.
    private let restingBackground: UIColor
    /// Whether the card is flying a donated surface that ALREADY had a frame at
    /// adopt — the case that earns the transparent floor, and the only case
    /// `applyContentFloor` has to weigh the blend against.
    private var fliesHotLiveMedia = false
    /// Whether a framed flight put this card in a page window — see
    /// `zoomCardDidEnterPageWindow` and `applyContentFloor`.
    private var isInPageWindow = false
    /// The card's own surface, used when it has to mirror. Replaced by a
    /// donated one whenever the source can hand over the layer it is already
    /// rendering — see `adoptZoomLiveMediaView`.
    private(set) var videoRenderView: VideoRenderView = {
        let view = VideoRenderView()
        #if DEBUG
        view.debugLabel = "card"
        #endif
        return view
    }()
    /// The source's furniture — a brick's like count, a row card's caption —
    /// in one view so the flight can fade it as a unit.
    ///
    /// ⚠️ NO PLAY GLYPH, ON ANY CARD, AT EITHER END. The card used to carry a
    /// `play.fill` badge for a single-video brick, a copy of a badge the tile
    /// itself dropped long ago (`PostGridTileCell` draws its count and nothing
    /// else). So the one place a viewer ever saw that glyph was the transition
    /// window — lit at the source end of every video open and of every close
    /// back onto one, over a tile that never wore it. Reported, and removed
    /// rather than re-gated: the card is the tile's twin, and a twin draws
    /// nothing its original does not.
    private let restingChromeView = UIView()
    /// Whether the card wears the source's furniture at all — see
    /// `leaveFurnitureBehind`.
    private var wearsFurniture = true
    /// The count's font — internal because the sound sheet's tile draws the
    /// count this card lands on, and must draw it in the same type.
    static public let metaFont = UIFont.scaledFont(forTextStyle: .caption2, weight: .semibold)
    private let likes = PostMetricLabel(
        symbol: LikesSymbol.glyph, font: metaFont, color: .white, shadowed: true
    )
    /// The brick's gradient behind its count (#1509), so the twin draws it
    /// too and the landing swaps nothing. Built with the count.
    private var countGradient: PostTileCountGradientView?

    /// Whether the card's own picture IS the post — every tile and row. False
    /// for a source that draws something else in the post's place: a friend's
    /// FACE (`SnapFeedHeroOrigin.pagePicture`).
    ///
    /// ⚠️ It changes what counts as the far end of the blend. A tile flying
    /// the page's live video home is flying its OWN post, which the landing
    /// adopts — nothing to blend. A face flying it is not: the video is the
    /// page, the face is somewhere else, and with no still to hand in (a
    /// video page has none, and the post's thumbnail may not be in memory)
    /// the card flew the clip all the way into the disc and cut to the face
    /// in the landing frame. For a face, a live surface is a departure
    /// operand on its own, and the face rises over it.
    private let drawsPost: Bool

    /// - Parameter cornerCurve: the source's own curve, for a source that
    ///   supplies its own `cornerRadius` and is NOT a disc — nil keeps the
    ///   rule below (the style's squircle, or a circle for a disc).
    /// - Parameter viewerStake: what the viewer has staked on the post, on a
    ///   brick whose heart shows it (`PostGridTileCell.setViewerStake`) — the
    ///   count's heart is the points' red once there is any, as on the brick.
    ///   0 draws the readout's white heart.
    public init(
        post: GalleryPost,
        cover: UIImage?,
        style: Style,
        cornerRadius: CGFloat? = nil,
        cornerCurve: CALayerCornerCurve? = nil,
        drawsPost: Bool = true,
        viewerStake: Int = 0
    ) {
        self.style = style
        self.drawsPost = drawsPost
        restingCornerRadius = cornerRadius
        // Video bricks keep a dark floor, exactly as the tile cell does: the
        // poster may be unrenderable and the glyph needs a stage.
        restingBackground = PostGridTileCell.fillColor(for: post)
        super.init(frame: .zero)
        #if DEBUG
        // Balanced in deinit: a card alive after its flight settled is the
        // hero census's `cards` count, asserted zero by the UI suites.
        ZoomDebugCensus.increment(ZoomDebugCensus.Key.flightCard)
        #endif
        clipsToBounds = true
        backgroundColor = restingBackground
        layer.cornerRadius = cornerRadius ?? style.cornerRadius
        // A disc is a circle, not a squircle: its curve must match the
        // avatar it leaves from or the corners pinch at takeoff.
        //
        // ⚠️ AND A SOURCE WITH ITS OWN RADIUS IS NOT ALWAYS A DISC. The sound
        // sheet's tiles round at a fixed 12pt SQUIRCLE; read as a disc, the
        // card landed on them with circular corners — a few points of corner
        // swapped for the tile's in the frame the card went. Such a source
        // names its curve (`SnapFeedHeroOrigin.cornerCurve`).
        layer.cornerCurve = cornerCurve ?? (cornerRadius == nil ? .continuous : .circular)

        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.image = cover
        imageView.frame = bounds
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(imageView)

        departureCoverView.contentMode = .scaleAspectFill
        departureCoverView.clipsToBounds = true
        // OPAQUE ground, and the same one the card rests on. An operand that is
        // see-through anywhere sums with the other to a half-drawn frame, which
        // is precisely what the fade law forbids; the matching ground also makes
        // the two letterbox identically at every size the card passes through.
        departureCoverView.backgroundColor = restingBackground
        departureCoverView.isHidden = true
        departureCoverView.frame = bounds
        departureCoverView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(departureCoverView)

        videoRenderView.frame = bounds
        videoRenderView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        videoRenderView.clipsToBounds = true
        videoRenderView.isHidden = true
        addSubview(videoRenderView)

        // ⚠️ ABOVE THE LIVE SURFACE, and that is the whole point of it existing.
        //
        // The blend used to be one channel: the departure on top, fading off to
        // reveal the card's own picture beneath. For two stills that reads as
        // the cross-dissolve it is. It reads as NOTHING when the departure is a
        // running video, because a donated surface sits above both operands and
        // covers them at every instant — so the landing simply appeared, whole,
        // in the frame the card was removed. Filmed, and predicted in writing by
        // `setDeparturePicture`'s own caller contract before it was.
        //
        // `PinCardView` solves this by fading its surface with the departure.
        // This card cannot: its surface arrives DONATED and already running,
        // and `VideoRenderView.revealOnFirstFrame` owns that alpha — two drivers
        // on one property is a defect this codebase has already lived through.
        //
        // So the moving half changes ends. The departure — cover or live
        // surface — stays whole underneath, and the LANDING rises over it. That
        // is also the rule stated for every transition on this screen: never
        // fade the source, fade the destination in over it. One mechanism now
        // serves the still case and the video case, and nothing writes the
        // surface's alpha.
        // ⚠️ A PANE, not a bare image view, and the reason is the alpha.
        //
        // The rising operand has to be able to be a live PLAYER: a landing that
        // is a clip deserves the clip, not a thumbnail of it. But a live
        // surface's alpha belongs to `revealOnFirstFrame`, so the blend cannot
        // move it. Fading a CONTAINER moves both operands as one and touches
        // neither's own alpha — the still underneath covers the instant before
        // the surface has a frame, and the two rise as a single opaque unit.
        landingPane.backgroundColor = restingBackground
        landingPane.isUserInteractionEnabled = false
        landingPane.clipsToBounds = true
        landingPane.isHidden = true
        landingPane.alpha = 0
        landingPane.frame = bounds
        landingPane.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(landingPane)

        landingCoverView.contentMode = .scaleAspectFill
        landingCoverView.clipsToBounds = true
        // Opaque, and on the same ground as the other operand, so the two
        // letterbox identically at every size the card passes through.
        landingCoverView.backgroundColor = restingBackground
        landingCoverView.image = cover
        landingCoverView.frame = landingPane.bounds
        landingCoverView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        landingPane.addSubview(landingCoverView)

        restingChromeView.isUserInteractionEnabled = false
        restingChromeView.frame = bounds
        restingChromeView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(restingChromeView)

        // ⚠️ THE CARD WEARS WHAT THE SOURCE WORE, and nothing else. A timeline
        // row shows no furniture on its media at all (the note on
        // `showsCounters`); a brick shows ONE count, its likes, closing the row
        // at its trailing foot — `PostGridTileCell`'s `likes`, same glyph,
        // font, insets. The card used to wear the heart-and-eye pair the tile once
        // had, on the other side, so every landing swapped one set of
        // furniture for another in the frame the card was removed.
        guard style.showsCounters else { return }
        let gradient = PostTileCountGradientView()
        gradient.isUserInteractionEnabled = false
        restingChromeView.addSubview(gradient)
        countGradient = gradient
        likes.set(post.reactionCount)
        if viewerStake > 0 { likes.setGlyph(systemName: LikesSymbol.glyph, color: LikesSymbol.tint) }
        likes.constrain(in: restingChromeView) { parent in
            likes.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -8)
            likes.bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -7)
            likes.leadingAnchor.constraint(greaterThanOrEqualTo: parent.leadingAnchor, constant: 8)
        }
    }

    @available(*, unavailable)
    required public init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Lays the SOURCE's furniture over the card — a Following card's caption
    /// over its foot (`SnapFeedHeroOrigin.restingOverlay`). It joins the
    /// resting chrome, so the flight fades it with the count: whole at the
    /// source, gone by the page.
    ///
    /// ⚠️ The overlay arrives LAID OUT, at the source's size
    /// (`PostShelfMediaCardCell.makeOverlay`), and is only ever posed from
    /// here — see `poseRestingChrome`. The card is usually still 0x0 when this
    /// runs, so nothing is laid out now: a pass at zero would be the pose the
    /// flight's first frame animates FROM.
    ///
    /// ⚠️ AN OVERLAY THAT DRAWS ITS OWN HEART REPLACES THE COUNT. A large
    /// mosaic tile wearing its words (`PostTileInfo`) closes its author
    /// line with its likes and drops the corner readout
    /// (`PostGridTileCell.showsInfo`) — so the card, the tile's twin, flies
    /// one heart, the overlay's, not two.
    func installRestingOverlay(_ overlay: UIView) {
        overlay.isUserInteractionEnabled = false
        overlay.autoresizingMask = []
        restingChromeView.insertSubview(overlay, at: 0)
        restingOverlayView = overlay
        if (overlay as? PostCardCaptionOverlay)?.likeReadout != nil {
            likes.isHidden = true
            countGradient?.isHidden = true
        }
        if bounds.width > 0, bounds.height > 0 {
            UIView.performWithoutAnimation { poseRestingChrome() }
        }
    }

    /// ⚠️ AN OPENING FLIES THE PICTURE ALONE (the owner, 2026-10-16): no
    /// count, no caption. Faded out as the card grew, the words read as
    /// unanchored — in a framed flight the picture changes shape under them —
    /// however the fade was timed (filmed twice on a device). They go with
    /// the source when it is concealed. A CLOSE still wears them and fades
    /// them in as it shrinks, so the landing never pops them on.
    func leaveFurnitureBehind() {
        wearsFurniture = false
        restingChromeView.isHidden = true
    }

    /// The overlay `installRestingOverlay` laid in, posed with the chrome.
    private weak var restingOverlayView: UIView?

    /// The furniture, over the whole card — posed, not autoresized, for the
    /// landing pane's reason (the note where `poseLandingLiveMedia` is called):
    /// a chrome still at the size it was built at holds the count, and a row
    /// card's caption, in the card's top-left corner instead of where the
    /// source wears them.
    ///
    /// ⚠️ AND THE OVERLAY IS LAID OUT HERE, in whatever block is posing the
    /// card, for `RevealStage.apply`'s reason: its pieces are placed in its
    /// own `layoutSubviews`, and a layout pass UIKit defers to the end of the
    /// turn runs OUTSIDE the flight's animation. Its frame then travelled with
    /// the window while the caption inside jumped to where it lands — riding
    /// the window's top-left corner, the "text growing from the top-left" of
    /// a Following card's close. Laid out inside the pose, every piece rides
    /// the same curve as the window's corners. Never at zero: a card built
    /// before it has bounds has nothing to pose onto yet.
    private func poseRestingChrome() {
        restingChromeView.frame = bounds
        countGradient?.frame = PostTileCountGradientView.frame(in: restingChromeView.bounds)
        if likes.isHidden { countGradient?.isHidden = true }
        guard let overlay = restingOverlayView, bounds.width > 0, bounds.height > 0 else { return }
        overlay.frame = restingChromeView.bounds
        overlay.layoutIfNeeded()
    }

    #if DEBUG
    deinit {
        ZoomDebugCensus.decrement(ZoomDebugCensus.Key.flightCard)
    }
    #endif

    // MARK: - Departure blend

    /// How far the card has blended toward its OWN content: 0 draws the page's
    /// picture, 1 the tile's.
    ///
    /// 1 at rest, because a card that was never handed a departure picture is
    /// only ever the tile.
    private var blend: CGFloat = 1

    /// Hands the card the picture at the OTHER end of the flight, as the blend's
    /// second operand. The card keeps drawing the tile's cover; this only gives
    /// the blend something to draw against.
    ///
    /// It exists because a grid tile is a doorway into a PAGING feed, so the two
    /// ends of a flight are routinely not the same picture — page five posts on
    /// and dismiss and the card opens on a cover the viewer last saw five posts
    /// ago, cut in at full screen. `GridZoomSource` re-points its anchor to
    /// close that gap; `ExternalHeroZoomSource` deliberately cannot, and even the
    /// re-pointing one falls back to the departure tile whenever the landed post
    /// cannot be flown to.
    ///
    /// `nil` means there is no second operand: the channel goes inert and the
    /// card renders exactly as it did before this existed, byte for byte,
    /// transparent floor included. That is how the row of the product rule that
    /// must NOT blend gets there — one picture at both ends, which a blend could
    /// only soften.
    ///
    /// An operand that is not a photograph is still fine as long as it is an
    /// opaque IMAGE: a text page can hand in the flat ground it was drawn on and
    /// the fade runs from that colour to the tile. What must never arrive here is
    /// its TEXT — blending two runs of text draws both of them, which is the law
    /// this whole channel is built around.
    ///
    /// ⚠️ CALLER CONTRACT: this is the picture a card flies when it has no LIVE
    /// one. A card that is still holding a live surface at the landing lands on
    /// the page's moving picture rather than on the tile's cover, because the
    /// surface covers the card at every instant and the blend cannot fade it —
    /// see `applyBlend`. That is the right answer where the landing tile adopts
    /// that very surface (`GridZoomSource.zoomAdoptLiveMediaView`), and it
    /// is unchanged behaviour everywhere else; what it is not is something this
    /// channel can be asked to fix.
    ///
    /// So a picture handed in here is never WRONG — the donation may arrive
    /// after staging, and the caller cannot know at staging whether it will —
    /// but it is only ever SEEN on a card that ends up without live media, which
    /// includes the hoisted dismissal, where the host flies the page's surface
    /// itself and leaves this card holding nothing.
    func setDeparturePicture(_ image: UIImage?) {
        departureCoverView.image = image
        departureCoverView.isHidden = image == nil
        refreshLandingPane()
        if image == nil { departureBaseSize = nil }
        // Autoresizing and a transform do not compose; from here the cover is
        // posed by hand — see `DepartureCoverLayout`.
        departureCoverView.autoresizingMask = []
        setNeedsLayout()
        applyContentFloor()
        applyBlend()
    }

    /// The page's picture, arriving AFTER the card took off — a face's post
    /// whose thumbnail was not in memory at the tap and has just loaded.
    ///
    /// ⚠️ A CUT IF HANDED IN LIKE ANY OTHER. On the way OUT the blend is
    /// already at its page end, where the landing pane is transparent: the
    /// picture would appear whole over the face in the frame it landed, mid
    /// flight. So the pane is put back where the viewer sees it — the face,
    /// whole — and dissolves to the page over a short beat of its own. On the
    /// way HOME (blend at 1) the face is already on top and the picture only
    /// becomes the operand it fades from, which needs no help.
    ///
    /// A card that already has a departure picture keeps it: the flight is
    /// blending that one, and swapping the operand mid-fade is the jump this
    /// exists to avoid.
    func setLateDeparturePicture(_ image: UIImage) {
        guard departureCoverView.image == nil else { return }
        let target = blend
        setDeparturePicture(image)
        guard window != nil, target < 1, !landingPane.isHidden else { return }
        UIView.performWithoutAnimation {
            landingPane.alpha = 1
            layoutIfNeeded()
        }
        UIView.animate(
            withDuration: Self.lateDepartureFade, delay: 0,
            options: [.curveEaseOut, .allowUserInteraction]
        ) {
            self.landingPane.alpha = target
        }
        #if DEBUG
        if LaunchArgument.zoomBlendLog.isPassed() {
            print("[zoom-blend] late departure picture — dissolving to blend=\(target)")
        }
        #endif
    }

    /// The beat a late picture dissolves in over — short against the flight's
    /// 0.42s spring, since whatever is left of the flight is all it has.
    static let lateDepartureFade: TimeInterval = 0.22

    /// Whether the card has anything at the page end to blend AGAINST: a
    /// still, or — for a face only — the page's live surface (see
    /// `drawsPost`).
    private var hasDepartureOperand: Bool {
        departureCoverView.image != nil
            || ((!drawsPost || departureShowsAnotherPost) && hasAdoptedLiveMedia)
    }

    /// Whether the page this card leaves from shows ANOTHER post than the one
    /// it lands on — a close that paged on and comes home to the tile that
    /// opened the feed (#923).
    ///
    /// ⚠️ THE FACE'S RULE, FOR A TILE. A tile flying the page's live video home
    /// normally flies its own post, so there is nothing to blend. After paging,
    /// the video is someone else's, and a video page hands in no still: with
    /// only `departureCoverView` to go on, the card had no departure operand,
    /// flew the other post's clip all the way into the tile, and the landing
    /// adopted it. Set, the live surface is a departure operand on its own and
    /// the tile's picture rises over it.
    private var departureShowsAnotherPost = false

    /// See `departureShowsAnotherPost`. Set by the source that knows where the
    /// close lands, before the flight hands the card its live surface.
    func setDepartureShowsAnotherPost(_ shows: Bool) {
        departureShowsAnotherPost = shows
        refreshLandingPane()
        applyBlend()
    }

    /// The landing operand exists only opposite a departure one. Hidden
    /// rather than merely transparent, so a card with nothing to blend has
    /// exactly the subview tree it had before this channel existed.
    private func refreshLandingPane() {
        landingPane.isHidden = !hasDepartureOperand
            || (landingCoverView.image == nil && landingLiveView == nil)
    }

    /// The departure size carried between layout passes — see
    /// `DepartureCoverLayout.apply`, which owns what it means.
    private var departureBaseSize: CGSize?

    /// ⚠️ THE SAME RULE THE MARKER'S CARD USES, and it belongs here for a
    /// reason that only became visible once a video page could hand over a
    /// picture at all.
    ///
    /// A tile's aspect is close to a page's, so re-cropping this cover every
    /// frame has never been filmed on this card — the crop it recomputes is
    /// almost the crop it had. That is a property of the pictures that have
    /// reached it so far, not of the code: it is the defect
    /// `DepartureCoverLayout` documents, one page shape away from showing.
    override public func layoutSubviews() {
        super.layoutSubviews()
        departureBaseSize = DepartureCoverLayout.apply(
            to: departureCoverView, in: bounds, departureBase: departureBaseSize
        )
        // ⚠️ POSED, NOT AUTORESIZED, and the zero case is why.
        //
        // A card can be built before it has any bounds — the flight builds one
        // at staging and another for the animator — and autoresizing from 0x0
        // stays 0x0 for ever: the deltas it scales are all zero. Measured as a
        // landing operand installed into `pane={{0,0},{0,0}}`, which draws
        // nothing at any blend. Every pose calls this method, and `layoutSubviews`
        // is where a resting card gets one, so both do it.
        landingPane.frame = bounds
        landingCoverView.frame = landingPane.bounds
        poseLandingLiveMedia()
        poseRestingChrome()
    }

    /// The blend channel: `t == 0` is the page's picture, `t == 1` the tile's.
    /// Alpha-only, so calling this inside an animation block sweeps it with the
    /// rest of the flight.
    ///
    /// ⚠️ DELIBERATELY DISJOINT FROM `zoomRestingChrome`. That channel is the
    /// flight's own, it owns the resting furniture, and it runs on a
    /// different clock on purpose — `ZoomFlight.poseInterpolated` excludes the
    /// chrome alphas and swaps them inside the release spring instead. A blend
    /// riding it would drag the count onto the pictures' clock and vice versa.
    func setBlend(_ t: CGFloat) {
        blend = min(max(t, 0), 1)
        applyBlend()
    }

    /// Applies `blend` to the page operand, which is always the one on top.
    ///
    /// ⚠️ EXACTLY ONE operand's alpha ever moves; the tile's cover stays fully
    /// opaque underneath it. That is the whole argument for why this blend is
    /// allowed where the flight's other fades are not. Two half-drawn layers over
    /// the card's floor is the "two half-drawn overlays" that
    /// `ZoomFlight.poseInterpolated` rules out for the chrome alphas and that
    /// `RevealTransition`'s window law rules out for the caption. With one opaque
    /// operand behind, every intermediate frame is an opaque sum of two
    /// photographs — a whole picture, never two transparent ones.
    ///
    /// ⚠️ THE COUNT IS IN NEITHER OPERAND, and for a reason. It is a run of TEXT
    /// over the media, and text is exactly what the fade law is about; it is
    /// also the TILE's furniture rather than a picture of anything, so there is
    /// no page-side half for it to cross-fade against. It keeps the owner it
    /// already has — `zoomRestingChrome`, posed by the flight. `.listMedia` has
    /// no furniture of its own: a timeline row's caption, author line and
    /// metrics are drawn by the row BELOW the media and the card never carries
    /// them (a source that DOES draw over its picture hands its furniture in
    /// through `installRestingOverlay`, into the same chrome), which is what
    /// leaves both styles with two pictures and nothing else to blend.
    ///
    /// ⚠️ AND THE LIVE SURFACE IS NOT IN THE FADE, which is where this card and
    /// `PinCardView` genuinely differ rather than merely being spelt differently.
    /// The pin's surface only ever arrives by mirroring, so nothing but the pin
    /// writes its alpha; this card's arrives donated and already running, through
    /// `VideoRenderView.revealOnFirstFrame` — a mechanism whose entire job is to
    /// OWN that alpha, holding it at 0 until a frame exists and taking it to 1 in
    /// a two-frame cross-fade the instant one lands. That moment is not the
    /// card's to schedule, so a blend writing the same property would be two
    /// drivers on one layer: the defect `zoomLiveMediaSurface` already records
    /// for `frame`, in `alpha`.
    ///
    /// It also does not need to be. A surface is laid out to cover the card at
    /// every instant of the morph, so while it draws it IS the page operand, and
    /// the cover fading underneath it is simply not on screen. The consequence is
    /// a caller's to weigh, not this method's — see `setDeparturePicture`.
    /// The landing surface, covering the pane at whatever size the card
    /// currently is — by transform, so the layer's own bounds never move.
    private func poseLandingLiveMedia() {
        guard let view = landingLiveView else { return }
        let size = landingPane.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        if landingLayoutSize.width <= 0 || landingLayoutSize.height <= 0 {
            // ⚠️ ONCE, and at the first size the pane actually has. Laying the
            // layer out again later is the bounds change this whole approach
            // exists to avoid.
            landingLayoutSize = ZoomTransitionGeometry.mediaLayoutSize(
                native: (view as? VideoRenderView)?.nativeVideoSize, covering: size
            )
            view.bounds = CGRect(origin: .zero, size: landingLayoutSize)
        }
        let scale = ZoomTransitionGeometry.mediaFillScale(
            covering: size, surface: landingLayoutSize
        )
        view.transform = CGAffineTransform(scaleX: scale, y: scale)
        view.center = CGPoint(x: size.width / 2, y: size.height / 2)
    }

    /// Whether the card has two pictures to blend: a departure operand and a
    /// landing one.
    private var blendsPictures: Bool {
        hasDepartureOperand && (landingCoverView.image != nil || landingLiveView != nil)
    }

    // MARK: - The arrival's curve (#923)

    /// The share of the flight the arriving picture takes to come up: whole by
    /// the time the flight is halfway home.
    static let arrivalFadeSpan: CGFloat = 0.5

    /// How many straight pieces the rise is drawn with inside an animation.
    /// Eight is a curve to the eye at a fifth of a second.
    static let arrivalFadeSteps = 8

    /// The arriving picture's alpha at flight progress `t` (0 the page end, 1
    /// the tile end): a cubic ease-out over the first `arrivalFadeSpan` of the
    /// flight, then whole. Fast at first, so the post the viewer is coming home
    /// to is there almost at once, and slow at the end, so it settles rather
    /// than snaps.
    static func arrivalAlpha(at t: CGFloat) -> CGFloat {
        let x = min(max(t / arrivalFadeSpan, 0), 1)
        return 1 - pow(1 - x, 3)
    }

    /// The pane's rise from `start` to `target`, as keyframes over the first
    /// `arrivalFadeSpan` of the animation this is called inside.
    ///
    /// Duration 0 inherits the enclosing block's — the property animator of a
    /// tap-back, or a released grab's spring — and the alpha holds `target`
    /// for the rest of it.
    private func riseInKeyframes(from start: CGFloat, to target: CGFloat) {
        let steps = Self.arrivalFadeSteps
        let span = Double(Self.arrivalFadeSpan)
        UIView.animateKeyframes(withDuration: 0, delay: 0, options: [.calculationModeLinear]) {
            for step in 1...steps {
                let fraction = CGFloat(step) / CGFloat(steps)
                UIView.addKeyframe(
                    withRelativeStartTime: span * Double(step - 1) / Double(steps),
                    relativeDuration: span / Double(steps)
                ) {
                    self.setBlend(start + (target - start) * Self.arrivalAlpha(at: fraction * Self.arrivalFadeSpan))
                }
            }
        }
    }

    private func applyBlend() {
        // No second operand: back to the resting value, which is the un-blended
        // card exactly as it was.
        guard blendsPictures else {
            departureCoverView.alpha = 1
            landingPane.alpha = 0
            return
        }
        // ⚠️ THE DEPARTURE DOES NOT MOVE. It is the picture the viewer is
        // holding, and a transition that fades it is a transition that passes
        // through a frame of neither picture. The landing rises over it instead
        // — over the live surface too, since `landingCoverView` is above that.
        //
        // `blend` means the same thing it always did: 1 is the card's OWN
        // content, 0 is the picture at the other end. So this is the card's own
        // picture arriving, on both legs, by construction.
        departureCoverView.alpha = 1
        landingPane.alpha = blend
    }

    /// The landing's own moving picture, installed at the TOP of the pane so it
    /// covers the still while it draws — and its alpha left strictly alone, for
    /// the reason `ZoomFlightCard.setZoomLandingLiveMedia` states.
    public func setZoomLandingLiveMedia(_ view: UIView) {
        guard view !== landingLiveView else { return }
        landingLiveView?.removeFromSuperview()
        landingLiveView = view
        // ⚠️ LAID OUT ONCE, THEN POSED BY TRANSFORM — never resized, which is the
        // rule the DEPARTURE surface already follows
        // (`prepareZoomLiveMediaForFlight`) and which this operand was breaking.
        //
        // An `AVSampleBufferDisplayLayer` does not re-render its video rect
        // during an animated bounds change: inside a correctly sized, correctly
        // centred surface the content stays drawn at its previous size, pinned
        // to the layer origin. Filmed as the landing media letterboxing and
        // sliding about inside the window — "as if it were badly attached to
        // it", which is exactly what it was.
        view.transform = .identity
        view.autoresizingMask = []
        // Sized by the pose, not here: a card can be built before it has any
        // bounds, and a layout size taken from a zero pane would pin the surface
        // at zero for the whole flight.
        landingLayoutSize = .zero
        view.clipsToBounds = true
        landingPane.addSubview(view)
        poseLandingLiveMedia()
        // Re-derived rather than assigned: the landing operand and the departure
        // picture arrive independently, and whichever lands second decides.
        refreshLandingPane()
        applyBlend()
        #if DEBUG
        if LaunchArgument.zoomLiveLog.isPassed() {
            print(String(format: "[zoom-live] %.3f card LANDING LIVE installed pane=%@",
                         CACurrentMediaTime(), NSCoder.string(for: landingPane.bounds)))
        }
        #endif
    }

    /// Whether the card draws anything of its own beneath the page operand.
    ///
    /// A card flying an already-rendering surface is deliberately transparent
    /// under it: the surface's content rides outside the CATransaction, so its
    /// first composite can lag its commit by a pass, and an opaque cover or floor
    /// under it turns that pass into a visible content blink — the landing tile's
    /// stale cover drawn over the still-live source (video → cover → video).
    ///
    /// A departure picture cancels that, because it removes the reason. What sits
    /// under the surface then is the PAGE's own poster rather than the tile's
    /// cover, so the lagging pass shows the picture already in flight instead of
    /// a foreign one — and the blend positively requires an opaque floor, since
    /// fading the page operand off a transparent card lands on a hole.
    ///
    /// ⚠️ AND A FRAMED FLIGHT (the owner, 2026-10-16, on a device: the card's
    /// words "jump" at take-off). Inside a page window the card is not over
    /// the source but over the window's black ground: transparent, the
    /// lagging pass drew a black card with the tile's words floating on it for
    /// a frame or two before the picture came back. The cover is the tile's
    /// own picture, the nearest thing to the frame the surface is late with.
    private func applyContentFloor() {
        let isOpaque = departureCoverView.image != nil || !fliesHotLiveMedia || isInPageWindow
        imageView.isHidden = !isOpaque
        backgroundColor = isOpaque ? restingBackground : .clear
    }

    #if DEBUG
    /// Whether the card draws its own corner count — false on a style that
    /// draws none, and under an overlay that carries the heart itself.
    var debugShowsCornerCount: Bool { style.showsCounters && !likes.isHidden }
    #endif
}

// MARK: - ZoomFlightCard

extension PostGridFlightCard: ZoomFlightCard {
    public var zoomRestingCornerRadius: CGFloat { restingCornerRadius ?? style.cornerRadius }


    public var zoomRestingChrome: UIView? { wearsFurniture ? restingChromeView : nil }

    /// The live surface, but ONLY while this card still contains it.
    ///
    /// A dismissal hoists the surface out of the card and into a host above the
    /// navigation controller, and from that moment the host owns its geometry.
    /// Reporting it here anyway meant the flight kept posing it too: `poseAtSource`
    /// sets `center` in CARD-LOCAL coordinates, which for a ~130pt tile is about
    /// (65, 65) — the top-left of the SCREEN once the view lives in the host's
    /// space. That is the landscape media's jump to the left at frame 0.
    ///
    /// The two drivers also fought over the same layer: setting `frame` (the
    /// host) on a view with an in-flight `transform` animation (the card) is
    /// undefined, and it showed — a probe caught `position` AND `position-2`
    /// stacked on one layer, with `bounds` inflating 406->752 while the card
    /// was shrinking toward the tile.
    ///
    /// The invariant is the fix: a card poses only the media it actually holds.
    public var zoomLiveMediaSurface: UIView? {
        guard hasAdoptedLiveMedia, videoRenderView.isDescendant(of: self) else { return nil }
        return videoRenderView
    }

    /// The card's own render view while it carries nothing (#2033): where a
    /// present that flies no player (a friend's face) mirrors the arriving
    /// page's — posed with the card from take-off, hidden until the mirror
    /// fills it.
    public var zoomReservedLiveMediaSurface: UIView? {
        guard !hasAdoptedLiveMedia, videoRenderView.isDescendant(of: self) else { return nil }
        return videoRenderView
    }

    public var zoomLiveMediaNativeSize: CGSize? { videoRenderView.nativeVideoSize }

    /// The tile's own cover — see `ZoomFlightCard.zoomCoverSurface`.
    public var zoomCoverSurface: UIView? { imageView }

    /// See `ZoomFlightCard.zoomLiveMediaContentRect`.
    public var zoomLiveMediaContentRect: CGRect? { videoRenderView.debugVideoRect }

    /// True when the card has no live media (the cover is the content and is
    /// always drawing), or when its live surface is visible and has DRAWN, not
    /// merely been primed (#3003, `isDrawingVisibly`). False is the interesting
    /// answer: it means the cover underneath is what the viewer is looking at.
    public var zoomLiveMediaIsDrawing: Bool {
        hasAdoptedLiveMedia ? videoRenderView.isDrawingVisibly : true
    }

    /// ⚠️ THE REQUIREMENT IS PRODUCTION, THE DETAIL IS NOT.
    ///
    /// `ZoomFlightCard.zoomLiveMediaDebugState` is an unconditional protocol
    /// requirement — pinned by `ZoomExistentialDispatchTests`, because a
    /// diagnostic that answers the DEFAULT for every real card is a diagnostic
    /// that lies. So this must exist in every configuration. What must not is
    /// `VideoRenderView.debugSurfaceState`, which is a debug affordance and
    /// stays behind its own fence; Release keeps the half of the answer that
    /// costs nothing.
    public var zoomLiveMediaDebugState: String {
        guard hasAdoptedLiveMedia else { return "no live media" }
        #if DEBUG
        return videoRenderView.debugSurfaceState
        #else
        return "live media"
        #endif
    }

    /// A grid tile never previews live, so this only ever fires on the dismiss
    /// leg — the feed's playing page mirrors its player here, and the card
    /// carries the live video home instead of a frozen cover.
    /// Takes ownership of a surface that is ALREADY rendering, swapping it in
    /// for the card's own.
    ///
    /// Preferred over `adoptZoomLiveMedia`, and the difference is the whole
    /// point: mirroring builds a second `AVPlayerLayer`, which has no decoded
    /// frame and stays `isReadyForDisplay == false` for ~100ms, so the card
    /// shows its static poster while the source is already hidden. Adopting the
    /// live view moves the layer that is mid-playback, so frame 0 of the flight
    /// is a real video frame.
    ///
    /// No poster is set here: the surface is already showing video, and a
    /// poster would only be a chance to flash.
    public func adoptZoomLiveMediaView(_ view: UIView) {
        guard let view = view as? VideoRenderView else { return }
        videoRenderView.removeFromSuperview()
        videoRenderView = view
        view.frame = bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.clipsToBounds = true
        // ABOVE the page operand, never merely above the tile's cover: the
        // surface IS that operand in motion and this cover is only its poster.
        insertSubview(view, aboveSubview: departureCoverView)
        hasAdoptedLiveMedia = true
        // A card flying a surface that ALREADY HAS A FRAME must be
        // transparent beneath it. The surface's content rides outside the
        // CATransaction, so its first composite can lag its commit by a pass
        // — and an opaque cover or floor under it turns that pass into a
        // visible content blink: the stale cover drawn over the still-live
        // source (video → cover → video). Transparent, the same pass shows
        // the source THROUGH the card at the same rect — continuity instead
        // of a flash. A COLD surface keeps the cover: there is no video
        // anywhere yet, so the cover is the content, exactly as on a card
        // with no live media at all.
        //
        // Latched rather than assigned, and re-derived rather than applied
        // here: a departure picture may be handed in on either side of this
        // call, and `applyContentFloor` is what decides between the two of
        // them whichever order they arrive in.
        if view.hasFrame { fliesHotLiveMedia = true }
        applyContentFloor()
        // A FACE flying the page's video has its far end now, still or no
        // still — see `drawsPost`. Inert for every card that draws its post.
        refreshLandingPane()
        applyBlend()
        // Not `isHidden = false`. On a cold flight this surface has no frame
        // yet, and showing it would replace the cover — the very pixels the
        // tile is displaying — with an empty surface for one decode interval.
        // The cover stays until there is real video to put over it.
        view.revealOnFirstFrame()
        #if DEBUG
        view.debugTracksFlight = true
        if LaunchArgument.zoomLiveLog.isPassed() {
            // Full state at adopt. `frames=0` says it was never primed;
            // `hidden=Y frames>0` says something hid it after; anything else
            // points at a later detach.
            // Geometry too: a subview inserted with a zero frame renders at
            // the origin, which is what a ghost at the top-left corner is.
            print(String(format: "[zoom-live] %.3f card ADOPTED LIVE VIEW %@ cardBounds=%@ surfaceFrame=%@",
                         CACurrentMediaTime(), view.debugSurfaceState,
                         NSCoder.string(for: bounds), NSCoder.string(for: view.frame)))
        }
        #endif
    }

    /// The adopted surface had a frame when it was taken and has drawn
    /// nothing since: the cover is the content again, under the empty surface.
    public func zoomCardDidEnterPageWindow() {
        isInPageWindow = true
        applyContentFloor()
    }

    public func zoomLiveMediaDidStall() {
        guard fliesHotLiveMedia else { return }
        fliesHotLiveMedia = false
        applyContentFloor()
        #if DEBUG
        if LaunchArgument.zoomLiveLog.isPassed() {
            print(String(format: "[zoom-live] %.3f card STALLED surface → cover back %@",
                         CACurrentMediaTime(), zoomLiveMediaDebugState))
        }
        #endif
    }

    public func adoptZoomLiveMedia(_ mirror: (UIView) -> Bool) {
        guard mirror(videoRenderView) else { return }
        hasAdoptedLiveMedia = true
        // The poster is the SURFACE's picture until its first frame: the
        // card's own cover for a card that draws its post, but for a FACE
        // the surface is the PAGE's player — the other end of the blend — so
        // it is the page's still, never the face (`drawsPost`).
        videoRenderView.setPoster(drawsPost ? imageView.image : departureCoverView.image)
        videoRenderView.isHidden = false
        // A face mirroring the page's player has its far end now, still or
        // no still — the same re-derivation the donated path makes.
        refreshLandingPane()
        applyBlend()
        #if DEBUG
        if LaunchArgument.zoomLiveLog.isPassed() {
            print(String(format: "[zoom-live] %.3f card attached readyNow=%@",
                         CACurrentMediaTime(), videoRenderView.isReadyForDisplay ? "true" : "false"))
        }
        #endif
    }

    /// The ARRIVING page's picture, mirrored mid-flight, comes up over what the
    /// card is already drawing — `PinCardView`'s arrangement, for the one
    /// source of this card that flies no player of its own: a friend's FACE
    /// (`ExternalHeroZoomSource.zoomFlightCarriesLivePlayer`).
    ///
    /// ⚠️ WITHOUT THIS A STORY FLEW ITS POSTER. Nothing on For You draws a
    /// friend's post, so there is no surface to donate at the tap and none to
    /// be granted one a few frames later: the card dissolved from the face to
    /// the post's still, and the clip only started once the page had landed.
    /// The page now decodes from take-off, the flight mirrors its player here
    /// the moment it has one (`ZoomLiveMediaRetry`'s mirroring arm), and this
    /// is how that picture arrives.
    ///
    /// The poster goes first, as on the marker's card: it is a COPY of the
    /// still under the surface, so fading it would change nothing on screen
    /// and the video would still cut in when it retires. What fades is the
    /// video, and only once it has a frame (`fadeInOnFirstFrame` — the flight
    /// reads a HIDDEN surface as no media, so the surface stays visible and
    /// transparent meanwhile). Its alpha is the reveal's alone; the blend
    /// never writes it — it moves the pane above.
    public func fadeInAdoptedLiveMedia(over duration: TimeInterval) {
        guard hasAdoptedLiveMedia else { return }
        videoRenderView.setPoster(nil)
        videoRenderView.fadeInOnFirstFrame(over: duration)
    }

    /// A surface mirrored mid-flight stays out of sight until the card lands —
    /// see `ZoomFlightCard.holdAdoptedLiveMediaUntilLanding` for why a late
    /// surface cannot be posed exactly while the card is still travelling.
    /// Hidden rather than faded, for the alpha's single owner above; the
    /// arrival (`fadeInAdoptedLiveMedia`) un-hides it on its own terms.
    public func holdAdoptedLiveMediaUntilLanding() {
        guard hasAdoptedLiveMedia else { return }
        videoRenderView.isHidden = true
    }

    public func setZoomCornerRadius(_ radius: CGFloat) {
        layer.cornerRadius = radius
    }

    /// The tile is the flight's `t == 1` end and the page's picture its `t == 0`
    /// end, which is already what `setBlend` means — the tile is the arrival on a
    /// dismissal and the departure on a present, but either way "1" is the card's
    /// own content and "0" is the picture at the other end.
    ///
    /// Inert until a departure picture has been handed in, so every flight that
    /// does not need a blend is untouched by this.
    ///
    /// ⚠️ THE FLIGHT'S `t` IS NOT THE PANE'S ALPHA (#923). The arriving
    /// picture comes up on its own curve: fast at first, slower at the end, and
    /// whole by the time the flight is halfway home (`arrivalAlpha`). Posed
    /// directly (an interactive pose), the curve is applied to `t`. Posed inside
    /// the flight's animation block, a plain alpha change would ride the
    /// flight's own curve for the whole of it, so the rise is written as
    /// keyframes over the first half instead; keyframes stay inside the
    /// block's animation, so a flight that is scrubbed or reversed carries the
    /// fade with it.
    public func setZoomContentBlend(_ t: CGFloat) {
        let target = Self.arrivalAlpha(at: t)
        if blendsPictures, target > blend, UIView.inheritedAnimationDuration > 0 {
            riseInKeyframes(from: blend, to: target)
        } else {
            setBlend(target)
        }
        // Posed from inside the flight's animation block — see the note on the
        // marker card's own `setZoomContentBlend`. A deferred `layoutSubviews`
        // is not an animation, and this is the only hook every pose runs.
        departureBaseSize = DepartureCoverLayout.apply(
            to: departureCoverView, in: bounds, departureBase: departureBaseSize
        )
        // ⚠️ POSED, NOT AUTORESIZED, and the zero case is why.
        //
        // A card can be built before it has any bounds — the flight builds one
        // at staging and another for the animator — and autoresizing from 0x0
        // stays 0x0 for ever: the deltas it scales are all zero. Measured as a
        // landing operand installed into `pane={{0,0},{0,0}}`, which draws
        // nothing at any blend. Every pose calls this method, and `layoutSubviews`
        // is where a resting card gets one, so both do it.
        landingPane.frame = bounds
        landingCoverView.frame = landingPane.bounds
        poseLandingLiveMedia()
        poseRestingChrome()
    }

    /// The surface fills the card and resizes with it, so `resizeAspectFill`
    /// recomputes the crop on every frame of the morph.
    ///
    /// This replaces a page-sized surface driven by a uniform scale. That
    /// approach renders the PAGE's crop no matter what shape the card currently
    /// is: against a 402x874 page, a 2:1 landscape brick showed only 22.9% of
    /// the surface vertically, so takeoff jumped from the tile's wide
    /// aspect-fill to a thin band of a page-shaped video. A 1:2 portrait brick
    /// showed 92.3% and looked fine — which is why the jump read as
    /// landscape-only.
    /// FALSE: the surface is laid out once at destination size and driven by
    /// a uniform-scale transform, the same path the map pin uses.
    ///
    /// It was true, so the flight resized the surface's bounds instead. The
    /// surface's FRAME tracked the card perfectly under that — measured
    /// per-frame off the presentation layer — but an
    /// `AVSampleBufferDisplayLayer` does not re-render its video rect during an
    /// ANIMATED bounds change: inside a correctly sized, correctly centred
    /// surface the content stayed drawn at its previous size, pinned to the
    /// layer origin. On screen that is the media unveiling from its top-left
    /// corner rather than zooming, which is exactly what was reported.
    ///
    /// Core Animation DOES interpolate layer content under a transform, so the
    /// scale path renders smoothly at every intermediate size.
    ///
    /// **The trade this re-accepts.** A page-sized surface under a uniform
    /// scale renders the PAGE's crop whatever shape the card currently is:
    /// against a 402x874 page a 2:1 landscape brick shows only 22.9% of the
    /// surface vertically. That is why this was flipped to true originally.
    /// `PostGridSliceArrangement` keeps that crop small by placing each clip in
    /// the block whose aspect is nearest its media, so the flight travels the
    /// page's own aspect — which is what makes this affordable again.
    ///
    /// The chaotic layout narrows the range this has to survive as well as
    /// matching within it: BSP blocks are scored toward 3:4 … 4:3, so there is
    /// no 2:1 brick left to produce the worst case above. The trade is that
    /// there is no 1:2 brick either, so a 9:16 clip cannot be matched as tightly
    /// as the old mosaic matched it — verify takeoff on portrait video before
    /// trusting this comment.
    public var zoomLiveMediaTracksCardBounds: Bool { false }

    /// Lays the surface out ONCE at destination size, with autoresizing off so
    /// nothing else moves it. The flight owns its transform and centre from
    /// here; the layer's bounds never change again, which is what keeps the
    /// content rendering smoothly across the morph.
    public func prepareZoomLiveMediaForFlight(destinationSize: CGSize) {
        videoRenderView.transform = .identity
        videoRenderView.autoresizingMask = []
        videoRenderView.bounds = CGRect(origin: .zero, size: destinationSize)
    }

    // `applyZoomRestingShadow` is left at its default no-op: mosaic bricks rest
    // flat against their neighbours with only a hairline gutter between them,
    // so a drop shadow at the source end would appear from nowhere. The pin
    // needs one because it floats above a map; this does not.
}
