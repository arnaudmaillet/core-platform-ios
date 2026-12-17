import Testing
import UIKit
@testable import CoreNavigation
@testable import Transitions

/// The hero's two roles in a real `ZoomFlight` (#2984): a window that moves,
/// around a live content that declares how its two ends differ.
///
/// - A picture's content (every card before #2984) gets its blend from every
///   pose exactly as before, and nothing else: media flies unchanged.
/// - Words get their parts' pose at every pose of the flight, at the window's
///   size, and are never resized by it (no layout pass during a flight).
/// - Inside an animation the pose is drawn as keyframes that keep the law:
///   never two runs of words above zero at once.
@MainActor
struct ZoomFlightContentRoleTests {
    private let tile = CGRect(x: 16, y: 300, width: 180, height: 120)
    private let page = CGRect(x: 0, y: 0, width: 402, height: 874)
    /// The size the words' owner laid them out at, for the page's column.
    private let wordsSize = CGSize(width: 370, height: 520)

    private func flight(_ content: ContentProbe, ground: UIColor = .systemTeal) -> ZoomFlight {
        ZoomFlight.build(
            source: ProbeSource(card: content), destination: ProbeDestination(ground: ground),
            sourceFrame: tile, pageFrame: page
        )
    }

    // MARK: - Roles

    /// The window carries the content; a filling card is its own window.
    @Test func theWindowCarriesTheContent() {
        let content = ContentProbe(relation: .sameLayout)
        let built = flight(content)
        #expect(built.card.zoomWindowContent === content)
        #expect(built.mediaCard === content)
        let filling: any ZoomFlightCard = ContentProbe(relation: .differentKind)
        #expect(filling.zoomWindowContent === filling)
    }

    /// Read ONCE, at staging, and never guessed again from a pose.
    @Test func theRelationIsReadOnceAtStaging() {
        let content = ContentProbe(relation: .differentLayout)
        let built = flight(content)
        built.poseAtSource()
        built.poseAsPage(cornerRadius: 50)
        built.poseFloating(scale: 0.8, cornerRadius: 40)
        built.poseInterpolated(0.5, from: CGSize(width: 320, height: 700), to: tile, startCornerRadius: 40)
        #expect(content.relationReads == 1)
        #expect(built.contentPoser.relation == .differentLayout)
    }

    // MARK: - A picture flies as before

    /// The media path: the blend at every pose, with the values the poses
    /// always gave it, and no parts' pose at all.
    @Test func aPictureGetsItsBlendAndNothingElse() {
        let content = ContentProbe(relation: .differentKind)
        let built = flight(content)
        built.poseAtSource()
        built.poseAsPage(cornerRadius: 50)
        built.poseFloating(scale: 0.8, cornerRadius: 40)
        built.poseInterpolated(0.25, from: CGSize(width: 320, height: 700), to: tile, startCornerRadius: 40)
        #expect(content.blends == [1, 0, 0, 0.25])
        #expect(content.poses.isEmpty, "a picture's content was posed as words")
    }

    // MARK: - Words

    /// Every pose of the flight poses the words, at the window's own size —
    /// the tile, the page, the held card, the grab's interpolation.
    @Test func wordsArePosedAtEveryPoseAtTheWindowsSize() {
        let content = ContentProbe(relation: .sameLayout)
        let built = flight(content)
        built.poseAtSource()
        #expect(content.poses.last?.tileShare == 1)
        #expect(content.poses.last?.windowSize == tile.size)
        built.poseAsPage(cornerRadius: 50)
        #expect(content.poses.last?.tileShare == 0)
        #expect(content.poses.last?.windowSize == page.size)
        built.poseFloating(scale: 0.5, cornerRadius: 40)
        #expect(content.poses.last?.tileShare == 0, "a held card is still the page")
        #expect(content.poses.last?.windowSize == CGSize(width: 201, height: 437))
        built.poseInterpolated(0.5, from: page.size, to: tile, startCornerRadius: 40)
        #expect(content.poses.last?.tileShare == 0.5)
        #expect(content.poses.last?.windowSize == CGSize(width: 291, height: 497))
        #expect(content.blends == [1, 0, 0, 0.5], "the blend is the progress channel of every content")
    }

