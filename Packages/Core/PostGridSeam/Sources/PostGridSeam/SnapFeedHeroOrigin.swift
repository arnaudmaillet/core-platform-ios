import CoreModels
import CoreNavigation
import DesignSystem
import Transitions
import UIKit

/// What the flying card should look like, named without naming the view.
///
/// The two shapes a post is shown in across the app: a mosaic BRICK, which is
/// its media edge to edge, and a timeline ROW's preview, which is one part of a
/// card. The feed feature owns the view that draws each; an origin only has to
/// say which of the two it is.
public enum SnapFeedHeroStyle: Sendable {
    case tile
    case listMedia
}

/// What a surface has to say about the ROW a text-only post is opening from.
///
/// A post with no media has nothing to fly, and for a long time that meant a
/// plain push — which is what `SnapFeedHeroOrigin.hasHero == false` still
/// selects. The reveal replaces the push with a window: the real page,
/// installed at full size, seen through a mask that sweeps from the row's rect
/// to the whole screen. Nothing impersonates anything, so there is no card to
/// describe — only a rect, a cut line, and the three moments the surface has to
/// act on.
///
/// Separate from the flight fields above rather than folded into them, because
/// every one of those describes a CARD (its cover, its style, what to conceal
/// while its twin is in the air) and a reveal has none. An origin that carried
/// both would be answering, for every post, half a set of questions that do not
/// apply to it.
///
/// `nil` on an origin means the surface cannot describe a row — it shows the
/// post as a tile, or does not know where it is — and the plain push is still
/// the honest answer.
@MainActor
public struct TextRevealOrigin {
    /// The row's rect, RE-ASKED at dismissal: the surface may have scrolled.
    /// `nil` means off screen, and the window falls back to a centred one.
    public let rowFrame: (UICoordinateSpace) -> CGRect?
    /// Where the row's caption ends when it is TRUNCATED — the cut below which
    /// the page is veiled, so the window shows no more than the card did.
    /// `nil` when the row shows its whole caption and there is no difference to
    /// hide. Read ONCE, at staging: it is a property of the caption, not of
    /// where the row happens to be, and a row that scrolled out cannot answer.
    public let captionEnd: CGFloat?
    /// The view the depth cue recedes — the content, not the chrome around it.
    public let depthView: () -> UIView?
    /// How far below the row's top edge its caption begins — zero for a row
    /// that shows only its caption, the author band plus its gap for one that
    /// names its author. The window is the WHOLE row, so the destination's
    /// caption has to be told where the row's own sits.
    public let captionTop: CGFloat
    /// Builds the card a DISMISSAL carries home, drawn fresh, rather than the
    /// page seen through a window — see `RevealGeometry.makeDismissStandIn`.
    /// `nil` keeps the page itself, which is still correct for a surface that
    /// cannot draw one.
    ///
    /// Handed the post the viewer actually STOPPED on, which after any paging
    /// is not the post that opened the feed. A source that lands on a fixed
    /// place — a marker, a row that must not be reordered — ignores it for the
    /// purpose of choosing WHERE to land: the two are different questions, and
    /// conflating them is how a list quietly re-sorted itself under the window.
    /// `nil` means nothing has settled yet.
    public let makeDismissStandIn: (PostID?) -> UIView?
    /// Builds what the OPENING starts as, for a source whose content the page
    /// does not repeat.
    ///
    /// A row does not need one: its caption is the page's caption, so the
    /// window can show the real page from frame 0 and be showing the right
    /// thing. A map's marker is a glyph on a tinted disc, and the page has no
    /// glyph — so without a stand-in the disc would open onto the page's top
    /// left corner, which is a window onto nothing the viewer tapped.
    ///
    /// `nil` is the row's answer and stays the default.
    public let makePresentStandIn: () -> UIView?
    /// Whether the page counter-translates so its caption lands where the
    /// SOURCE's caption is.
    ///
    /// True for a row, whose caption is the same words in the same place — that
    /// alignment is the whole reason the window reads as the card growing.
    /// FALSE for a marker: a disc has no caption, so there is nothing to align
    /// to, and asking anyway drags the page hundreds of points sideways under a
    /// stand-in that is covering it. Measured before this existed: `travel=448`
    /// for a 44pt disc.
    public let alignsPageToSource: Bool
    /// How the page meets the window closing over it — see `RevealPageFit`.
    /// `.clipped` is the transition as it always was.
    public let pageFit: RevealPageFit
    /// The source's own rounding. `nil` means the card's, which is what every
    /// row is; a marker supplies its own, and for a disc that is half its side.
    public let cornerRadius: CGFloat?
    /// The curve of that rounding — `nil` is the card's squircle. A source on
    /// circular arcs (For You's nearly-round friend faces) passes `.circular`
    /// — see `RevealGeometry.sourceCornerCurve`.
    public let cornerCurve: CALayerCornerCurve?
    /// The source's own fill, worn by the page for the length of the reveal and
    /// cross-faded back to its real ground. **`nil` means the source HAS NO
    /// GROUND** — a dressed icon, which is a mark on the map and nothing else.
    ///
    /// This is the colour transition, and it is not decoration: the window is
    /// the source's shape, so it has to be the source's COLOUR at frame 0 or
    /// the source appears to vanish at the instant it starts growing.
    ///
    /// ⚠️ IT USED TO MEAN "the card's", AND THAT COST FOUR SHIPPED FIXES.
    ///
    /// A row leaves this alone and means "whatever a card is"; a marker with no
    /// ground passes `nil` and means "nothing". Two meanings, one absence — and
    /// the resolution lived downstream in `TextRevealInstaller.sourceFill(for:)`
    /// as `origin.fill ?? PostGridListRowCell.cardFillColor`, whose fallback is
    /// `.secondarySystemBackground`: the SAME COLOUR the map passes for a disc.
    /// So the marker's deliberate `nil` was overwritten by a value identical to
    /// the one it was refusing, invisibly, and every rule written downstream on
    /// `sourceFill == nil` — the page-leaves law of `RevealPopAnimator` among
    /// them — could never once fire.
    ///
    /// The row's default now lives on the initialiser, where "the card's" is
    /// the row's own answer. Downstream, `nil` is a statement, not a shrug.
    /// That default is `Surface.card`, which `PostGridListRowCell.cardFillColor`
    /// is too: this type left PostGrid, where the cell lives (#2380).
    public let fill: UIColor?
    /// The row's author band, so the destination can borrow it for the flight —
    /// see `RevealGeometry.installDestinationAuthorBand`. `nil` for a row that
    /// names no author, which is every profile gallery's.
    public let authorBand: PostAuthorBandModel?
    /// Hide the row while the window taken from it is in the air, and put it
    /// back when it lands — the same bargain the flight fields above strike
    /// with `setConcealed`, for the same reason: a grab moves the window off
    /// the row, and a row left in place is then a second copy of the post the
    /// viewer believes they are holding. See `RevealGeometry.setSourceConcealed`.
    public let setConcealed: (Bool) -> Void
    /// The opening is over: `true` landed, `false` reversed mid-air. For chrome
    /// the opening FADED rather than dismissed.
    public let presentationDidEnd: (Bool) -> Void
    /// Last chance to move before the dismissal measures its landing — pinning
    /// a content inset, or scrolling the row back into view.
    /// Handed the post the viewer actually stopped on, like
    /// `makeDismissStandIn` above and for the same reason: this hook fires
    /// BEFORE the rect and the stand-in are read, so it is the one moment a
    /// source can decide what the close is landing on and move to meet it.
    /// A source that lands on a fixed place ignores it.
    public let willStageDismissal: (PostID?) -> Void
    /// The close is over, WHICHEVER WAY IT WENT: `true` committed, `false`
    /// sprang back. Both, because what it undoes is set on every dismissal.
    public let dismissalDidEnd: (Bool) -> Void

