import CoreModels
import DesignSystem
import LaunchArguments
import MediaCore
import Transitions
import UIKit

/// A text post's WORDS as the hero's live content (#2985, epic #2983): the
/// twin of a list row — the row's own component (`PostGridListRowCell`),
/// bound to the live post — flown in a window between the row and the text
/// page's card, which is that same component on the same column
/// (`TextPageCardCell`).
///
/// ⚠️ ONE VIEW, NEVER TWO TEXTS (the owner, 2026-12-16). The two ends lay
/// the words out the same way, so the relation is `.sameLayout`: the caption
/// is laid out WHOLE, once, before take-off, and never again — the window is
/// the crop that opens or closes over it. What only one end draws is a part
/// laid over it (`WordsCutCover`): the list's "… Show more" and the page's
/// "… See more" (#2844), each over the words its cap hides, fading against
/// nothing — the affordance out first, then the words it hid in.
///
/// ⚠️ NO LAYOUT PASS IN THE AIR (#255). The twin is posed by its origin,
/// scale and its foot's translation (`setZoomContentBlend`, inside the
/// window's own animation block, so on the window's curve), and its parts by
/// alpha (`applyZoomContentPose`, on the pose's law). Nothing here is
/// resized.
///
/// ⚠️ ITS EMOTES PLAY THROUGH THE FLIGHT (#2986): a live view, never a
/// still — they keep moving on the shared clock (`AnimatedIconView`'s
/// epoch), at the phase the row showed, with the row it leaves and the page
/// card it lands on (`FlightActivity.letPlayThrough`), so the hand-over at
/// either end is the same frame. The window is the clip their visibility is
/// measured against (`EmoteVisibility`): an emote it uncovers starts, one it
/// covers stops; the row and the page are hidden while it flies, so each
/// emote holds one of the budget's slots, once. The author's face is part of
/// the one view, so it flies as one, its own motion included.
///
/// A page whose card is scrolled out of sight at a close has nothing to share
/// with the row: the words then FADE THROUGH THE GROUND (`.differentLayout`),
/// the row's words coming in over the last of the flight.
public final class PostGridWordsFlightCard: UIView, ZoomFlightCard {
    /// One end of the flight, in its window's space.
    public struct End {
        /// Where the row's top-left stands in the window at this end.
        public var origin: CGPoint
        /// The window's size at this end.
        public var windowSize: CGSize
        /// The lines this end caps the post at; nil shows it whole.
        public var captionLines: Int?
        /// The cap's affordance: "Show more", "See more".
        public var revealTitle: String

        public init(origin: CGPoint, windowSize: CGSize, captionLines: Int?, revealTitle: String) {
            self.origin = origin
            self.windowSize = windowSize
            self.captionLines = captionLines
            self.revealTitle = revealTitle
        }
    }

    public let zoomContentRelation: ZoomContentRelation
    /// The twin: the row's component, its caption whole.
    let row: PostGridListRowCell
    private let tile: End
    private let page: End
    private var covers: [WordsCutCover] = []
    /// The card's views under the caption, and how far each end's cut lifts
    /// them: the foot sits under the cut line at a capped end.
    private var foot: [UIView] = []
    private var footShift: (tile: CGFloat, page: CGFloat) = (0, 0)
    /// The progress last posed (1 the tile, 0 the page).
    private(set) var posedShare: CGFloat = 1
    /// What the row stands on in its list (#2987): the ground a close whose
    /// page is another kind lands on (`zoomContentGround`). Nil: the
    /// window's, as a close onto the post's own page wears it.
    public var ground: UIColor?

