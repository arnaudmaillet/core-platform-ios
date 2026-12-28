import Testing
import Transitions
import TransitionsTestKit
import UIKit

/// The conformance kit on a stub adopter (#3016): the one that keeps every
/// rule passes, and one that breaks each rule in turn fails it. A kit no bad
/// adopter can fail proves nothing about the real ones (Feed, Maps, Chat).
@MainActor
struct HeroConformanceTests {
    /// The core itself breaks three of the rules today: the kit reproduces
    /// each, and names it (`HeroKnownGap`). The fix of one changes this list.
    @Test func anAdopterThatKeepsEveryRulePasses() async {
        let report = await HeroConformance.check(StubAdopter.fixture(breaking: nil))
        #expect(report.violations.isEmpty, "\(report.violations)")
        #expect(report.skipped.isEmpty)
        #expect(report.knownGaps == [.stallOnPresent, .stallOnTapBack, .landingBeforeTheGate])
    }

    @Test(arguments: HeroRule.allCases)
    func anAdopterThatBreaksARuleFailsIt(rule: HeroRule) async {
        let report = await HeroConformance.check(rule, of: StubAdopter.fixture(breaking: rule))
        #expect(report.violations.contains { $0.rule == rule }, "the kit passed a breach of \(rule.rawValue)")
    }

    /// A still with nothing to wait for: the rules about live media and the
    /// hold are skipped and said so, and the others hold.
    @Test func aStillOnlyAdopterSaysWhatItSkips() async {
        let report = await HeroConformance.check(StubAdopter.still)
        #expect(report.violations.isEmpty, "\(report.violations)")
        #expect(report.knownGaps.isEmpty)
        #expect(report.skipped == [
            .aStallBringsTheCoverBack, .landingWaitsForThePicture, .landingOutlivesTheSession,
            .nothingFadesAfterTheCard
        ])
    }
}

// MARK: - The stub

@MainActor
private enum StubAdopter {
    static let picture = UIColor(red: 1, green: 0.5, blue: 0, alpha: 1)

    static func fixture(breaking flaw: HeroRule?) -> HeroAdopterFixture {
        HeroAdopterFixture(
            name: flaw.map { "stub breaking \($0.rawValue)" } ?? "stub",
            picture: picture,
            makeSurface: {
                let surface = StubSurface()
                return HeroTestSurface(view: surface) { surface.isDrawn = $0 }
            },
            opensLive: true,
            landingWaits: true,
            landingView: { $0.presenter.view.subviews.first { $0 is StubLandingView } }
        ) { stage in
            StubSource(stage: stage, flaw: flaw)
        }
    }

    static let still = HeroAdopterFixture(name: "still stub", picture: picture, landingWaits: false) { stage in
        StubStillSource(place: stage.place)
    }
}

/// A live surface that says whether it has drawn.
private final class StubSurface: UIView {
    var isDrawn = false
}

/// Where the source draws its own picture once the card has landed.
private final class StubLandingView: UIView {}

/// What the landing's picture is read from, as a source reads its list.
private final class StubLanding {
    var isShown: () -> Bool = { false }
}

private final class StubStillSource: ZoomTransitionSource {
    private let place: CGRect
    init(place: CGRect) { self.place = place }
    func zoomHeroFrame(in container: UICoordinateSpace) -> CGRect { place }
    var zoomSourceIsOnScreen: Bool { true }
    func makeZoomFlightCard() -> any ZoomFlightCard { StubCard(flaw: nil) }
    func setZoomSourceHidden(_ hidden: Bool) {}
}

private final class StubSource: ZoomTransitionSource {
    private let place: CGRect
    private let flaw: HeroRule?
    private weak var stage: HeroStage?
    private var ownLanding: StubLanding?
    private weak var landing: StubLanding?
    private var isClosing = false

    init(stage: HeroStage, flaw: HeroRule?) {
        place = stage.place
        self.flaw = flaw
        self.stage = stage
        let landing = StubLanding()
        landing.isShown = { [weak stage] in stage?.landingIsShown ?? false }
        self.landing = landing
        // The flaw: only the open session keeps what the landing reads.
        if flaw == .landingOutlivesTheSession { stage.ownedBySession = [landing] } else { ownLanding = landing }

        let view = StubLandingView(frame: place)
        view.backgroundColor = StubAdopter.picture
        view.alpha = 0
        stage.presenter.view.addSubview(view)
        stage.onLandingShown = { [weak view] shown in
            guard flaw == .nothingFadesAfterTheCard else {
                view?.alpha = shown ? 1 : 0
                return
            }
            UIView.animate(withDuration: 30) { view?.alpha = shown ? 1 : 0 }
        }
    }

    func zoomHeroFrame(in container: UICoordinateSpace) -> CGRect { place }
    var zoomSourceIsOnScreen: Bool { true }
    func setZoomSourceHidden(_ hidden: Bool) {}
    func zoomSourceWillStageDismissal() { isClosing = true }

    func makeZoomFlightCard() -> any ZoomFlightCard {
        let card = StubCard(flaw: flaw)
        if !isClosing, let surface = stage?.departingSurface { card.adoptZoomLiveMediaView(surface) }
        return card
    }

    var zoomLandingMediaIsReady: Bool {
        if flaw == .landingWaitsForThePicture { return true }
        // Gone with the session, there is nothing left to wait for.
        return landing?.isShown() ?? true
    }
}

/// A card with a cover, clear under a surface that has a frame while something
/// shows the post beneath it: `PostGridFlightCard`'s contract, in small.
private final class StubCard: UIView, ZoomFlightCard {
    private let flaw: HeroRule?
    private let cover = UIView()
    private var surface: StubSurface?
    private var isInWindow = false, sourceShowsUnder = false, hasStalled = false

    init(flaw: HeroRule?) {
        self.flaw = flaw
        super.init(frame: .zero)
        cover.backgroundColor = StubAdopter.picture
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(cover)
        applyGround()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func applyGround() {
        let isClear = surface != nil && !hasStalled && (!isInWindow || sourceShowsUnder)
        cover.isHidden = isClear
        backgroundColor = isClear ? .clear : .black
        // The flaw: a black ground under the fresh surface, source or not.
        if flaw == .takeOffShowsThePicture, isClear { backgroundColor = .black }
    }

    var zoomRestingCornerRadius: CGFloat { 12 }
    var zoomRestingChrome: UIView? { nil }
    func setZoomCornerRadius(_ radius: CGFloat) {}
    var zoomLiveMediaSurface: UIView? { surface }
    var zoomLiveMediaIsDrawing: Bool { surface?.isDrawn ?? true }

    func adoptZoomLiveMediaView(_ view: UIView) {
        guard let view = view as? StubSurface else { return }
        surface = view
        view.frame = bounds
        addSubview(view)
        applyGround()
    }

    func zoomCardDidEnterPageWindow() {
        isInWindow = true
        applyGround()
    }

    func zoomSourceShowsUnderCard(_ shows: Bool) {
        // The flaw: the ground never comes back once the source has gone.
        if flaw == .everyPresentSettlesTheGate, !shows { return }
        sourceShowsUnder = shows
        applyGround()
    }

    func zoomLiveMediaDidStall() {
        // The flaw: deaf to the stall.
        if flaw == .aStallBringsTheCoverBack { return }
        hasStalled = true
        applyGround()
    }
}