    public init(
        rowFrame: @escaping (UICoordinateSpace) -> CGRect?,
        captionEnd: CGFloat?,
        depthView: @escaping () -> UIView? = { nil },
        captionTop: CGFloat = 0,
        authorBand: PostAuthorBandModel? = nil,
        makeDismissStandIn: @escaping (PostID?) -> UIView? = { _ in nil },
        makePresentStandIn: @escaping () -> UIView? = { nil },
        alignsPageToSource: Bool = true,
        pageFit: RevealPageFit = .clipped,
        cornerRadius: CGFloat? = nil,
        cornerCurve: CALayerCornerCurve? = nil,
        fill: UIColor? = Surface.card,
        setConcealed: @escaping (Bool) -> Void = { _ in },
        presentationDidEnd: @escaping (Bool) -> Void = { _ in },
        willStageDismissal: @escaping (PostID?) -> Void = { _ in },
        dismissalDidEnd: @escaping (Bool) -> Void = { _ in }
    ) {
        self.rowFrame = rowFrame
        self.captionEnd = captionEnd
        self.depthView = depthView
        self.captionTop = captionTop
        self.authorBand = authorBand
        self.makeDismissStandIn = makeDismissStandIn
        self.makePresentStandIn = makePresentStandIn
        self.alignsPageToSource = alignsPageToSource
        self.pageFit = pageFit
        self.cornerRadius = cornerRadius
        self.cornerCurve = cornerCurve
        self.fill = fill
        self.setConcealed = setConcealed
        self.presentationDidEnd = presentationDidEnd
        self.willStageDismissal = willStageDismissal
        self.dismissalDidEnd = dismissalDidEnd
    }

