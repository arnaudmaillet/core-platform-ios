import CoreGraphics
import DesignSystem
import Foundation
import Testing
import UIKit
@testable import Maps

/// The map teaches by playing it (#2940): once ever, after 4 s without a
/// touch and never after a step of the viewer's own, a ghost thumb slides on
/// the focused face and the faces scrub under it through the finger's own
/// path, to just short of the reach — no tick, never a step — then rewind;
/// any touch stops it at once; Reduce Motion says it in a caption, VoiceOver
/// gets nothing new; the edge zoom's hint waits for the third pinch.
@MainActor
struct MapGhostTeachingTests {
    // MARK: The lesson

    /// Owed, the ghost is due 4 s after the map shows, and only then; once
    /// it has played, never again.
    @Test func theGhostComesOnceAfterFourIdleSeconds() {
        var lesson = MapGhostLesson(owed: true)
        lesson.shown(at: 10)
        #expect(!lesson.isDue(at: 13.9))
        #expect(lesson.isDue(at: 14))
        lesson.start()
        #expect(lesson.phase == .playing && lesson.dueAt == nil)
        lesson.finished()
        lesson.touchUp(at: 20)
        lesson.shown(at: 30)
        #expect(lesson.phase == .over && lesson.dueAt == nil && !lesson.isDue(at: 99))
        // Not owed (shown at an earlier launch, or stepped): never due.
        var shown = MapGhostLesson(owed: false)
        shown.shown(at: 0)
        #expect(!shown.isDue(at: 60))
    }

    /// A finger down holds the clock; its lift starts the 4 s again.
    @Test func aTouchHoldsTheIdleClockTillItLifts() {
        var lesson = MapGhostLesson(owed: true)
        lesson.shown(at: 0)
        let stoppedNothing = lesson.touchDown()
        #expect(!stoppedNothing, "nothing played: nothing stopped")
        #expect(lesson.dueAt == nil && !lesson.isDue(at: 30), "a finger held down is not idle")
        lesson.touchUp(at: 3)
        #expect(lesson.dueAt == 7)
        #expect(!lesson.isDue(at: 6.9) && lesson.isDue(at: 7))
    }

    /// A step before the idle seconds are up: no ghost, ever.
    @Test func aStepBeforeTheGhostMeansNoGhostEver() {
        var lesson = MapGhostLesson(owed: true)
        lesson.shown(at: 0)
        let stoppedByStep = lesson.stepped()
        #expect(!stoppedByStep)
        lesson.touchUp(at: 5)
        #expect(lesson.phase == .over && !lesson.isDue(at: 60))
        let (marks, done) = Self.marks()
        defer { done() }
        #expect(marks.ghostOwed)
        marks.stepped()
        #expect(!marks.ghostOwed, "the next launch owes no ghost either")
        #expect(MapGhostLesson(owed: marks.ghostOwed).phase == .over)
    }

    /// Any touch stops a ghost playing at once, as does leaving the map; a
    /// ghost stopped is over.
    @Test func anyTouchStopsAPlayingGhostAtOnce() {
        var lesson = MapGhostLesson(owed: true)
        lesson.shown(at: 0)
        lesson.start()
        let stopped = lesson.touchDown()
        #expect(stopped)
        #expect(lesson.phase == .over)
        lesson.touchUp(at: 2)
        #expect(lesson.dueAt == nil)
        var left = MapGhostLesson(owed: true)
        left.start()
        let stoppedByLeaving = left.hidden()
        #expect(stoppedByLeaving && left.phase == .over)
    }

    /// Shown once ever across launches; the debug reset owes it again, with
    /// the edge zoom's hint and its pinches.
    @Test func theMarksHoldAcrossLaunchesAndTheResetForgetsThem() {
        let (marks, done) = Self.marks()
        defer { done() }
        marks.ghostShown()
        #expect(!MapTeachingMarks(defaults: marks.defaults).ghostOwed)
        marks.defaults.set(true, forKey: MapEdgeZoomHint.key)
        marks.defaults.set(2, forKey: MapEdgeZoomHint.pinchesKey)
        marks.reset()
        #expect(marks.ghostOwed)
        #expect(!marks.defaults.bool(forKey: MapEdgeZoomHint.key))
        #expect(marks.defaults.integer(forKey: MapEdgeZoomHint.pinchesKey) == 0)
    }

    // MARK: The edge zoom's hint

