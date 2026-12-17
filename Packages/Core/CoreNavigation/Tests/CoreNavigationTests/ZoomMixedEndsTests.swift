import Testing
import UIKit
@testable import CoreNavigation
@testable import Transitions

/// A close whose two ends differ (#2987): the reader is a pager, so a row of
/// words closes from a photograph's page, a photograph's tile from a text
/// page, a row of words from another post's words — through ONE flight, the
/// landing's operand and the page's (`ZoomMixedEndsCard`).
///
/// What the owner's law asks of every pose: never two texts on screen at
/// once. Different kinds keep the landing's operand opaque behind and fade
/// only the page's; two posts' words fade through the ground.
@MainActor
struct ZoomMixedEndsTests {
    private let tile = CGRect(x: 0, y: 300, width: 402, height: 180)
    private let page = CGRect(x: 0, y: 0, width: 402, height: 874)
    private let listGround = UIColor.systemMint

    /// Whether `mixed` shows its two operands at these alphas, to a hair
    /// (alpha is stored as a float).
    private func shows(_ mixed: ZoomMixedEndsCard, tile: CGFloat, page: CGFloat) -> Bool {
        abs(mixed.debugAlphas.tile - tile) < 1e-6 && abs(mixed.debugAlphas.page - page) < 1e-6
    }

    private func close(
        _ content: EndProbe, page pageContent: EndProbe?, pageWords: Bool,
        anotherPost: Bool = false, presents: Bool = false
    ) -> (ZoomFlight, PageProbe) {
        let destination = PageProbe(content: pageContent, words: pageWords)
        let flight = ZoomFlight.build(
            source: LandingProbe(card: content, anotherPost: anotherPost), destination: destination,
            sourceFrame: tile, pageFrame: page, presents: presents
        )
        return (flight, destination)
    }

    // MARK: - When the page joins the flight

    /// Different kinds, or two posts' words: the page's own content is an
    /// operand. One post's words are one view; two pictures blend in their
    /// own card.
    @Test func thePageJoinsOnlyWhenItsEndIsNotTheCardsOwn() {
        let needs = { ZoomMixedEndsCard.pageNeedsItsOwnOperand(tileWords: $0, pageWords: $1, leavesAnotherPost: $2) }
        #expect(needs(true, false, false), "words onto a photograph's page")
        #expect(needs(false, true, false), "a photograph onto a text page")
        #expect(needs(true, true, true), "words onto another post's words")
        #expect(!needs(true, true, false), "a row's own words are one view")
        #expect(!needs(false, false, true), "two pictures blend in their card")
        #expect(!needs(false, false, false))
    }

    /// Words laid out apart from the page's (#2988) always carry the page's
    /// words as the other operand, both legs; on a present nothing else does.
    @Test func wordsLaidOutApartAlwaysTakeThePagesWords() {
        let needs = ZoomMixedEndsCard.pageNeedsItsOwnOperand
        #expect(needs(true, true, false, true, true), "a tile of words opening")
        #expect(needs(true, true, false, true, false), "a tile of words closing")
        #expect(!needs(true, true, false, false, true), "a row's words opening are one view")
        #expect(!needs(false, false, false, false, true), "a picture opening")
        #expect(!needs(true, false, false, false, true), "an opening never mixes kinds")
    }

    /// An opening from a tile of words (#2988): the tile's twin and the
    /// page's words, through the ground — the twin out first, then the page's
    /// words in, never both.
    @Test func aTileOfWordsOpensThroughTheGround() throws {
        let twin = EndProbe.apart()
        let pageWords = EndProbe.words()
        let (flight, destination) = close(twin, page: pageWords, pageWords: true, presents: true)
        let mixed = try #require(flight.mediaCard as? ZoomMixedEndsCard)
        #expect(destination.departureAsks == 1, "the page's words were not asked for")
        #expect(mixed.zoomContentRelation == .differentLayout)
        for share in stride(from: CGFloat(0), through: 1, by: 0.05) {
            flight.poseInterpolated(1 - share, from: page.size, to: tile, startCornerRadius: 50)
            let alphas = mixed.debugAlphas
            #expect(!(alphas.tile > 0.001 && alphas.page > 0.001), "two texts at once at \(share)")
        }
        flight.poseAtSource()
        #expect(shows(mixed, tile: 1, page: 0), "the tile end is the twin alone")
        flight.poseAsPage(cornerRadius: 50)
        #expect(shows(mixed, tile: 0, page: 1), "the page end is the page's words alone")
    }