    /// A copy with the two chrome callbacks swapped, and EVERYTHING ELSE
    /// carried across.
    ///
    /// ⚠️ This exists so that wrapping cannot drop anything, and it exists
    /// because wrapping dropped four things. A host that pushes the post owns
    /// the tab bar and has to wrap `presentationDidEnd` and `dismissalDidEnd`
    /// around its own dock work; the way to do that was to rebuild the struct
    /// at the call site, and the rebuild silently omitted `captionTop`,
    /// `authorBand`, `makeDismissStandIn` and `setConcealed`.
    ///
    /// Every field here carries a default, so the omission compiled and ran —
    /// and gave a profile gallery a reveal with no stand-in, no borrowed band,
    /// no source concealment (the row sat visible beside the window it was
    /// supposedly inside) and a caption offset of zero. Nothing failed; it just
    /// looked like an older build, which is exactly what it was.
    ///
    /// Add a field to this type and it flows through here for free. Rebuild the
    /// struct by hand instead and you are back to the same defect.
    ///
    /// The caller composes with the originals itself, because the two orders
    /// differ and only the caller knows why.
    public func replacingChrome(
        presentationDidEnd: @escaping (Bool) -> Void,
        dismissalDidEnd: @escaping (Bool) -> Void
    ) -> TextRevealOrigin {
        TextRevealOrigin(
            rowFrame: rowFrame,
            captionEnd: captionEnd,
            depthView: depthView,
            captionTop: captionTop,
            authorBand: authorBand,
            makeDismissStandIn: makeDismissStandIn,
            makePresentStandIn: makePresentStandIn,
            alignsPageToSource: alignsPageToSource,
            pageFit: pageFit,
            cornerRadius: cornerRadius,
            cornerCurve: cornerCurve,
            fill: fill,
            setConcealed: setConcealed,
            presentationDidEnd: presentationDidEnd,
            willStageDismissal: willStageDismissal,
            dismissalDidEnd: dismissalDidEnd
        )
    }
}

/// Everything the feed needs in order to fly a hero FROM a surface it knows
/// nothing about.
///
/// The alternative was for each feature to write its own `ZoomTransitionSource`
/// — which is what Maps does, and it is a reasonable pattern when the source is
/// genuinely unlike anything else (a pin *is* its own card). A post grid is
/// not: the card that flies is the feed's own `PostGridFlightCard`, and a
/// second feature reimplementing the source around it would either duplicate
/// that view or force it public for the sake of one caller. So the feed keeps
/// the card and the transition, and the origin is the seam.
///
/// Closures rather than a protocol because every question is asked at a
/// different moment — the frame at departure AND again at landing, the
/// concealment twice per flight — and a caller should not have to own an object
/// to answer four of them.
/// The posts that follow `after` in a source's own order — its next page when
/// it has to fetch one — for a full-screen feed that runs on past the window it
/// was opened on (#638).
///
/// `nil`: the source has no more, and the feed ends. An EMPTY list: nothing
/// right now (a failed page); the feed asks again on its next approach.
public typealias SnapFeedContinuation = @MainActor @Sendable (_ after: PostID) async -> [PostID]?