    /// The hint comes at the viewer's third pinch that zoomed, not before,
    /// and never again; two fingers that only panned are not counted.
    @Test func theEdgeZoomHintComesAfterTheThirdPinch() {
        let (marks, done) = Self.marks()
        defer { done() }
        let defaults = marks.defaults
        #expect(!MapEdgeZoomHint.pinched(zoomChange: 0.1, defaults: defaults), "a pan, not a zoom")
        #expect(!MapEdgeZoomHint.pinched(zoomChange: 1.2, defaults: defaults))
        #expect(!MapEdgeZoomHint.pinched(zoomChange: -0.8, defaults: defaults))
        #expect(!MapEdgeZoomHint.pinched(zoomChange: -0.2, defaults: defaults), "too small to count")
        #expect(MapEdgeZoomHint.pinched(zoomChange: 0.5, defaults: defaults), "the third pinch")
        #expect(!MapEdgeZoomHint.pinched(zoomChange: 2, defaults: defaults), "once ever")
        #expect(!MapEdgeZoomHint.takeTurn(defaults: defaults))
    }

    // MARK: The ghost's slide

    /// The ghost's slide never reaches the reach — no tick, and a release
    /// anywhere along it would not step — yet goes far enough to be seen.
    @Test func theGhostsScrubNeverReachesTheThreshold() {
        var arming = MapScrubArming()
        var furthest = 0.0
        for frame in 0...Int(MapGhostPath.duration * 240) + 24 {
            let time = Double(frame) / 240
            let distance = MapGhostPath.distance(at: time)
            let progress = MapStepScrub.progress(distance: distance)
            #expect(progress < 1, "at \(time) s the ghost reached the reach")
            #expect(MapStepScrub.shownProgress(distance: distance) < 1)
            #expect(!MapStepScrub.commits(distance: distance, speed: 0), "at \(time) s a lift would step")
            let ticks = arming.update(progress)
            #expect(!ticks, "at \(time) s it would tick")
            furthest = max(furthest, progress)
        }
        #expect(furthest > 0.8, "the faces scrub well along: \(furthest)")
        #expect(MapGhostPath.distance(at: 0) == 0 && MapGhostPath.stage(at: MapGhostPath.duration) == .done)
    }

    /// Reduce Motion: the caption instead of the thumb; VoiceOver: nothing
    /// new; else the thumb.
    @Test func reduceMotionChoosesTheCaption() {
        #expect(MapGhostForm.choose(reducesMotion: false, voiceOver: false) == .thumb)
        #expect(MapGhostForm.choose(reducesMotion: true, voiceOver: false) == .caption)
        #expect(MapGhostForm.choose(reducesMotion: true, voiceOver: true) == nil)
        #expect(MapGhostForm.choose(reducesMotion: false, voiceOver: true) == nil)
        #expect(MapGhostForm.words == "Slide to the next post" && MapGhostForm.captionShowing == 3)
    }

    /// The thumb slides the way a real finger would to step onto the
    /// nearest face: away from it, the step going against the finger.
    @Test func theGhostSlidesAsAFingerStepsOntoTheNearestFace() throws {
        let heard = Self.candidate("heard", 200, 300)
        let near = Self.candidate("near", 290, 300)
        let far = Self.candidate("far", 200, 600)
        let route = try #require(MapGhostRoute.toward(nearestTo: heard, among: [heard, far, near]))
        #expect(route.neighbour == "near" && route.origin == heard.centre)
        #expect(route.way == CGVector(dx: -1, dy: 0), "the finger goes left")
        let step = MapSwipeClassifier.stepDirection(forTranslation: route.translation(50))
        #expect(step.dx > 0 && step.dy == 0, "so the step goes right, onto the nearest face")
        #expect(MapGhostRoute.toward(nearestTo: heard, among: [heard]) == nil, "alone: nothing to show")
    }

    // MARK: The finger's own scrub