    /// A present is never mixed otherwise: it lands on the post it opened.
    @Test func aPresentFliesTheCardAlone() {
        let (flight, destination) = close(.words(), page: .picture(), pageWords: false, presents: true)
        #expect(!(flight.mediaCard is ZoomMixedEndsCard))
        #expect(destination.departureAsks == 0)
    }

    /// A row's own words close as one view (#2985): the page is not asked.
    @Test func aRowClosingOnItsOwnWordsIsNotMixed() {
        let (flight, destination) = close(.words(), page: .words(), pageWords: true)
        #expect(!(flight.mediaCard is ZoomMixedEndsCard))
        #expect(destination.departureAsks == 0)
    }

    // MARK: - Words onto a photograph's page

    /// The row's words opaque behind on the list's ground; the photograph,
    /// in the page's composition, fading over them — whole at the page end,
    /// gone at the landing, half at half.
    @Test func aPhotographFadesOverTheRowsWords() throws {
        let words = EndProbe.words(ground: listGround)
        let (flight, _) = close(words, page: .picture(), pageWords: false)
        let mixed = try #require(flight.mediaCard as? ZoomMixedEndsCard)
        #expect(mixed.zoomContentRelation == .differentKind)
        flight.poseAsPage(cornerRadius: 50)
        #expect(shows(mixed, tile: 1, page: 1), "the first frame is the page")
        flight.poseInterpolated(0.5, from: page.size, to: tile, startCornerRadius: 50)
        #expect(abs(mixed.debugAlphas.tile - 1) < 1e-6)
        #expect(abs(mixed.debugAlphas.page - 0.5) < 1e-6, "the blend rides the flight's progress")
        flight.poseAtSource()
        #expect(shows(mixed, tile: 1, page: 0), "the landing is the row alone")
    }

    /// The window takes the landing's ground from the first frame of the
    /// close, never the page's black: the photograph fades over the colour
    /// the row lands on.
    @Test func theWindowTakesTheLandingsGround() throws {
        let (flight, _) = close(.words(ground: listGround), page: .picture(), pageWords: false)
        let mixed = try #require(flight.mediaCard as? ZoomMixedEndsCard)
        #expect(flight.card.backgroundColor == listGround)
        #expect(mixed.backgroundColor == listGround)
        #expect(mixed.pageWindow.backgroundColor == .black, "the page keeps its own composition")
    }

    /// The row's words are never resized by the flight, and are posed at
    /// their landing look all the way (`setZoomContentBlend(1)`).
    @Test func theRowsWordsKeepTheirSizeAndTheirLandingLook() throws {
        let words = EndProbe.words(ground: listGround)
        words.frame = CGRect(x: 0, y: 0, width: 394, height: 240)
        let (flight, _) = close(words, page: .picture(), pageWords: false)
        flight.poseAsPage(cornerRadius: 50)
        flight.poseInterpolated(0.3, from: page.size, to: tile, startCornerRadius: 50)
        flight.poseAtSource()
        #expect(words.bounds.size == CGSize(width: 394, height: 240))
        #expect(Set(words.blends) == [1], "the row's twin left its landing look")
        #expect(words.poses.allSatisfy { $0.tileShare == 1 }, "the row's cut left its landing look")
    }

    // MARK: - A photograph onto a text page

    /// The tile's picture opaque behind, placed as the window; the page's
    /// card fading over it, posed by itself at the page's look.
    @Test func aTextPagesCardFadesOverTheTilesPicture() throws {
        let picture = EndProbe.picture()
        let card = EndProbe.words()
        card.frame = CGRect(x: 0, y: 0, width: 394, height: 300)
        let (flight, destination) = close(picture, page: card, pageWords: true)
        let mixed = try #require(flight.mediaCard as? ZoomMixedEndsCard)
        #expect(destination.departureAsks == 1)
        #expect(mixed.zoomContentRelation == .differentKind)
        flight.poseInterpolated(0.25, from: page.size, to: tile, startCornerRadius: 50)
        #expect(picture.frame == mixed.bounds, "the picture covers the window")
        #expect(card.bounds.size == CGSize(width: 394, height: 300), "the page's words were resized")
        #expect(card.poses.allSatisfy { $0.tileShare == 0 }, "the page's card left the page's look")
        #expect(abs(mixed.debugAlphas.tile - 1) < 1e-6)
        #expect(abs(mixed.debugAlphas.page - 0.75) < 1e-6)
    }