@MainActor
public struct SnapFeedHeroOrigin {
    /// The post itself. The card is built from the same model the origin drew
    /// from, so the two agree by construction rather than by a list of fields
    /// copied across a boundary.
    public let post: GalleryPost
    /// The run of posts the destination is being opened on, `post` first —
    /// the SAME window the caller's `postIDs` names, as models rather than as
    /// identifiers.
    ///
    /// It exists so the destination can render before its own fetch returns.
    /// A route carries ids, and ids are not a page: pushed cold, the feed has
    /// nothing to show until it has fetched, which is a black screen for the
    /// length of the round trip. The origin already drew these posts, so
    /// handing them over costs nothing and removes the wait. Empty is allowed
    /// and simply means "no projection" — the destination then hydrates the
    /// slow way, exactly as before.
    public let stream: [GalleryPost]
    /// Whether there is anything to fly AT ALL: media, or a row's words
    /// (`words`, #2985).
    ///
    /// ⚠️ Deliberately NOT the same question as `frame` returning nil, and
    /// conflating the two is the bug this field exists to end. A nil frame
    /// means "not on screen right now" — the origin scrolled away mid-flight,
    /// and the answer is a centred collapse. This means "there was never
    /// anything to fly": a text-only post is its words, and it has no media
    /// surface at either end of a flight. One is a transient fact about
    /// scrolling, the other a permanent fact about the post, and the
    /// presentation that follows from each is different — a hero flight in the
    /// first case, a plain push in the second.
    public let hasHero: Bool
    /// The pixels the origin is showing right now, so the card starts as its
    /// twin rather than as an approximation of it.
    public let cover: UIImage?
    /// The pixels the origin is showing NOW, re-asked when a close stages
    /// (#1332): a row that followed its carousel to page N while the viewer
    /// was on the post, then kept that page when the viewer swiped on to
    /// another post, wears page N — not the page `cover` captured at the tap.
    /// `nil`: the origin's picture does not change while the post is open.
    public let currentCover: (() -> UIImage?)?
    public let style: SnapFeedHeroStyle
    /// Where the origin is, in the given space — RE-ASKED at dismissal, since
    /// the surface may have scrolled. `nil` means off screen, and the flight
    /// falls back to a centred collapse rather than flying to a rect nobody
    /// can see.
    public let frame: (UICoordinateSpace) -> CGRect?
    /// Whether the origin is visible at all. Asked separately from `frame`
    /// because a dismissal needs the answer before it has a container space to
    /// measure in.
    public let isOnScreen: () -> Bool
    /// Hide the real thing while its twin is in the air, and put it back after.
    public let setConcealed: (Bool) -> Void
    /// ⚠️ A SURFACE ALREADY PLAYING THE TAPPED POST, for the flight to carry
    /// into its window — the OPENING's half of the live-media story.
    ///
    /// Without it a card takes off wearing the post's poster and the video only
    /// starts once the page has landed: the viewer taps a clip that is playing
    /// under their finger and watches it become a photograph for the length of
    /// the flight. Filmed on a place page's Activity list.
    ///
    /// Nil is ordinary and means "not live yet" — a row is routinely granted
    /// its player by the very tap that opens it, so the flight asks again while
    /// the card is in the air.
    /// ⚠️ THE POST WAS OPENED BY ITS COMMENT COUNT, so it arrives with the
    /// thread already up.
    ///
    /// Carried on the origin rather than acted on at the tap, because only the
    /// destination knows when it is safe to spend the engagement's layout — the
    /// same division For You's own comment chip already uses.
    ///
    /// Never set for a TEXT post: its page IS its thread, so it arrives there by
    /// tapping the card at all, and a chip promising a shortcut to where the
    /// card goes anyway would be a second control for one destination.
    public let opensComments: Bool
    public let donateLiveMedia: (() -> UIView?)?