    /// No layout pass places words during a flight: the flight never writes
    /// the size their owner laid them out at, at staging or at any pose.
    @Test func theFlightNeverResizesWordsItDoesNotPlace() {
        let content = ContentProbe(relation: .differentLayout)
        content.frame = CGRect(origin: .zero, size: wordsSize)
        let built = flight(content)
        built.poseAtSource()
        built.poseAsPage(cornerRadius: 50)
        built.poseFloating(scale: 0.7, cornerRadius: 40)
        built.poseInterpolated(0.6, from: page.size, to: tile, startCornerRadius: 40)
        #expect(content.bounds.size == wordsSize)
        #expect(built.card.bounds.size != wordsSize, "the window is what moves")
    }

    /// Inside an animation (the present, a tap-back, a released grab) the
    /// pose is drawn as keyframes along the law's own curve, never as one
    /// sweep of two alphas — which would be a cross-fade of two texts.
    @Test func anAnimatedPoseIsDrawnAsKeyframesThatKeepTheLaw() {
        for relation in [ZoomContentRelation.sameLayout, .differentLayout] {
            let content = ContentProbe(relation: relation)
            let built = flight(content)
            built.poseAtSource()
            let before = content.poses.count
            UIView.animate(withDuration: 0.42) { built.poseAsPage(cornerRadius: 50) }
            let keyframes = Array(content.poses.dropFirst(before))
            #expect(keyframes.count > 1, "\(relation): one sweep instead of keyframes")
            var previous = content.poses[before - 1]
            for pose in keyframes {
                #expect(!pose.drawsBothEnds)
                #expect(!((previous.tileEnd > 0 && pose.pageEnd > 0) || (previous.pageEnd > 0 && pose.tileEnd > 0)))
                previous = pose
            }
            #expect(previous.tileShare == 0 && previous.windowSize == page.size)
        }
    }

    /// The window stands on the page's own ground, so a content not drawn
    /// yet, or between two runs of words, shows the page — never black.
    @Test func aWindowWearsThePagesGround() {
        let built = flight(ContentProbe(relation: .differentLayout), ground: .systemOrange)
        #expect(built.card.backgroundColor == .systemOrange)
        #expect(ZoomPageFraming.Backdrop.black.groundColor == .black)
    }
}

// MARK: - Stage doubles

private final class ProbeSource: NSObject, ZoomTransitionSource {
    private let card: ContentProbe
    init(card: ContentProbe) { self.card = card }
    func zoomHeroFrame(in container: UICoordinateSpace) -> CGRect { .zero }
    var zoomSourceIsOnScreen: Bool { true }
    func makeZoomFlightCard() -> any ZoomFlightCard { card }
    func setZoomSourceHidden(_ hidden: Bool) {}
}

/// A page that frames its content in a window on its own ground.
private final class ProbeDestination: NSObject, ZoomTransitionDestination {
    private let ground: UIColor
    init(ground: UIColor) { self.ground = ground }
    func zoomTargetFrame(in container: UICoordinateSpace) -> CGRect { .zero }
    func zoomFlightChrome() -> UIView? { nil }
    func setZoomContentHidden(_ hidden: Bool) {}
    func zoomTransitionDidEnd() {}
    var isReadyForInteractiveDismissal: Bool { true }
    func setContentScrollEnabled(_ enabled: Bool) {}
    func zoomPageFraming(sourcePicture: UIImage?) -> ZoomPageFraming? {
        ZoomPageFraming(mediaAspect: CGSize(width: 4, height: 5), backdrop: .ground(ground))
    }
}

/// A content that records what the flight asks of it.
private final class ContentProbe: UIView, ZoomFlightCard {
    private let relation: ZoomContentRelation
    private(set) var relationReads = 0
    private(set) var blends: [CGFloat] = []
    private(set) var poses: [ZoomContentPose] = []

    init(relation: ZoomContentRelation) {
        self.relation = relation
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    var zoomRestingCornerRadius: CGFloat { 12 }
    var zoomRestingChrome: UIView? { nil }
    func setZoomCornerRadius(_ radius: CGFloat) {}

    var zoomContentRelation: ZoomContentRelation { relationReads += 1; return relation }
    func setZoomContentBlend(_ t: CGFloat) { blends.append(t) }
    func applyZoomContentPose(_ pose: ZoomContentPose) { poses.append(pose) }
}
