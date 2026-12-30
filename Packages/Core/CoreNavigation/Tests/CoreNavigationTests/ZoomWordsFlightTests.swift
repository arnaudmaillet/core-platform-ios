import TestSupport
import Testing
import UIKit
@testable import CoreNavigation
@testable import Transitions

/// A page of words in the hero (#3229): the four rows of the issue's table,
/// at the source, half way and at the page, on the one flight there is.
@MainActor
struct ZoomWordsFlightTests {
    private static let page = CGRect(x: 0, y: 0, width: 440, height: 956)
    private static let marker = CGRect(x: 100, y: 300, width: 44, height: 44)
    private static let ground = UIColor.red

    private struct Stage {
        let flight: ZoomFlight
        let card: WordsCard
        let destination: WordsPage
        let source: WordsSource
    }

    private static func stage(page ground: UIColor?, onto face: ZoomRestingFace, takesWords: Bool = true) -> Stage {
        let card = WordsCard(face: face)
        let source = WordsSource(card: card, takesWords: takesWords)
        let destination = WordsPage(ground: ground)
        let flight = ZoomFlight.build(source: source, destination: destination, sourceFrame: marker, pageFrame: page)
        return Stage(flight: flight, card: card, destination: destination, source: source)
    }

    /// The window's size `share` of the way from the page to the marker.
    private static func size(at share: CGFloat) -> CGSize {
        CGSize(
            width: page.width + (marker.width - page.width) * share,
            height: page.height + (marker.height - page.height) * share
        )
    }

    // MARK: - The table

    /// Words onto a text marker: the words, the ground alone, the mark.
    @Test func wordsOntoAMark() throws {
        let stage = Self.stage(page: Self.ground, onto: .mark)
        let window = try #require(stage.flight.card as? ZoomPageWindowCard)
        #expect(window.backgroundColor == Self.ground, "a frame of another ground around the words")

        for (share, words, mark) in [(0, 1, 0), (0.5, 1, 0), (0.86, 0, 0), (1, 0, 1)] as [(CGFloat, CGFloat, CGFloat)] {
            window.fadeWords(at: Self.size(at: share))
            #expect(stage.destination.opacities.last == words, "words at \(share)")
            #expect(stage.card.alpha == mark, "mark at \(share)")
        }
        // The mark keeps its own size in the middle of the window, at any size.
        stage.flight.poseAsPage(cornerRadius: 55)
        #expect(stage.card.frame.size == Self.marker.size)
        #expect(abs(stage.card.center.x - Self.page.midX) < 0.01 && abs(stage.card.center.y - Self.page.midY) < 0.01)
        stage.flight.poseAtSource()
        #expect(stage.flight.card.frame == Self.marker)
        #expect(stage.card.frame == CGRect(origin: .zero, size: Self.marker.size))
        #expect(stage.card.radius == 22, "a mark squared off in its window")
    }

    /// Words onto a photo: it stands whole behind, only the words fade.
    @Test func wordsOntoAPicture() throws {
        let stage = Self.stage(page: Self.ground, onto: .picture)
        let window = try #require(stage.flight.card as? ZoomPageWindowCard)
        for (share, words) in [(0, 1), (0.5, 1), (1, 0)] as [(CGFloat, CGFloat)] {
            window.fadeWords(at: Self.size(at: share))
            #expect(stage.destination.opacities.last == words, "words at \(share)")
            #expect(stage.card.alpha == 1, "the picture faded at \(share)")
        }
        // It covers the window at every size: no ground shows round it.
        stage.flight.poseAsPage(cornerRadius: 55)
        #expect(stage.card.frame == CGRect(origin: .zero, size: Self.page.size))
    }

    /// A photo onto a text marker, or onto another photo: the flight a picture
    /// always had, on a source that takes words. The marker, ground and glyph
    /// as one, is the card, whole; the blend is the picture's alone.
    @Test(arguments: [ZoomRestingFace.mark, .picture])
    func aPictureFliesAsBefore(onto face: ZoomRestingFace) {
        let stage = Self.stage(page: nil, onto: face)
        #expect(stage.flight.card === stage.card, "a photo's page got a window of words")
        #expect(!stage.flight.wordsAreRiding)
        for t in [0, 0.5, 1] as [CGFloat] {
            stage.flight.poseInterpolated(t, from: Self.page.size, to: Self.marker, startCornerRadius: 55)
            #expect(stage.card.blends.last == t)
            #expect(stage.card.alpha == 1, "the marker faded at \(t)")
        }
        stage.flight.rideAtSource(settling: false)
        stage.flight.rideOpens(cornerRadius: 55)
        #expect(stage.destination.states.isEmpty && stage.destination.opacities.isEmpty)
        #expect(stage.destination.openings == 0)
    }