    /// The view the depth cue recedes — the content, not the chrome around it.
    public let depthView: () -> UIView?
    /// How to open this post as a REVEAL when there is no hero to fly — see
    /// `TextRevealOrigin`. `nil` keeps the plain push.
    public let textReveal: TextRevealOrigin?
    /// The source's own rounding, when its style's is not it — a DISC passes
    /// half its side, so the card leaves as a circle and lands as one. `nil`
    /// keeps the style's.
    public let cornerRadius: CGFloat?
    /// The curve of that rounding, for a source whose own radius is NOT a
    /// disc's — the sound sheet's tiles are a fixed 12pt squircle. `nil`
    /// keeps the card's rule: the style's squircle, or a circle whenever
    /// `cornerRadius` is set (a disc).
    ///
    /// ⚠️ The two have to agree with the source at the landing, or the frame
    /// the card is taken away in swaps one corner for another — filmed on the
    /// sound sheet as a flash of the tile's corners at the end of a close.
    public let cornerCurve: CALayerCornerCurve?
    /// The picture the PAGE opens on, for a source that is not drawing the
    /// post at all — a friend's FACE opening onto their post.
    ///
    /// ⚠️ It changes what the card is at both ends. A tile IS the post, so its
    /// card is one picture growing; a face is not, so the card cross-dissolves
    /// from the face (`cover`) to this as it grows, and back to the face as a
    /// close lands — whatever post the viewer ended on. `nil` is every tile
    /// and row: the card is the source's own picture, and a close blends only
    /// when it leaves from another post.
    public let pagePicture: UIImage?
    /// The picture of ANY post in `stream`, for a source that is not drawing
    /// the post (`pagePicture`'s case) — answered from memory when it can be,
    /// and otherwise LOADED: `nil` now, and the picture handed to the callback
    /// when it lands (at most once), so a card already in the air can still
    /// dissolve into it.
    ///
    /// ⚠️ `pagePicture` ALONE WAS A PEEK AT A CACHE, and for the one source
    /// that needs it the cache is usually cold: a friend's posts are drawn
    /// nowhere on the screen their face sits on, so nothing had ever loaded
    /// them. The face flew as a big disc into the page and back, the post's
    /// media nowhere in the window at either end — filmed on For You's
    /// stories. It also answers for the post the viewer ENDED on, which a
    /// close needs whenever that page has no still of its own (a video).
    ///
    /// Setting it marks the source as not drawing the post, like
    /// `pagePicture` does, whether or not it has an answer yet. `nil` is
    /// every source that draws its post.
    public let pagePictureOf: ((PostID, @escaping (UIImage) -> Void) -> UIImage?)?
    /// Takes the flight's live surface at a CLOSE's landing, so the item the
    /// card lands on is already playing the frame the card was showing when
    /// the card is taken away — `ZoomTransitionSource.zoomAdoptLiveMediaView`,
    /// for a source outside this feature.
    ///
    /// ⚠️ WITHOUT IT A PLAYING ITEM LANDS ON ITS THUMBNAIL. The card goes, the
    /// item under it is still showing the poster it rested on while its row
    /// was covered, and its own player starts only once the screen is back —
    /// a flash of the thumbnail between two frames of video. Filmed on For
    /// You's Following cards. `nil` keeps today's landing.
    public let adoptLandingLiveMedia: ((UIView) -> Void)?
    /// Whether the item the close lands on is drawing yet — the card is held
    /// over it until it is (`ZoomTransitionSource.zoomLandingMediaIsReady`).
    /// `nil`: nothing to wait for.
    public let landingMediaIsReady: (() -> Bool)?
    /// The item's OWN moving picture for a close from ANOTHER post — the
    /// viewer paged on, and the close comes home to the item that opened the
    /// feed (#923). A surface showing the item's clip, resumed from where it
    /// was parked at the tap; the card fades it in over the page it leaves,
    /// and the landing hands it to `adoptLandingLiveMedia` instead of the
    /// card's departure surface, which is the other post's. `nil` (or a nil
    /// answer: nothing parked) lands such a close on the item's still.
    public let returnLiveMedia: (() -> UIView?)?
    /// A close that resumed `returnLiveMedia` was abandoned: the post stays
    /// open, and the item's clip waits, paused, for the next close.
    public let pauseReturnLiveMedia: (() -> Void)?
    /// Hands the item the clip `returnLiveMedia` gave the card, at the landing
    /// of a close from another post (#951) — kept apart from
    /// `adoptLandingLiveMedia` so a surface can take its own clip back without
    /// also starting to adopt the page's playback on SAME-post closes, which it
    /// has never done. `nil` falls back to `adoptLandingLiveMedia`.
    public let adoptReturnLiveMedia: ((UIView) -> Void)?
    /// Whether the item a close from another post lands on is drawing what it
    /// should yet: its clip once `adoptReturnLiveMedia` took one, its still
    /// otherwise. `nil` falls back to `landingMediaIsReady`.
    public let returnLandingIsReady: (() -> Bool)?
    /// The source's FURNITURE, drawn fresh — what sits over the picture at
    /// rest (a card's caption over its foot). The card wears it at the source
    /// end and the flight fades it as the card grows, the way a brick's
    /// counters leave. `nil`: the card is the picture alone.
    public let restingOverlay: (() -> UIView?)?
    /// What the viewer has staked on the post, for a brick whose heart shows
    /// it: the card's heart is the points' red once there is any, as on the
    /// brick. Read when the card is built — open and close alike. 0: the
    /// readout's white heart.
    public let viewerStake: () -> Int
    /// Last chance to move before a CLOSE measures where it lands — the hero's
    /// twin of `TextRevealOrigin.willStageDismissal`, called as the flight
    /// home is staged and before `frame` is asked for it.
    ///
    /// ⚠️ A source NESTED in something that scrolls needs it. A grid's own
    /// source pins its inset and brings its tile back here
    /// (`GridZoomSource.zoomSourceWillStageDismissal`); a source outside
    /// this feature had no such moment, so a row that scrolled under the open
    /// post — or a list whose inset the pop animates — was measured wherever
    /// it happened to be, and the card landed beside it. Filmed on For You's
    /// Friends and Following rows.
    public let willStageDismissal: () -> Void
    /// The page of a COLLECTION the source is showing — the destination opens
    /// the post on it (`SnapFeedViewController.openMediaPage`). `nil`: the
    /// first page, or a source with no pages to speak of.
    ///
    /// ⚠️ A card's carousel shows several items at once and opens on the one
    /// TAPPED, which is routinely not the first: without this the flight left
    /// from item two and the page arrived on item one, wearing item two's
    /// live clip.
    public let mediaPage: Int?
    /// The traffic the other way, live: the open post's carousel moved, so
    /// the source follows it and the close lands on the page the viewer is
    /// looking at. `nil`: the source does not follow.
    public let followMediaPage: ((PostID, Int) -> Void)?
    /// Whether a source that follows the pages can SHOW page `page` (0-based)
    /// itself. A shared gallery's grid shows its first nine; its veiled 9th
    /// stands for the rest (#2820). A close on a page it cannot show lands on
    /// a different picture, so it dissolves from the page on screen into the
    /// source's own (`SettledDeparture`, #1326), as a tile's close does —
    /// the owner, 2026-12-10. `nil`: every page it follows.
    public let showsMediaPage: ((Int) -> Bool)?
    /// The source never flies a player: what it shows moving is a baked
    /// preview sheet, not a clip — a shared gallery's video tile (#2820). So
    /// the page decodes from take-off instead of holding its playback back
    /// for the landing, and the flight brings the page's first frame into
    /// the card mid-air: the map marker's route (`ZoomTransitionSource
    /// .zoomFlightCarriesLivePlayer`). The owner, 2026-12-10: a tile's clip
    /// started a second and a half after the landing.
    public let fliesNoPlayer: Bool
    /// How the feed goes on past `stream` — the source's next posts, in its
    /// order (#638). `nil`: the window is the whole set (a place, a sound, a
    /// claim), and the feed ends where it does.
    public let continuation: SnapFeedContinuation?
    /// The post's WORDS, flown as the hero's live content (#2985): a list row
    /// of words opens through the hero and closes into it, its twin built
    /// from the row's own component at every staging, landing on — and
    /// leaving from — the page's card as the page says it draws it
    /// (`WordsPageEnd`, nil while the page cannot say). Nil for every source
    /// that flies a picture, and for a row that cannot build one (the flight
    /// then flies the picture card, as before).
    public let words: ((WordsPageEnd?) -> (any ZoomFlightCard)?)?