    /// The ghost drives the navigator's scrub, the one a finger drives: the
    /// neighbour grows, silently; its lift rewinds the faces and never
    /// steps.
    @Test func theGhostScrubsThroughTheFingersPathSilentlyAndNeverSteps() throws {
        let host = NavHost()
        host.candidates = [Self.candidate("heard", 200, 300), Self.candidate("near", 290, 300),
                           Self.candidate("far", 200, 600)]
        host.snappedDefaultFocus = "heard"
        let nav = MapSnappedNavigator(host: host)
        var haptics: [Haptic] = []
        nav.playHaptic = { haptics.append($0) }
        nav.after = { _, _ in }
        for distance in stride(from: CGFloat(0), through: MapGhostPath.peak, by: 6) {
            nav.ghostScrub(translation: CGVector(dx: -distance, dy: 0))
        }
        let shown = try #require(host.scrubs.last ?? nil)
        #expect(shown.target.id == "near" && shown.onScreen && shown.progress < 1 && shown.progress > 0.8)
        nav.ghostLifted()
        #expect(host.ghostEnds == 1 && host.ends.isEmpty, "rewound, and not measured as the viewer's")
        #expect(haptics.isEmpty, "a ghost ticks nothing")
        #expect(nav.focusedID == "heard" && host.glides.isEmpty, "a ghost never steps")
        #expect(nav.scrubTarget == nil)
    }

    // MARK: The teacher

    /// Four idle seconds after the map shows, the thumb slides the scrub to
    /// short of the reach, lifts once, and is shown for good.
    @Test func theTeacherPlaysTheThumbOnceAfterTheIdleSeconds() throws {
        let scene = TeacherScene()
        defer { scene.done() }
        scene.teacher.appeared()
        scene.runDue(upTo: 3.9)
        #expect(scene.host.scrubs.isEmpty)
        scene.runDue(upTo: 4)
        #expect(scene.teacher.lesson.phase == .playing)
        #expect(!MapTeachingMarks(defaults: scene.defaults).ghostOwed, "shown once, ever")
        for frame in 0...Int(MapGhostPath.duration * 60) + 2 {
            scene.teacher.frame(at: Double(frame) / 60)
        }
        let furthest = try #require(scene.host.scrubs.map { hypot($0.dx, $0.dy) }.max())
        #expect(abs(furthest - MapGhostPath.peak) < 0.01 && furthest < MapStepScrub.reach)
        #expect(scene.host.scrubs.allSatisfy { $0.dx > 0 && $0.dy == 0 }, "away from the neighbour on the left")
        #expect(scene.host.lifts == 1)
        #expect(scene.teacher.lesson.phase == .over)
        scene.teacher.touchUp()
        scene.runDue(upTo: 60)
        #expect(scene.host.lifts == 1, "once ever")
    }

    /// A touch while the thumb slides stops it at once: the faces rewind,
    /// and it does not come back.
    @Test func aTouchStopsTheThumbAtOnce() {
        let scene = TeacherScene()
        defer { scene.done() }
        scene.teacher.appeared()
        scene.runDue(upTo: 4)
        scene.teacher.frame(at: 0.8)
        #expect(scene.host.scrubs.count == 1 && scene.host.lifts == 0)
        scene.teacher.touchDown()
        #expect(scene.host.lifts == 1, "rewound at the touch")
        scene.teacher.frame(at: 1.0)
        #expect(scene.host.scrubs.count == 1, "nothing slides after the touch")
        scene.teacher.touchUp()
        scene.runDue(upTo: 60)
        #expect(scene.teacher.lesson.phase == .over && scene.host.lifts == 1)
    }

    /// A step before the idle seconds: no ghost, now or at a later launch.
    @Test func aStepFirstMeansTheTeacherNeverPlays() {
        let scene = TeacherScene()
        defer { scene.done() }
        scene.teacher.appeared()
        scene.runDue(upTo: 2)
        scene.teacher.stepped()
        scene.runDue(upTo: 60)
        #expect(scene.teacher.lesson.phase == .over && scene.host.scrubs.isEmpty)
        #expect(MapGhostTeacher(defaults: scene.defaults).lesson.phase == .over)
    }

    /// Reduce Motion: the caption for 3 s, no thumb, no scrub.
    @Test func reduceMotionShowsTheCaptionAndNoThumb() {
        let scene = TeacherScene()
        defer { scene.done() }
        var captions: [String] = []
        scene.teacher.form = { MapGhostForm.choose(reducesMotion: true, voiceOver: false) }
        scene.teacher.showCaption = { words, showing in captions.append("\(words) \(showing)") }
        scene.teacher.appeared()
        scene.runDue(upTo: 4)
        scene.teacher.frame(at: 1)
        #expect(captions == ["Slide to the next post 3.0"])
        #expect(scene.host.scrubs.isEmpty && scene.stage.subviews.isEmpty)
        scene.runDue(upTo: 7)
        #expect(scene.teacher.lesson.phase == .over)
    }