    /// Everywhere but the map (#3019): the page is not even asked.
    @Test func aSourceThatTakesNoWordsChangesNothing() {
        let stage = Self.stage(page: Self.ground, onto: .picture, takesWords: false)
        #expect(stage.destination.groundAsked == 0)
        #expect(stage.flight.card === stage.card)
    }

    // MARK: - The page rides the window

    @Test func theLivePageIsToldBothEnds() throws {
        let stage = Self.stage(page: Self.ground, onto: .mark)
        stage.flight.rideAtSource(settling: false)
        let first = try #require(stage.destination.states.last)
        #expect(first.card == Self.marker && first.progress == 1 && !first.isSettling && first.cornerRadius == 22)
        #expect(stage.destination.opacities.last == 0, "the words showed on the marker at the take-off")
        #expect(stage.flight.wordsAreRiding)

        stage.flight.rideOpens(cornerRadius: 55)
        let last = try #require(stage.destination.states.last)
        #expect(last.card == Self.page && last.progress == 0 && last.isSettling && last.cornerRadius == 55)
        #expect(stage.destination.openings == 1, "the words' fade was not handed over with the flight")
    }

    /// A post that is not loaded yet (#2723): the window flies on the page's
    /// ground, and says that nothing rides it.
    @Test func aColdPageFliesOnItsGround() throws {
        let stage = Self.stage(page: Self.ground, onto: .mark)
        stage.destination.isLoaded = false
        stage.flight.rideAtSource(settling: false)
        #expect(!stage.flight.wordsAreRiding)
        #expect(try #require(stage.flight.card as? ZoomPageWindowCard).backgroundColor == Self.ground)
    }

    /// The opening's fades leave when a finger catches it, and the window's
    /// size says the same from there.
    @Test func aCaughtOpeningFollowsItsSize() throws {
        let stage = Self.stage(page: Self.ground, onto: .mark)
        let window = try #require(stage.flight.card as? ZoomPageWindowCard)
        window.startOpeningFades()
        #expect(stage.card.layer.animationKeys()?.isEmpty == false)
        window.stopOpeningFades()
        #expect(stage.card.layer.animationKeys()?.isEmpty != false)
        #expect(stage.destination.openings == 1 && stage.destination.openingsTaken == 1)
        window.fadeWords(at: Self.size(at: 0.7))
        let held = try #require(stage.destination.opacities.last)
        #expect(held > 0 && held < 1)
        window.fadeWords(at: Self.size(at: 0.7))
        #expect(stage.destination.opacities.last == held, "held at one size, the words went on")
    }

    /// The opening's keys are the rule's own values, page end last.
    @Test func theOpeningsKeysAreTheRule() throws {
        let fade = ZoomWordsBlend.opening { ZoomWordsBlend.words(at: $0, over: .mark) }
        let values = try #require(fade.values as? [CGFloat])
        #expect(values.first == 0 && values.last == 1)
        #expect(zip(values, values.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(fade.duration == HeroTiming.duration)
    }

    // MARK: - The grab

    /// A pull given up: the words stay whole all along, and the transition is
    /// cancelled with the page at its place.
    @Test func aCancelledPullGivesThePageBackWhole() async throws {
        let rig = Self.grabRig()
        defer { rig.takeDown() }
        rig.driver.beginGrab()
        let page = try #require(rig.driver.debugPageFrame)
        rig.driver.updateDrag(translation: CGPoint(x: 120, y: 0), in: rig.feed.view)
        #expect(rig.feed.lastState?.isSettling == false)
        rig.driver.releaseGrab(translation: CGPoint(x: 120, y: 0), velocity: .zero, ended: true, in: rig.feed.view)
        // Told at the release where it goes back to; the teardown's empty state
        // comes after.
        let last = try #require(rig.feed.lastState)
        #expect(last.progress == 0 && last.isSettling)
        #expect(abs(last.card.midX - page.midX) < 0.5 && abs(last.card.midY - page.midY) < 0.5, "\(last.card)")
        #expect(abs(last.card.width - page.width) < 0.5 && abs(last.card.height - page.height) < 0.5, "\(last.card)")
        #expect(await TestSupport.settle { rig.context.completed != nil })
        #expect(rig.context.completed == false)
        #expect(rig.feed.wordsOpacities.allSatisfy { $0 == 1 }, "\(rig.feed.wordsOpacities)")
    }