    public init(
        post: GalleryPost,
        stream: [GalleryPost] = [],
        hasHero: Bool = true,
        cover: UIImage?,
        style: SnapFeedHeroStyle,
        frame: @escaping (UICoordinateSpace) -> CGRect?,
        isOnScreen: @escaping () -> Bool,
        setConcealed: @escaping (Bool) -> Void,
        donateLiveMedia: (() -> UIView?)? = nil,
        opensComments: Bool = false,
        depthView: @escaping () -> UIView? = { nil },
        textReveal: TextRevealOrigin? = nil,
        cornerRadius: CGFloat? = nil,
        cornerCurve: CALayerCornerCurve? = nil,
        pagePicture: UIImage? = nil,
        pagePictureOf: ((PostID, @escaping (UIImage) -> Void) -> UIImage?)? = nil,
        adoptLandingLiveMedia: ((UIView) -> Void)? = nil,
        landingMediaIsReady: (() -> Bool)? = nil,
        returnLiveMedia: (() -> UIView?)? = nil,
        pauseReturnLiveMedia: (() -> Void)? = nil,
        adoptReturnLiveMedia: ((UIView) -> Void)? = nil,
        returnLandingIsReady: (() -> Bool)? = nil,
        restingOverlay: (() -> UIView?)? = nil,
        viewerStake: @escaping () -> Int = { 0 },
        willStageDismissal: @escaping () -> Void = {},
        mediaPage: Int? = nil,
        followMediaPage: ((PostID, Int) -> Void)? = nil,
        showsMediaPage: ((Int) -> Bool)? = nil,
        fliesNoPlayer: Bool = false,
        currentCover: (() -> UIImage?)? = nil,
        continuation: SnapFeedContinuation? = nil,
        words: ((WordsPageEnd?) -> (any ZoomFlightCard)?)? = nil
    ) {
        self.post = post
        self.stream = stream
        self.hasHero = hasHero
        self.cover = cover
        self.style = style
        self.frame = frame
        self.isOnScreen = isOnScreen
        self.setConcealed = setConcealed
        self.donateLiveMedia = donateLiveMedia
        self.opensComments = opensComments
        self.depthView = depthView
        self.textReveal = textReveal
        self.cornerRadius = cornerRadius
        self.cornerCurve = cornerCurve
        self.pagePicture = pagePicture
        self.pagePictureOf = pagePictureOf
        self.adoptLandingLiveMedia = adoptLandingLiveMedia
        self.landingMediaIsReady = landingMediaIsReady
        self.returnLiveMedia = returnLiveMedia
        self.pauseReturnLiveMedia = pauseReturnLiveMedia
        self.adoptReturnLiveMedia = adoptReturnLiveMedia
        self.returnLandingIsReady = returnLandingIsReady
        self.restingOverlay = restingOverlay
        self.viewerStake = viewerStake
        self.willStageDismissal = willStageDismissal
        self.mediaPage = mediaPage
        self.followMediaPage = followMediaPage
        self.showsMediaPage = showsMediaPage
        self.fliesNoPlayer = fliesNoPlayer
        self.currentCover = currentCover
        self.continuation = continuation
        self.words = words
    }
}

/// Whether a close must dissolve FROM the page on screen into the source's
/// own cover (#1326): it lands on another post, or on the same collection
/// left on a page past its head — the cover is the head, so flying it would
/// swap the picture the viewer is looking at for page 1 at the grab.
public enum SettledDeparture {
    public static func blends(departure: PostID?, arrival: PostID?, mediaPage: Int?) -> Bool {
        guard let departure else { return false }
        return departure != arrival || (mediaPage ?? 0) > 0
    }
}