    /// A cancelled grab goes back to the page's content in full.
    @Test func aCancelGoesBackToThePageInFull() throws {
        let (flight, _) = close(.picture(), page: .words(), pageWords: true)
        let mixed = try #require(flight.mediaCard as? ZoomMixedEndsCard)
        flight.poseFloating(scale: 0.8, cornerRadius: 40)
        #expect(abs(mixed.debugAlphas.page - 1) < 1e-6, "a held grab is still the page")
        flight.poseInterpolated(0.6, from: page.size, to: tile, startCornerRadius: 50)
        flight.poseAsPage(cornerRadius: 50)
        #expect(shows(mixed, tile: 1, page: 1))
    }

    /// A text page that cannot draw its card yet (a post not loaded) still
    /// flies: its ground fades over the landing, never a black window.
    @Test func aPageWithNoWordsYetFliesItsGround() throws {
        let destination = PageProbe(content: nil, words: true, standIn: true)
        let flight = ZoomFlight.build(
            source: LandingProbe(card: .picture(), anotherPost: false), destination: destination,
            sourceFrame: tile, pageFrame: page
        )
        let mixed = try #require(flight.mediaCard as? ZoomMixedEndsCard)
        #expect(mixed.pageWindow.backgroundColor == PageProbe.textGround)
    }

    // MARK: - Another post's words

    /// Two posts' words fade through the ground: the page's out first, the
    /// row's in last, never both above zero — swept, and as the keyframes an
    /// animated close draws.
    @Test func anotherPostsWordsFadeThroughTheGround() throws {
        let (flight, _) = close(.words(), page: .words(), pageWords: true, anotherPost: true)
        let mixed = try #require(flight.mediaCard as? ZoomMixedEndsCard)
        #expect(mixed.zoomContentRelation == .differentLayout)
        for step in 0...200 {
            flight.poseInterpolated(CGFloat(step) / 200, from: page.size, to: tile, startCornerRadius: 50)
            let alphas = mixed.debugAlphas
            #expect(!(alphas.tile > 0 && alphas.page > 0), "two texts at step \(step)")
        }
        flight.poseAsPage(cornerRadius: 50)
        #expect(shows(mixed, tile: 0, page: 1))
        flight.poseAtSource()
        #expect(shows(mixed, tile: 1, page: 0))
    }

    /// ⚠️ A RESIZED VIEW IS NEVER FADED, and a faded one never resized: the
    /// pose's keyframes dropped the frame animation of a view given both, and
    /// the page jumped to the landing's size at take-off (filmed).
    @Test func theViewsThatResizeAreNeverTheViewsThatFade() throws {
        let (flight, _) = close(.words(), page: .words(), pageWords: true, anotherPost: true)
        let mixed = try #require(flight.mediaCard as? ZoomMixedEndsCard)
        let fades = mixed.debugFadeFrames
        UIView.animate(withDuration: 0.42) {
            flight.poseInterpolated(0.7, from: page.size, to: tile, startCornerRadius: 50)
        }
        flight.poseAtSource()
        #expect(mixed.debugResizedAlphas.allSatisfy { abs($0 - 1) < 1e-6 }, "a resized operand was faded")
        #expect(mixed.debugFadeFrames == fades, "a fade was resized")
        #expect(mixed.pageWindow.frame.size == tile.size, "the page's window did not follow the window")
    }

    // MARK: - What a mixed close leaves alone

    /// The page keeps its clip and flies no replica of its furniture: a
    /// caption fading over the landing's words would be two texts, and a
    /// surface the card did not adopt would be lost to a cancelled grab.
    @Test func aMixedCloseTakesNoSurfaceAndNoReplica() {
        let (_, destination) = close(.words(), page: .picture(), pageWords: false)
        #expect(destination.donationAsks == 0)
        #expect(destination.chromeAsks == 0)
    }