    // MARK: Fakes

    private static func candidate(_ id: String, _ x: CGFloat, _ y: CGFloat) -> MapSnappedPick.Candidate {
        MapSnappedPick.Candidate(id: id, centre: CGPoint(x: x, y: y))
    }

    private static func marks() -> (MapTeachingMarks, () -> Void) {
        let suite = "MapGhostTeachingTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        return (MapTeachingMarks(defaults: defaults), { defaults.removePersistentDomain(forName: suite) })
    }

    /// A teacher on a hand-wound clock: its delays collected, run in order
    /// as the time passes.
    @MainActor
    private final class TeacherScene {
        let host = GhostHost()
        let teacher: MapGhostTeacher
        let defaults: UserDefaults
        var stage: UIView { host.ghostStage }
        private let suite = "MapGhostTeacherTests-\(UUID().uuidString)"
        private var time: TimeInterval = 0
        private var due: [(at: TimeInterval, body: @MainActor () -> Void)] = []

        init() {
            defaults = UserDefaults(suiteName: suite) ?? .standard
            teacher = MapGhostTeacher(defaults: defaults)
            teacher.host = host
            teacher.drivesItself = false
            teacher.mayShow = { true }
            teacher.form = { .thumb }
            teacher.now = { [weak self] in self?.time ?? 0 }
            teacher.after = { [weak self] delay, body in
                guard let self else { return }
                due.append((time + delay, body))
            }
        }

        /// The clock runs to `end`, each delay run when its time comes.
        func runDue(upTo end: TimeInterval) {
            while let next = due.enumerated().filter({ $0.element.at <= end })
                .min(by: { $0.element.at < $1.element.at }) {
                due.remove(at: next.offset)
                time = max(time, next.element.at)
                next.element.body()
            }
            time = max(time, end)
        }

        func done() {
            defaults.removePersistentDomain(forName: suite)
        }
    }

    @MainActor
    private final class GhostHost: MapGhostHost {
        let ghostStage = UIView(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        private(set) var scrubs: [CGVector] = []
        private(set) var lifts = 0

        func ghostRoute() -> MapGhostRoute? {
            MapGhostRoute.toward(
                nearestTo: MapSnappedPick.Candidate(id: "heard", centre: CGPoint(x: 200, y: 300)),
                among: [MapSnappedPick.Candidate(id: "near", centre: CGPoint(x: 120, y: 300))]
            )
        }

        func ghostScrub(translation: CGVector) { scrubs.append(translation) }
        func ghostLift() { lifts += 1 }
    }

    private final class NavHost: MapSnappedNavHost {
        var candidates: [MapSnappedPick.Candidate] = []
        var snappedViewSide: CGFloat = 800
        var snappedFocusSpot = CGPoint(x: 200, y: 300)
        var snappedDefaultFocus: String?
        var snappedZoom = 14.0
        private(set) var glides: [String] = []
        private(set) var scrubs: [MapSnappedScrub?] = []
        private(set) var ends: [Bool] = []
        private(set) var ghostEnds = 0
        func snappedCandidates() -> [MapSnappedPick.Candidate] { candidates }
        func snappedOffscreenCandidates() -> [MapSnappedPick.Candidate] { [] }
        func snappedChanged() {}
        func snappedGlide(to target: MapSnappedPick.Candidate) { glides.append(target.id) }
        func snappedReachField(_ direction: CGVector) -> MapSnappedReach.Field? { nil }
        func snappedFetch(_ viewport: MapViewport, done: @escaping @MainActor ([MapSnappedReach.Post]) -> Void) {
            done([])
        }
        func snappedIsOnScreen(_ post: MapSnappedReach.Post) -> Bool { false }
        func snappedFaceID(of post: MapSnappedReach.Post) -> String? { nil }
        func snappedScreenPoint(of post: MapSnappedReach.Post) -> CGPoint? { nil }
        func snappedRebound(_ direction: CGVector) {}
        func snappedPanBegan() {}
        func snappedPan(by delta: CGVector) {}
        func snappedPanEnded(velocity: CGVector) {}
        func snappedScrub(_ scrub: MapSnappedScrub?) { scrubs.append(scrub) }
        func snappedScrubEnded(commits: Bool) { ends.append(commits) }
        func snappedGhostScrubEnded() { ghostEnds += 1 }
    }
}
