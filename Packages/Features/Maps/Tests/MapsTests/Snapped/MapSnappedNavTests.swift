import CoreGraphics
import DesignSystem
import Foundation
import Testing
@testable import Maps

/// Snapped navigation between posts (#2803): the classifier, the pick, the
/// mode's clock, the three's order, and the navigator's haptics and dwell.
@MainActor
struct MapSnappedNavTests {
    private let tuning = MapSnappedNavTuning.standard

    // MARK: - The classifier

    /// A one-finger swipe is a step when quick or long enough; a touch that
    /// barely moved is nothing. No time window (#2803: no delay).
    @Test func aStepIsQuickOrLong() {
        #expect(MapSwipeClassifier.isStep(distance: 10, speed: 250), "a quick flick is a step")
        #expect(MapSwipeClassifier.isStep(distance: 40, speed: 20), "a long slow swipe is a step")
        #expect(!MapSwipeClassifier.isStep(distance: 39, speed: 249), "a touch that barely moved stepped")
    }

    /// The content follows the finger: a swipe up focuses the post below.
    @Test func aSwipeUpStepsDown() {
        let direction = MapSwipeClassifier.stepDirection(forTranslation: CGVector(dx: 0, dy: -60))
        #expect(direction.dy > 0 && direction.dx == 0)
    }

    // MARK: - The pick

    private func candidate(_ id: String, _ x: CGFloat, _ y: CGFloat) -> MapSnappedPick.Candidate {
        .init(id: id, centre: CGPoint(x: x, y: y))
    }

    /// Within the 40° cone, the nearest and best aligned wins; the focused
    /// post is never picked.
    @Test func theNearestAlignedPostInTheConeWins() {
        let origin = CGPoint(x: 100, y: 100)
        let posts = [
            candidate("here", 100, 100), candidate("near", 100, 180), candidate("far", 100, 400),
            candidate("aside", 180, 160), candidate("behind", 100, 20),
        ]
        let next = MapSnappedPick.next(
            from: origin, direction: CGVector(dx: 0, dy: 1), among: posts, excluding: "here", seen: []
        )
        #expect(next == "near")
    }