    /// `page` nil: the page could not say where its card is (not laid out
    /// yet); the twin then lands at the top of the page's window, under its
    /// bar, as a page at rest draws it.
    /// `playsAlongside`: the row it leaves and the page card it lands on,
    /// whose emotes take over from its own on the same frame.
    public init(
        post: GalleryPost, width: CGFloat, imagePipeline: ImagePipeline,
        scenery: PostGridRowScenery, tile: End, page: End, pageCardIsOnScreen: Bool,
        playsAlongside: [UIView] = []
    ) {
        row = PostGridListRowCell(frame: CGRect(x: 0, y: 0, width: width, height: 200))
        self.tile = tile
        self.page = page
        zoomContentRelation = pageCardIsOnScreen ? .sameLayout : .differentLayout
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        // Its own window until it enters one (`zoomCardDidEnterPageWindow`).
        clipsToBounds = true
        row.dress = .row
        row.rowSeparators = .none
        row.configure(with: post, imagePipeline: imagePipeline, captionExpanded: true,
                      showsAuthorIdentity: scenery.showsAuthorIdentity)
        scenery.dress(row)
        layOutOnce(width: width)
        addSubview(row)
        bounds = row.bounds
        applyZoomContentPose(ZoomContentPose(relation: zoomContentRelation, tileShare: 1, windowSize: tile.windowSize))
        ([self] + playsAlongside).forEach(FlightActivity.letPlayThrough)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - The one layout

    /// Measures each end's cut, then lays the caption out whole, once: the
    /// foot's lift at each end, and the parts over the words each cap hides.
    private func layOutOnce(width: CGFloat) {
        let tileHeight = fittedHeight(width: width, lines: tile.captionLines, title: tile.revealTitle)
        let pageHeight = fittedHeight(width: width, lines: page.captionLines, title: page.revealTitle)
        let whole = fittedHeight(width: width, lines: nil, title: tile.revealTitle)
        row.frame = CGRect(x: 0, y: 0, width: width, height: whole)
        row.layoutIfNeeded()
        footShift = (tileHeight - whole, pageHeight - whole)
        foot = row.wordsFoot
        let tileCut = tile.captionLines.flatMap { row.wordsCut(atLines: $0, title: tile.revealTitle) }
        let pageCut = page.captionLines.flatMap { row.wordsCut(atLines: $0, title: page.revealTitle) }
        // A cut's ground fades only while the OTHER end shows the words it
        // hides: an end with no cap shows them all.
        if let tileCut {
            let pageShowsMore = pageCut.map { $0.showsMore(than: tileCut) } ?? true
            covers.append(makeCover(tileCut, end: .tile, title: tile.revealTitle, otherShowsMore: pageShowsMore))
        }
        if let pageCut {
            let tileShowsMore = tileCut.map { $0.showsMore(than: pageCut) } ?? true
            covers.append(makeCover(pageCut, end: .page, title: page.revealTitle, otherShowsMore: tileShowsMore))
        }
        foot.forEach { row.card.bringSubviewToFront($0) }
        #if DEBUG
        if LaunchArgument.zoomLiveLog.isPassed() {
            print("[words] twin w=\(width) whole=\(whole) tileH=\(tileHeight) pageH=\(pageHeight)"
                + " cuts=\(tileCut != nil)/\(pageCut != nil) relation=\(zoomContentRelation)"
                + " tile=\(tile.origin) page=\(page.origin)")
        }
        #endif
    }

    private func makeCover(
        _ cut: PostGridWordsCut, end: WordsCutCover.End, title: String, otherShowsMore: Bool
    ) -> WordsCutCover {
        let affordance = row.cutAffordance(title: title)
        let cover = WordsCutCover(cut: cut, affordance: affordance, end: end, otherShowsMore: otherShowsMore)
        row.card.addSubview(cover)
        return cover
    }

    /// The row's height with its caption capped at `lines` (nil: whole).
    private func fittedHeight(width: CGFloat, lines: Int?, title: String) -> CGFloat {
        row.capCaption(atLines: lines, revealTitle: title)
        let attributes = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: 0, section: 0))
        attributes.frame = CGRect(x: 0, y: 0, width: width, height: 200)
        return row.preferredLayoutAttributesFitting(attributes).frame.height
    }

    // MARK: - ZoomFlightContent

    /// ⚠️ THE GEOMETRY RIDES THE PROGRESS CHANNEL, not the parts' pose. Every
    /// pose sets the blend inside its animation block, right after the
    /// window's frame (`ZoomFlight`), so the origin and scale written here
    /// animate on the window's own curve and the words stay where the crop
    /// expects them on every frame. The parts' pose runs as keyframes on the
    /// animation's time, which is the law's clock and not the window's.
    public func setZoomContentBlend(_ t: CGFloat) {
        let share = min(max(t, 0), 1)
        posedShare = share
        // Its own window (no page window): the flight moves it as a card.
        guard isInPageWindow, let window = superview?.bounds.size else { return }
        let expectedWidth = page.windowSize.width + (tile.windowSize.width - page.windowSize.width) * share
        let scale = expectedWidth > 0 ? window.width / expectedWidth : 1
        let origin = CGPoint(
            x: page.origin.x + (tile.origin.x - page.origin.x) * share,
            y: page.origin.y + (tile.origin.y - page.origin.y) * share
        )
        transform = CGAffineTransform(scaleX: scale, y: scale)
        center = CGPoint(x: origin.x * scale, y: origin.y * scale)
        let lift = footShift.page + (footShift.tile - footShift.page) * share
        foot.forEach { $0.transform = CGAffineTransform(translationX: 0, y: lift) }
    }

    public func applyZoomContentPose(_ pose: ZoomContentPose) {
        covers.forEach { $0.apply(pose) }
        // Nothing of the page's to share: the row's words come in over the
        // last of the flight, against the window's ground.
        if zoomContentRelation == .differentLayout { row.alpha = pose.tileEnd }
    }

    public var zoomContentGround: UIColor? { ground }

    /// Whether the twin rides a page window — the flight's crop — rather
    /// than being its own window.
    private var isInPageWindow = false

    /// In the window: posed by its top-left from here on, so origin and
    /// scale read as the row's own; and the window's ground is the page's,
    /// which the covers wear, so the words they hide are under the very
    /// colour the window shows around them.
    public func zoomCardDidEnterPageWindow() {
        isInPageWindow = true
        clipsToBounds = false
        layer.anchorPoint = .zero
        setZoomContentBlend(posedShare)
        guard let ground = superview?.backgroundColor else { return }
        covers.forEach { $0.setGround(ground) }
    }

    #if DEBUG
    /// Each cut's affordance and ground alphas, tile's first. Tests.
    var debugCuts: [(affordance: CGFloat, ground: CGFloat)] { covers.map { ($0.affordanceAlpha, $0.groundAlpha) } }
    /// How far the foot is lifted now. Tests.
    var debugFootLift: CGFloat? { foot.first?.transform.ty }
    /// The cuts' ground colour. Tests.
    var debugCutGround: UIColor? { covers.first?.groundColor }
    #endif

    // MARK: - ZoomFlightWindow

    /// A flat row: square at the tile, whatever the window rounds to.
    public var zoomRestingCornerRadius: CGFloat { 0 }
    public var zoomRestingChrome: UIView? { nil }
    public func setZoomCornerRadius(_ radius: CGFloat) {}
}