    /// Caught on its way back to the page: held where it is, words whole.
    @Test func aPullCaughtMidAirIsHeld() async throws {
        let rig = Self.grabRig()
        defer { rig.takeDown() }
        rig.driver.beginGrab()
        rig.driver.updateDrag(translation: CGPoint(x: 120, y: 0), in: rig.feed.view)
        rig.driver.releaseGrab(translation: CGPoint(x: 120, y: 0), velocity: .zero, ended: true, in: rig.feed.view)
        try #require(rig.driver.isCancelSettling)
        let page = try #require(rig.driver.debugPageFrame)
        let size = CGSize(width: page.width * 0.9, height: page.height * 0.9)
        rig.driver.catchSettlingCard(
            presentedCenter: CGPoint(x: page.midX + 30, y: page.midY), presentedSize: size, panTranslation: .zero
        )
        let state = try #require(rig.feed.lastState)
        #expect(!state.isSettling, "the page went on without the card")
        #expect(abs(state.card.width - size.width) < 0.5 && abs(state.card.midX - page.midX - 30) < 0.5)
        #expect(rig.feed.wordsOpacities.allSatisfy { $0 == 1 })
        rig.driver.releaseGrab(translation: .zero, velocity: .zero, ended: true, in: rig.feed.view)
        #expect(await TestSupport.settle { rig.context.completed != nil })
    }

    private static func grabRig() -> CatchRig {
        let rig = CatchRig()
        rig.source.zoomTakesPageOfWords = true
        rig.feed.wordsGround = ground
        return rig
    }
}

// MARK: - Stage doubles

private final class WordsSource: NSObject, ZoomTransitionSource {
    private let card: WordsCard
    let zoomTakesPageOfWords: Bool
    init(card: WordsCard, takesWords: Bool) {
        self.card = card
        zoomTakesPageOfWords = takesWords
    }
    func zoomHeroFrame(in container: UICoordinateSpace) -> CGRect { .zero }
    var zoomSourceIsOnScreen: Bool { true }
    func makeZoomFlightCard() -> any ZoomFlightCard { card }
    func setZoomSourceHidden(_ hidden: Bool) {}
}

private final class WordsPage: NSObject, ZoomTransitionDestination {
    private let ground: UIColor?
    var isLoaded = true
    private(set) var groundAsked = 0
    private(set) var states: [ZoomDismissState] = []
    private(set) var opacities: [CGFloat] = []
    private(set) var openings = 0
    private(set) var openingsTaken = 0
    init(ground: UIColor?) { self.ground = ground }

    func zoomTargetFrame(in container: UICoordinateSpace) -> CGRect { .zero }
    func zoomFlightChrome() -> UIView? { nil }
    func setZoomContentHidden(_ hidden: Bool) {}
    func zoomTransitionDidEnd() {}
    var isReadyForInteractiveDismissal: Bool { true }
    func setContentScrollEnabled(_ enabled: Bool) {}
    func setZoomDismissState(_ state: ZoomDismissState) { states.append(state) }
    func zoomWordsGround() -> UIColor? {
        groundAsked += 1
        return ground
    }
    func setZoomWordsOpacity(_ opacity: CGFloat) -> Bool {
        opacities.append(opacity)
        return isLoaded
    }
    func animateZoomWords(_ fade: CAKeyframeAnimation?) {
        if fade == nil { openingsTaken += 1 } else { openings += 1 }
    }
}

private final class WordsCard: UIView, ZoomFlightCard {
    let zoomRestingFace: ZoomRestingFace
    private(set) var blends: [CGFloat] = []
    private(set) var radius: CGFloat = 0
    init(face: ZoomRestingFace) {
        zoomRestingFace = face
        super.init(frame: .zero)
    }
    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    var zoomRestingCornerRadius: CGFloat { 22 }
    var zoomRestingChrome: UIView? { nil }
    func setZoomCornerRadius(_ radius: CGFloat) { self.radius = radius }
    func setZoomContentBlend(_ t: CGFloat) { blends.append(t) }
}