    /// A post at 55° is outside the 40° cone but inside the 70° one: picked
    /// only when the first cone is empty.
    @Test func theWiderConeOnlyWhenTheFirstIsEmpty() {
        let origin = CGPoint.zero
        let at55 = candidate("at55", 100 * sin(55 * .pi / 180), 100 * cos(55 * .pi / 180))
        let at30Far = candidate("at30", 400 * sin(30 * .pi / 180), 400 * cos(30 * .pi / 180))
        let down = CGVector(dx: 0, dy: 1)
        #expect(MapSnappedPick.next(from: origin, direction: down, among: [at55, at30Far], excluding: nil, seen: [])
                == "at30", "the first cone's post lost to a nearer one outside it")
        #expect(MapSnappedPick.next(from: origin, direction: down, among: [at55], excluding: nil, seen: []) == "at55")
        let at80 = candidate("at80", 100 * sin(80 * .pi / 180), 100 * cos(80 * .pi / 180))
        #expect(MapSnappedPick.next(from: origin, direction: down, among: [at80], excluding: nil, seen: []) == nil,
                "a post outside every cone was picked")
    }

    /// A post already seen weighs 1.8×: an unseen one a little farther wins.
    @Test func aSeenPostWeighsMore() {
        let posts = [candidate("seen", 0, 100), candidate("fresh", 0, 160)]
        let down = CGVector(dx: 0, dy: 1)
        #expect(MapSnappedPick.next(from: .zero, direction: down, among: posts, excluding: nil, seen: []) == "seen")
        #expect(MapSnappedPick.next(from: .zero, direction: down, among: posts, excluding: nil, seen: ["seen"])
                == "fresh")
    }

    /// The score: `distance × (1 + 2 × angle)`.
    @Test func theScoreWeighsTheAngle() {
        // 100 pt straight below vs 80 pt at 30°: 100 × 1 < 80 × (1 + 2 × 0.524).
        let aligned = candidate("aligned", 0, 100)
        let skew = candidate("skew", 80 * sin(30 * .pi / 180), 80 * cos(30 * .pi / 180))
        #expect(MapSnappedPick.next(
            from: .zero, direction: CGVector(dx: 0, dy: 1), among: [skew, aligned], excluding: nil, seen: []
        ) == "aligned")
    }

    // MARK: - The mode's clock

    /// Free while the map moves and within the chain window; a fresh pan
    /// well after is classified anew; snapped comes back after the rest delay.
    @Test func freeStaysFreeThenSnapsBackAtRest() {
        var mode = MapSnappedNavMode()
        mode.panBegan(at: 0, mapMoving: false)
        mode.becameFree()
        mode.freeReleased(at: 1, speed: 900)
        mode.mapMoved()
        mode.panBegan(at: 1.5, mapMoving: true)
        #expect(mode.isFree, "a touch during the glide made a step")
        mode.freeReleased(at: 1.6, speed: 900)
        mode.panBegan(at: 2.4, mapMoving: false)
        #expect(mode.isFree, "a touch within the chain window made a step")
        mode.freeReleased(at: 2.5, speed: 900)
        mode.mapRested(at: 3)
        #expect(!mode.snapsBack(at: 3.9))
        #expect(mode.snapsBack(at: 4.0))
        mode.snappedBack()
        #expect(!mode.isFree)
    }

    /// A finger still at its release snaps back sooner.
    @Test func aStillReleaseSnapsBackSooner() {
        var mode = MapSnappedNavMode()
        mode.becameFree()
        mode.freeReleased(at: 0, speed: 10)
        mode.mapRested(at: 0.1)
        #expect(mode.snapsBack(at: 0.6))
    }

    /// A pan well after the last free release is a fresh gesture.
    @Test func aLatePanIsClassifiedAnew() {
        var mode = MapSnappedNavMode()
        mode.becameFree()
        mode.freeReleased(at: 0, speed: 900)
        mode.panBegan(at: 1.5, mapMoving: false)
        #expect(!mode.isFree)
    }

    // MARK: - The camera

    /// A post landing in the comfort zone moves only the halo; one outside
    /// is re-centred on the focus spot.
    @Test func theMapMovesOnlyForAFarPost() {
        let free = CGRect(x: 0, y: 100, width: 400, height: 600)
        let centre = CGPoint(x: 200, y: 400), spot = CGPoint(x: 200, y: 352)
        #expect(MapSnappedCamera.centre(
            target: CGPoint(x: 220, y: 480), spot: spot, free: free, viewCentre: centre
        ) == nil, "the map moved for a post in the comfort zone")
        #expect(MapSnappedCamera.centre(
            target: CGPoint(x: 220, y: 600), spot: spot, free: free, viewCentre: centre
        ) == CGPoint(x: 220, y: 648))
    }

    // MARK: - The three's order

    @Test func theFocusLeadsTheThree() {
        #expect(MapSnappedOrder.three(focus: nil, ranked: ["a", "b", "c"]) == ["a", "b", "c"])
        #expect(MapSnappedOrder.three(focus: "c", ranked: ["a", "b", "c"]) == ["c", "a", "b"])
        #expect(MapSnappedOrder.three(focus: "x", ranked: ["a", "b", "c"]) == ["x", "a", "b"])
    }

    // MARK: - The navigator

    @MainActor
    private final class Host: MapSnappedNavHost {
        var candidates: [MapSnappedPick.Candidate] = []
        var offscreen: [MapSnappedPick.Candidate] = []
        var snappedViewSide: CGFloat = 800
        var snappedFocusSpot = CGPoint(x: 200, y: 300)
        var snappedDefaultFocus: String?
        var snappedZoom = 14.0
        private(set) var changes = 0
        private(set) var glides: [String] = []
        /// The reach: the field, each probe's answer in order, what is on
        /// the screen, where the posts stand there.
        var field: MapSnappedReach.Field?
        var answers: [[MapSnappedReach.Post]] = []
        var onScreen: Set<String> = []
        var screenPoints: [String: CGPoint] = [:]
        var faceIDs: [String: String] = [:]
        private(set) var fetches = 0
        private(set) var flights: [String] = []
        private(set) var rebounds = 0

        func snappedCandidates() -> [MapSnappedPick.Candidate] { candidates }
        func snappedOffscreenCandidates() -> [MapSnappedPick.Candidate] { offscreen }
        func snappedChanged() { changes += 1 }
        func snappedGlide(to target: MapSnappedPick.Candidate) { glides.append(target.id) }
        func snappedReachField(_ direction: CGVector) -> MapSnappedReach.Field? { field }
        func snappedFetch(_ viewport: MapViewport, done: @escaping @MainActor ([MapSnappedReach.Post]) -> Void) {
            fetches += 1
            done(answers.isEmpty ? [] : answers.removeFirst())
        }
        func snappedIsOnScreen(_ post: MapSnappedReach.Post) -> Bool { onScreen.contains(post.id) }
        func snappedFaceID(of post: MapSnappedReach.Post) -> String? { faceIDs[post.id] }
        func snappedScreenPoint(of post: MapSnappedReach.Post) -> CGPoint? { screenPoints[post.id] }
        func snappedFly(to target: MapSnappedReach.Post, from origin: MapSnappedReach.Point, bearing: Double) {
            flights.append(target.id)
        }
        func snappedRebound(_ direction: CGVector) { rebounds += 1 }
        private(set) var leans: [CGVector] = []
        func snappedLean(_ offset: CGVector) { leans.append(offset) }
        private(set) var aims: [MapSnappedAim.Aim?] = []
        func snappedAim(_ aim: MapSnappedAim.Aim?, from origin: CGPoint?) { aims.append(aim) }
        func snappedPanBegan() {}
        func snappedPan(by delta: CGVector) {}
        func snappedPanEnded(velocity: CGVector) {}
        private(set) var freeLocks: [Bool] = []
        private(set) var freeLandings: [String?] = []
        func snappedFreeLockChanged(_ isOn: Bool, at point: CGPoint?, landing: MapSnappedPick.Candidate?) {
            freeLocks.append(isOn)
            freeLandings.append(landing?.id)
        }
    }

    @MainActor
    private final class Clock {
        var now: TimeInterval = 0
        var pending: [(at: TimeInterval, body: @MainActor () -> Void)] = []
        /// Runs what falls due by `time`, in order — what those schedule too.
        func run(until time: TimeInterval) {
            while let index = pending.indices.filter({ pending[$0].at <= time })
                .min(by: { pending[$0].at < pending[$1].at }) {
                let item = pending.remove(at: index)
                now = max(now, item.at)
                item.body()
            }
            now = time
        }
    }

    private func navigator(_ host: Host, _ clock: Clock, haptics: @escaping (Haptic) -> Void) -> MapSnappedNavigator {
        let navigator = MapSnappedNavigator(host: host)
        navigator.now = { clock.now }
        navigator.playHaptic = haptics
        navigator.after = { delay, body in clock.pending.append((clock.now + delay, body)) }
        return navigator
    }

    // MARK: - The swipe's target (#2832)

    /// While the finger is down the target shows — the halo upright, no lean
    /// once it aims (#2906: the bridge says where it goes) — and the release
    /// lands on exactly that face; a tick per change of target only when
    /// asked.
    @Test func theSwipeShowsItsTargetAndTheReleaseLandsOnIt() throws {
        let host = Host(), clock = Clock()
        host.candidates = [candidate("a", 200, 300), candidate("b", 260, 420), candidate("c", 140, 420)]
        host.snappedDefaultFocus = "a"
        var haptics: [Haptic] = []
        let nav = navigator(host, clock) { haptics.append($0) }
        nav.aimsLive = true
        nav.drawsBow = false
        nav.ticksAim = false
        nav.showAim(translation: CGPoint(x: 0, y: -10), speed: 0)
        #expect(host.aims.last == .some(nil), "too short: no target")
        #expect(host.leans.last.map { $0.dy > 0 } == true, "too short: the halo leans with the finger, as before")
        nav.showAim(translation: CGPoint(x: -20, y: -60), speed: 0)
        let shown = try #require(host.aims.last ?? nil)
        #expect(shown.target?.id == "b" && shown.onScreen)
        #expect(host.leans.last == .zero, "aiming, the halo stands upright: the bridge points")
        nav.released(translation: CGVector(dx: -20, dy: -60), speed: 0)
        #expect(nav.focusedID == "b" && host.glides == ["b"])
        #expect(haptics.isEmpty, "no tick unless asked")
    }

    /// The bow: a slow long draw lands one candidate farther per detent, a
    /// tick at each; a flick lands on the neighbour.
    @Test func drawingTheBowLandsFartherAndTicksAtEachDetent() {
        let host = Host(), clock = Clock()
        host.candidates = [candidate("a", 200, 100), candidate("b", 200, 220), candidate("c", 200, 340),
                           candidate("d", 200, 460)]
        host.snappedDefaultFocus = "a"
        var haptics: [Haptic] = []
        let nav = navigator(host, clock) { haptics.append($0) }
        nav.drawsBow = true
        nav.showAim(translation: CGPoint(x: 0, y: -60), speed: 0)
        nav.showAim(translation: CGPoint(x: 0, y: -130), speed: 0)
        nav.showAim(translation: CGPoint(x: 0, y: -135), speed: 0)
        nav.showAim(translation: CGPoint(x: 0, y: -180), speed: 0)
        #expect(haptics == [.tick, .tick, .tick], "a tick per detent, none within one")
        nav.released(translation: CGVector(dx: 0, dy: -180), speed: 0)
        #expect(nav.focusedID == "d", "the third candidate, as aimed")
        nav.released(translation: CGVector(dx: 0, dy: 400), speed: 1_500)
        #expect(nav.focusedID == "c", "a flick back: the neighbour")
    }

    /// A step focuses the next post and glides to it, silently; nothing
    /// that way on the whole map rebounds with `.boundary`, still snapped.
    @Test func aStepIsSilentAndNothingThatWayRebounds() {
        let host = Host(), clock = Clock()
        host.candidates = [candidate("a", 200, 300), candidate("b", 200, 420)]
        host.snappedDefaultFocus = "a"
        host.field = field(probes: 2)
        var haptics: [Haptic] = []
        let nav = navigator(host, clock) { haptics.append($0) }
        nav.released(translation: CGVector(dx: 0, dy: -60), speed: 700)
        #expect(nav.focusedID == "b" && host.glides == ["b"])
        #expect(haptics.isEmpty, "a step buzzed")
        nav.released(translation: CGVector(dx: 0, dy: -60), speed: 700)
        #expect(host.fetches == 2 && host.rebounds == 1 && haptics == [.boundary], "both probes, then a rebound")
        #expect(!nav.mode.isFree && nav.focusedID == "b", "a rebound left the focus")
    }

    /// The MVP reaches too (the owner 2026-12-15, #2923): an empty way never
    /// dead-ends while a post lies farther that way — no rebound, no note.
    @Test func theMVPReachesTheNextPostInsteadOfADeadEnd() {
        let host = Host(), clock = Clock()
        host.candidates = [candidate("a", 200, 300)]
        host.snappedDefaultFocus = "a"
        host.field = field(probes: 1)
        host.answers = [[post("south", 46)]]
        var haptics: [Haptic] = []
        let nav = navigator(host, clock) { haptics.append($0) }
        nav.tuning = .launch(mvp: true)
        nav.released(translation: CGVector(dx: 0, dy: -60), speed: 700)
        #expect(host.flights == ["south"] && host.rebounds == 0 && haptics.isEmpty)
    }

    /// Nothing that way within reach: the probes, nearest first, till one
    /// holds a post in the cone and off the screen; the camera flies there,
    /// the halo out, and lands on its face once the map rests — or on the
    /// face drawn nearest where it stands, when another hides it.
    @Test func anEmptyWayReachesTheNextPostFarther() {
        let host = Host(), clock = Clock()
        host.candidates = [candidate("a", 200, 300)]
        host.snappedDefaultFocus = "a"
        host.field = field(probes: 2)
        // South: the swipe up; the first probe holds only a post north and
        // one on the screen, the second the post south.
        host.answers = [[post("north", 49), post("shown", 47.9)], [post("south", 46), post("farSouth", 40)]]
        host.onScreen = ["shown"]
        var haptics: [Haptic] = []
        let nav = navigator(host, clock) { haptics.append($0) }
        nav.released(translation: CGVector(dx: 0, dy: -60), speed: 700)
        #expect(host.flights == ["south"] && haptics.isEmpty)
        #expect(nav.mode.isFree, "the halo stayed on during the flight")
        host.candidates = [candidate("hider", 210, 500), candidate("other", 30, 40)]
        host.screenPoints = ["south": CGPoint(x: 200, y: 520)]
        host.snappedZoom = 11
        clock.now = 1
        nav.mapRested()
        clock.run(until: 1.3)
        #expect(nav.mode.isFree, "landed before its face was looked for")
        clock.run(until: 1.5)
        #expect(!nav.mode.isFree && nav.focusedID == "hider", "the zoom put the focus on the largest face")
        host.candidates = [candidate("hider", 200, 300)]
        host.answers = [[post("farSouth", 40)]]
        nav.released(translation: CGVector(dx: 0, dy: -60), speed: 700)
        #expect(host.flights == ["south", "farSouth"])
        host.candidates = [candidate("hider", 200, 100), candidate("far-face", 300, 700)]
        host.faceIDs = ["farSouth": "far-face"]
        clock.now = 3
        nav.mapRested()
        #expect(!nav.mode.isFree && nav.focusedID == "far-face", "a drawn face waited for a rest delay")
    }

    /// The halo knows where the flight goes: the post's face is focused as
    /// soon as the map holds it, drawn or not yet, the camera still gliding
    /// (the halo rides its entrance); at the rest, a face the final zoom
    /// hides gives way, after a few looks, to the one drawn nearest the post.
    @Test func theLandingFaceIsFocusedAsSoonAsTheMapHoldsIt() {
        let host = Host(), clock = Clock()
        host.candidates = [candidate("a", 200, 300)]
        host.snappedDefaultFocus = "a"
        host.field = field(probes: 1)
        host.answers = [[post("south", 46)]]
        let nav = navigator(host, clock) { _ in }
        nav.released(translation: CGVector(dx: 0, dy: -60), speed: 700)
        #expect(nav.mode.isFree && nav.isFlying)
        clock.run(until: 0.3)
        #expect(nav.mode.isFree, "landed on a post the map does not hold")
        host.faceIDs = ["south": "south-face"]
        clock.run(until: 0.35)
        #expect(!nav.mode.isFree && nav.focusedID == "south-face", "the halo waited for the face to be drawn")
        #expect(nav.arrivingID == "south-face" && nav.isFlying, "the flight ended with the landing")
        host.candidates = [candidate("a", 200, 100), candidate("cover", 230, 520)]
        host.screenPoints = ["south": CGPoint(x: 220, y: 500)]
        clock.now = 0.8
        nav.mapRested()
        #expect(!nav.isFlying && nav.focusedID == "south-face", "gave up on a face still being placed")
        clock.run(until: 1.25)
        #expect(nav.focusedID == "cover" && nav.arrivingID == nil)
    }

    /// The focus follows the face hiding it: a reach's landing with it.
    @Test func theFocusFollowsTheFaceHidingIt() {
        let host = Host(), clock = Clock()
        host.candidates = [candidate("a", 200, 300)]
        host.snappedDefaultFocus = "a"
        host.field = field(probes: 1)
        host.answers = [[post("south", 46)]]
        host.faceIDs = ["south": "south-face"]
        let nav = navigator(host, clock) { _ in }
        nav.released(translation: CGVector(dx: 0, dy: -60), speed: 700)
        clock.run(until: 0.1)
        nav.follow("hider")
        #expect(nav.focusedID == "hider" && nav.arrivingID == "hider")
        host.candidates = [candidate("hider", 220, 500)]
        clock.now = 0.8
        nav.mapRested()
        #expect(nav.focusedID == "hider" && nav.arrivingID == nil)
    }

    /// Its face drawn at the rest, the landing stands.
    @Test func aLandingFaceDrawnAtTheRestKeepsTheFocus() {
        let host = Host(), clock = Clock()
        host.candidates = [candidate("a", 200, 300)]
        host.snappedDefaultFocus = "a"
        host.field = field(probes: 1)
        host.answers = [[post("south", 46)]]
        host.faceIDs = ["south": "south-face"]
        let nav = navigator(host, clock) { _ in }
        nav.released(translation: CGVector(dx: 0, dy: -60), speed: 700)
        clock.run(until: 0.1)
        #expect(nav.focusedID == "south-face" && nav.arrivingID == "south-face")
        host.candidates = [candidate("a", 200, 100), candidate("south-face", 220, 500)]
        clock.now = 0.8
        nav.mapRested()
        #expect(nav.focusedID == "south-face" && nav.arrivingID == nil && !nav.isFlying)
    }

    /// A gesture during the flight drops the landing: the map is the
    /// viewer's again.
    @Test func aGestureDuringTheFlightDropsTheLanding() {
        let host = Host(), clock = Clock()
        host.candidates = [candidate("a", 200, 300)]
        host.snappedDefaultFocus = "a"
        host.field = field(probes: 1)
        host.answers = [[post("south", 46)]]
        let nav = navigator(host, clock) { _ in }
        nav.released(translation: CGVector(dx: 0, dy: -60), speed: 700)
        #expect(nav.landing?.id == "south")
        nav.zoomGestureBegan()
        #expect(nav.landing == nil && !nav.isFlying)
    }

    private func field(probes: Int) -> MapSnappedReach.Field {
        MapSnappedReach.Field(
            origin: .init(latitude: 48, longitude: 2), bearing: 180,
            probes: Array(repeating: MapViewport.world, count: probes)
        )
    }

    private func post(_ id: String, _ latitude: Double, _ longitude: Double = 2) -> MapSnappedReach.Post {
        MapSnappedReach.Post(id: id, point: .init(latitude: latitude, longitude: longitude))
    }

    /// Two fingers free the map, silently; snapped comes back on the post
    /// nearest the focus spot, silently, when the zoom barely changed.
    @Test func freeAndBackAreSilentAndLandNearTheSpot() {
        let host = Host(), clock = Clock()
        host.candidates = [candidate("far", 20, 20), candidate("spot", 205, 310)]
        var haptics: [Haptic] = []
        let nav = navigator(host, clock) { haptics.append($0) }
        nav.zoomGestureBegan()
        #expect(nav.mode.isFree)
        host.snappedZoom = 14.1
        nav.mapMoved()
        clock.now = 1.5
        nav.mapRested()
        clock.run(until: 2.6)
        #expect(!nav.mode.isFree && nav.focusedID == "spot")
        #expect(haptics.isEmpty, "free or snapped-back buzzed")
    }

    /// After a zoom, snapped comes back on the largest face, as on arriving.
    @Test func afterAZoomTheLargestFaceLeads() {
        let host = Host(), clock = Clock()
        host.candidates = [candidate("spot", 200, 300), candidate("big", 50, 50)]
        host.snappedDefaultFocus = "big"
        let nav = navigator(host, clock) { _ in }
        nav.zoomGestureBegan()
        host.snappedZoom = 15
        clock.now = 0.5
        nav.mapRested()
        clock.run(until: 2)
        #expect(!nav.mode.isFree && nav.focusID == nil && nav.focusedID == "big")
    }

    /// A double tap on the ground locks the map free (#2809): `.toggleOn`
    /// once, the look's turn, and no snapping back however long it rests.
    @Test func aDoubleTapLocksTheMapFree() {
        let host = Host(), clock = Clock()
        host.candidates = [candidate("a", 200, 300), candidate("b", 50, 50)]
        host.snappedDefaultFocus = "a"
        var haptics: [Haptic] = []
        let nav = navigator(host, clock) { haptics.append($0) }
        nav.toggleFreeLock(at: CGPoint(x: 100, y: 500))
        #expect(nav.isFreeLocked && nav.mode.isFree && haptics == [.toggleOn] && host.freeLocks == [true])
        nav.mapMoved()
        clock.now = 0.5
        nav.mapRested()
        clock.run(until: 10)
        #expect(nav.isFreeLocked && nav.mode.isFree, "the lasting free mode snapped back at rest")
        nav.edgeZoomBegan()
        #expect(nav.zoomAnchorID == nil && nav.isFreeLocked, "an edge zoom in free mode is free")
    }

    /// The next double tap ends it silently (the owner 2026-10-29), back on
    /// the post nearest the focus spot — the face the host's ripple closes
    /// in on.
    @Test func theNextDoubleTapLandsNearTheSpotSilently() {
        let host = Host(), clock = Clock()
        host.candidates = [candidate("far", 20, 700), candidate("spot", 205, 310)]
        var haptics: [Haptic] = []
        let nav = navigator(host, clock) { haptics.append($0) }
        nav.toggleFreeLock(at: nil)
        nav.toggleFreeLock(at: nil)
        #expect(!nav.isFreeLocked && !nav.mode.isFree && nav.focusedID == "spot")
        #expect(host.freeLocks == [true, false] && host.freeLandings == [nil, "spot"])
        #expect(haptics == [.toggleOn], "leaving buzzed")
    }

    /// The edge zoom with the halo lit (#2808): about the focused post,
    /// which it keeps — snapped, silent, the largest by default pinned as
    /// chosen, nothing picked again at rest however the zoom changed.
    @Test func anEdgeZoomWithTheHaloKeepsThePost() {
        let host = Host(), clock = Clock()
        host.candidates = [candidate("a", 200, 300), candidate("b", 50, 50)]
        host.snappedDefaultFocus = "a"
        var haptics: [Haptic] = []
        let nav = navigator(host, clock) { haptics.append($0) }
        nav.edgeZoomBegan()
        #expect(!nav.mode.isFree && nav.zoomAnchorID == "a" && nav.focusID == "a")
        host.snappedDefaultFocus = "b"
        host.snappedZoom = 16
        nav.mapMoved()
        clock.now = 0.5
        nav.mapRested()
        nav.edgeZoomEnded()
        clock.run(until: 3)
        #expect(!nav.mode.isFree && nav.focusedID == "a" && nav.zoomAnchorID == nil, "the zoom lost the post")
        #expect(haptics.isEmpty)
    }

    /// The edge zoom's centring (#2808): the post reaches the middle over
    /// four levels zoomed in, slow to leave and slow to arrive (smoothstep);
    /// a zoom in frames lands where one zoom would; zooming out takes
    /// nothing back.
    @Test func theEdgeZoomCentresThePostAsItZoomsIn() {
        let middle = CGPoint(x: 200, y: 400), post = CGPoint(x: 300, y: 200)
        #expect(MapSnappedCamera.centringProgress(0, zoomGain: 2) == 0.5)
        #expect(MapSnappedCamera.centringProgress(0.5, zoomGain: -1) == 0.5, "zooming out took it back")
        #expect(MapSnappedCamera.centringProgress(0.9, zoomGain: 3) == 1)
        let half = MapSnappedCamera.centring(post, towards: middle, from: 0, to: 0.5)
        #expect(abs(half.x - 250) < 1e-6 && abs(half.y - 300) < 1e-6, "half way at two levels")
        let early = MapSnappedCamera.centring(post, towards: middle, from: 0, to: 0.1)
        #expect(hypot(early.x - post.x, early.y - post.y) < 0.03 * hypot(100, 200), "slow to leave")
        var stepped = post, progress = 0.0
        for _ in 0..<40 {
            let next = MapSnappedCamera.centringProgress(progress, zoomGain: 0.1)
            stepped = MapSnappedCamera.centring(stepped, towards: middle, from: progress, to: next)
            progress = next
        }
        #expect(abs(stepped.x - middle.x) < 1e-6 && abs(stepped.y - middle.y) < 1e-6, "at the middle after four levels")
        let partway = MapSnappedCamera.centring(post, towards: middle, from: 0, to: 0.3)
        let split = MapSnappedCamera.centring(
            MapSnappedCamera.centring(post, towards: middle, from: 0, to: 0.1), towards: middle, from: 0.1, to: 0.3
        )
        #expect(abs(partway.x - split.x) < 1e-6 && abs(partway.y - split.y) < 1e-6, "frames add up")
        #expect(MapSnappedCamera.centring(post, towards: middle, from: 0.4, to: 0.4) == post)
    }

    /// With the halo out — free, nothing drawn, a reach in flight — the
    /// edge zoom is free as before: no anchor, the largest face at rest.
    @Test func anEdgeZoomWithTheHaloOutIsFree() {
        let host = Host(), clock = Clock()
        let nav = navigator(host, clock) { _ in }
        nav.edgeZoomBegan()
        #expect(nav.mode.isFree && nav.zoomAnchorID == nil, "nothing drawn")
        host.candidates = [candidate("a", 200, 300)]
        host.snappedDefaultFocus = "a"
        nav.zoomGestureBegan()
        nav.edgeZoomBegan()
        #expect(nav.mode.isFree && nav.zoomAnchorID == nil, "already free")
    }

    /// The zoom out hides the focused post: it passes to the face hiding it
    /// (`follow`, the host's); hidden by none, to the largest face once the
    /// zoom is over.
    @Test func aPostTheEdgeZoomHidesHandsItsFocusOn() {
        let host = Host(), clock = Clock()
        host.candidates = [candidate("a", 200, 300), candidate("group", 210, 310)]
        host.snappedDefaultFocus = "group"
        let nav = navigator(host, clock) { _ in }
        nav.follow("a")
        nav.edgeZoomBegan()
        host.candidates = [candidate("group", 205, 305)]
        nav.follow("group")
        nav.edgeZoomEnded()
        #expect(nav.focusedID == "group" && !nav.mode.isFree, "the face hiding it")

        host.candidates = [candidate("a", 200, 300), candidate("big", 50, 50)]
        host.snappedDefaultFocus = "big"
        nav.follow("a")
        nav.edgeZoomBegan()
        host.candidates = [candidate("big", 60, 60)]
        nav.edgeZoomEnded()
        #expect(nav.focusID == nil && nav.focusedID == "big" && !nav.mode.isFree, "hidden by none")
    }

    /// Nothing on screen that way: the nearest post off the screen in the
    /// cone, within reach (1.5 × 800 pt), is focused and glided in; one
    /// farther is the reach's (here: none, a rebound). A post on screen in the cone always wins.
    @Test func anEmptyEdgeStepsToTheNextPostOffTheScreen() {
        let host = Host(), clock = Clock()
        host.candidates = [candidate("a", 200, 300), candidate("left", 20, 300)]
        host.offscreen = [candidate("below", 220, 1_000), candidate("farBelow", 200, 1_600)]
        host.snappedDefaultFocus = "a"
        var haptics: [Haptic] = []
        let nav = navigator(host, clock) { haptics.append($0) }
        nav.released(translation: CGVector(dx: 0, dy: -60), speed: 700)
        #expect(nav.focusedID == "below" && host.glides == ["below"] && haptics.isEmpty)
        host.candidates = [candidate("below", 200, 300)]
        host.offscreen = [candidate("farBelow", 200, 1_600)]
        nav.released(translation: CGVector(dx: 0, dy: -60), speed: 700)
        #expect(host.rebounds == 1 && haptics == [.boundary], "a post beyond reach was taken")
        host.candidates = [candidate("below", 200, 300), candidate("onScreen", 200, 500)]
        host.offscreen = [candidate("near", 200, 420)]
        clock.now = 5
        nav.mapRested()
        clock.run(until: 6)
        nav.released(translation: CGVector(dx: 0, dy: -60), speed: 700)
        #expect(nav.focusedID == "onScreen", "an off-screen post beat one on the screen")
    }

    /// A swipe while free snaps back on the post nearest the spot and steps
    /// from it.
    @Test func aSwipeWhileFreeStepsFromTheSpot() {
        let host = Host(), clock = Clock()
        host.candidates = [candidate("spot", 200, 300), candidate("below", 200, 420), candidate("big", 50, 50)]
        host.snappedDefaultFocus = "big"
        let nav = navigator(host, clock) { _ in }
        nav.zoomGestureBegan()
        nav.released(translation: CGVector(dx: 0, dy: -60), speed: 700)
        #expect(!nav.mode.isFree && nav.focusedID == "below" && host.glides == ["below"])
    }

    /// A long press then a drag frees the map with ONE `.held`.
    @Test func aLongPressBuzzesOnceAndFrees() {
        var haptics: [Haptic] = []
        let host = Host(), clock = Clock()
        let nav = navigator(host, clock) { haptics.append($0) }
        nav.pressBegan(at: CGPoint(x: 100, y: 100))
        #expect(nav.mode.isFree && haptics == [.held])
        withExtendedLifetime(host) {}
    }

    /// The halo leans towards where the step would go, up to `lean` points.
    @Test func theHaloLeansWhereTheStepGoes() {
        let host = Host()
        let nav = MapSnappedNavigator(host: host)
        defer { withExtendedLifetime(host) {} }
        let short = nav.lean(forTranslation: CGPoint(x: 0, y: -20))
        #expect(short.dx == 0 && abs(short.dy - nav.tuning.lean / 2) < 1e-6, "a swipe up leans down, halfway")
        let long = nav.lean(forTranslation: CGPoint(x: 80, y: 0))
        #expect(abs(long.dx + nav.tuning.lean) < 1e-6 && long.dy == 0)
        #expect(nav.lean(forTranslation: .zero) == .zero)
    }

    // MARK: - VoiceOver

    /// "2 km south": the distance rounded, the compass's eight points.
    @Test func aStepIsSpokenAsDistanceAndDirection() {
        #expect(MapSnappedSpeech.whereabouts(distance: 2_040, bearing: 182) == "2 km south")
        #expect(MapSnappedSpeech.whereabouts(distance: 1_460, bearing: 44) == "1.5 km northeast")
        #expect(MapSnappedSpeech.whereabouts(distance: 314, bearing: -90) == "310 m west")
        #expect(MapSnappedSpeech.whereabouts(distance: 23_600, bearing: 359) == "24 km north")
    }

    /// The rotor goes by distance from the focused post, the seen ones later.
    @Test func theRotorGoesByDistanceFromTheFocus() {
        let posts = [candidate("focus", 0, 0), candidate("far", 0, 300), candidate("near", 100, 0),
                     candidate("mid", 0, 150)]
        #expect(MapSnappedSpeech.rotorOrder(from: "focus", among: posts, seen: []) == ["focus", "near", "mid", "far"])
        #expect(MapSnappedSpeech.rotorOrder(from: "focus", among: posts, seen: ["near"])
                == ["focus", "mid", "near", "far"])
    }

    /// A run of fast steps starts no sound but the last one's, after the dwell.
    @Test func theDwellPlaysOnlyTheLastStep() {
        let host = Host(), clock = Clock()
        let nav = navigator(host, clock) { _ in }
        var played: [Int] = []
        for step in 1...3 {
            nav.afterDwell { played.append(step) }
            clock.run(until: clock.now + 0.1)
        }
        #expect(played.isEmpty, "a sound started before the dwell")
        clock.run(until: clock.now + 0.3)
        #expect(played == [3])
    }
}