/// What one end's cap hides of the whole caption, and the affordance it
/// writes in its place — a part of the twin that only that end draws.
///
/// - The affordance ("… Show more") fades with ITS end: out over the first
///   of the flight from the tile, in over the last toward the page.
/// - The ground over the hidden words stays while the other end hides them
///   too; when the other end SHOWS them, it fades with the other end — so
///   the words come in, or leave, against nothing, never across another run
///   of words.
final class WordsCutCover: UIView {
    enum End { case tile, page }

    private let end: End
    private let otherShowsMore: Bool
    private let grounds = [UIView(), UIView()]
    private let affordance = UILabel()

    init(cut: PostGridWordsCut, affordance text: NSAttributedString, end: End, otherShowsMore: Bool) {
        self.end = end
        self.otherShowsMore = otherShowsMore
        let frame = cut.lineTail.union(cut.below).insetBy(dx: -2, dy: 0)
        super.init(frame: frame)
        isUserInteractionEnabled = false
        for (ground, rect) in zip(grounds, [cut.lineTail, cut.below]) {
            ground.frame = rect.offsetBy(dx: -frame.minX, dy: -frame.minY).insetBy(dx: -1, dy: 0)
            ground.backgroundColor = .systemBackground
            addSubview(ground)
        }
        affordance.attributedText = text
        affordance.sizeToFit()
        affordance.frame.origin = CGPoint(x: cut.tailOrigin.x - frame.minX, y: cut.tailOrigin.y - frame.minY)
        addSubview(affordance)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func setGround(_ color: UIColor) {
        grounds.forEach { $0.backgroundColor = color }
    }

    var affordanceAlpha: CGFloat { affordance.alpha }
    var groundAlpha: CGFloat { grounds[0].alpha }
    var groundColor: UIColor? { grounds[0].backgroundColor }

    func apply(_ pose: ZoomContentPose) {
        let own = end == .tile ? pose.tileEnd : pose.pageEnd
        let other = end == .tile ? pose.pageEnd : pose.tileEnd
        affordance.alpha = own
        let ground = otherShowsMore ? 1 - other : 1
        grounds.forEach { $0.alpha = ground }
    }
}