    /// The window wears the landing's corner and rim: the landing is the
    /// card's own end.
    @Test func theLandingsCornerIsTheWindows() throws {
        let (flight, _) = close(.picture(), page: .words(), pageWords: true)
        flight.poseAtSource()
        #expect(flight.card.layer.cornerRadius == 12)
    }
}

// MARK: - Stage doubles

private final class LandingProbe: NSObject, ZoomTransitionSource {
    private let card: EndProbe
    private let anotherPost: Bool
    init(card: EndProbe, anotherPost: Bool) {
        self.card = card
        self.anotherPost = anotherPost
    }
    func zoomHeroFrame(in container: UICoordinateSpace) -> CGRect { .zero }
    var zoomSourceIsOnScreen: Bool { true }
    func makeZoomFlightCard() -> any ZoomFlightCard { card }
    func setZoomSourceHidden(_ hidden: Bool) {}
    var zoomLandingReceivesWords: Bool { true }
    var zoomDismissalLeavesAnotherPost: Bool { anotherPost }
}

/// A reader's page: a photograph's (black, a picture area) or a text page's
/// (its ground), and its content for a mixed close.
private final class PageProbe: NSObject, ZoomTransitionDestination {
    static let textGround = UIColor.systemYellow
    private let content: EndProbe?
    private let words: Bool
    private let standIn: Bool
    private(set) var departureAsks = 0
    private(set) var donationAsks = 0
    private(set) var chromeAsks = 0

    init(content: EndProbe?, words: Bool, standIn: Bool = false) {
        self.content = content
        self.words = words
        self.standIn = standIn
    }

    func zoomTargetFrame(in container: UICoordinateSpace) -> CGRect { .zero }
    func zoomFlightChrome() -> UIView? {
        chromeAsks += 1
        return UIView()
    }
    func setZoomContentHidden(_ hidden: Bool) {}
    func zoomTransitionDidEnd() {}
    var isReadyForInteractiveDismissal: Bool { true }
    func setContentScrollEnabled(_ enabled: Bool) {}
    var zoomPageDrawsWords: Bool { words }
    func zoomDonateLiveMediaView() -> UIView? {
        donationAsks += 1
        return nil
    }
    func zoomPageFraming(sourcePicture: UIImage?) -> ZoomPageFraming? {
        words
            ? ZoomPageFraming(mediaAspect: CGSize(width: 9, height: 19), backdrop: .ground(Self.textGround),
                              pictureArea: CGRect(x: 0, y: 0, width: 1, height: 1), fillsArea: true)
            : ZoomPageFraming(mediaAspect: CGSize(width: 3, height: 4), backdrop: .black,
                              pictureArea: CGRect(x: 0, y: 0, width: 1, height: 0.86), fillsArea: true)
    }
    func makeZoomPageContent() -> (any ZoomFlightCard)? {
        departureAsks += 1
        if standIn { return ZoomStillContent(picture: nil, drawsWords: true) }
        return content
    }
}

/// One end's content: words that place themselves, or a picture the flight
/// places. Records what the flight asks of it.
private final class EndProbe: UIView, ZoomFlightCard {
    private let relation: ZoomContentRelation
    private let ground: UIColor?
    private(set) var blends: [CGFloat] = []
    private(set) var poses: [ZoomContentPose] = []

    static func words(ground: UIColor? = nil) -> EndProbe { EndProbe(relation: .sameLayout, ground: ground) }
    static func picture() -> EndProbe { EndProbe(relation: .differentKind, ground: nil) }
    /// A tile's words, laid out apart from the page's (#2988).
    static func apart() -> EndProbe { EndProbe(relation: .differentLayout, ground: nil) }

    private init(relation: ZoomContentRelation, ground: UIColor?) {
        self.relation = relation
        self.ground = ground
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    var zoomRestingCornerRadius: CGFloat { 12 }
    var zoomRestingChrome: UIView? { nil }
    func setZoomCornerRadius(_ radius: CGFloat) {}

    var zoomContentRelation: ZoomContentRelation { relation }
    var zoomContentGround: UIColor? { ground }
    func setZoomContentBlend(_ t: CGFloat) { blends.append(t) }
    func applyZoomContentPose(_ pose: ZoomContentPose) { poses.append(pose) }
}
