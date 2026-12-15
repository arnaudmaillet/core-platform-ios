import CoreGraphics
import CoreLocation
import DesignSystem
import Foundation
import simd
import Testing
@testable import Maps

/// The step keeps the viewer's zoom (#2923, revision 2, `-map-mvp`): a pan
/// up to ~3 screens, a bell of at most 3 levels and a second within the
/// region, a cut beyond, the globe turning the way of the flick at planet
/// zoom; the faces frozen through the bell and swapped once at its top; the
/// cone widening 40° → 70° → 90° → anywhere; only an empty map rebounds.
@MainActor
struct MapStepMoveTests {
    private static let tuning = MapStepMoveTuning.standard

    private static func choose(
        screens: Double, metres: Double = 2_000, planet: Bool = false, arc: Double = 0, eastward: Bool? = nil,
        allowsBell: Bool = true, reducesMotion: Bool = false
    ) -> MapStepMove {
        MapStepMove.choose(
            screens: screens, metres: metres, planet: planet, arc: arc, eastward: eastward, allowsBell: allowsBell,
            reducesMotion: reducesMotion
        )
    }

    // MARK: - The move by distance

    /// Near, up to 3 screens: a pan at the same zoom, 250 to 600 ms, longer
    /// as it goes farther.
    @Test func nearIsAPanOf250To600MillisecondsByDistance() throws {
        var last = 0.0
        for screens in [0.0, 0.4, 1, 1.5, 2.2, 3] {
            guard case .pan(let duration) = Self.choose(screens: screens) else {
                Issue.record("\(screens) screens is not a pan")
                continue
            }
            #expect(Self.tuning.panDurations.contains(duration))
            #expect(duration >= last, "a farther pan is never shorter")
            last = duration
        }
        #expect(Self.choose(screens: 0) == .pan(duration: 0.25))
        #expect(Self.choose(screens: 3) == .pan(duration: 0.6))
        #expect(MapStepMove.pan(duration: 0.4).keepsFaces && MapStepMove.stay.keepsFaces)
    }

    /// Farther within the region: a bell, at most 3 levels out and a second
    /// in all; past what 3 levels frame (8 screens), or another city
    /// (50 km), a cut.
    @Test func fartherIsABellOfAtMostThreeLevelsAndASecond() {
        for screens in stride(from: 3.1, through: 8, by: 0.3) {
            guard case .bell(let levels, let duration) = Self.choose(screens: screens) else {
                Issue.record("\(screens) screens is not a bell")
                continue
            }
            #expect(levels >= 1 && levels <= 3)
            #expect(duration <= 1)
            // Its top frames both ends: their distance there at most a screen.
            #expect(screens / exp2(levels) <= Self.tuning.bellFrame + 1e-9)
        }
        if case .bell(let levels, let duration) = Self.choose(screens: 4) {
            #expect(levels == 2 && abs(duration - 0.9) < 1e-9)
        } else {
            Issue.record("4 screens is not a bell")
        }
        #expect(Self.choose(screens: 8) == .bell(levels: 3, duration: 1))
        #expect(Self.choose(screens: 8.5) == .cut, "past what a 3-level bell frames")
        #expect(Self.choose(screens: 5, metres: 60_000) == .cut, "another city")
        #expect(!MapStepMove.bell(levels: 2, duration: 0.9).keepsFaces && !MapStepMove.cut.keepsFaces)
    }

    /// At planet zoom the globe turns, at most a second, the way of the
    /// flick: east or west as it went, the short way only for a flick north
    /// or south.
    @Test func atPlanetZoomTheGlobeTurnsTheWayOfTheFlick() {
        #expect(Self.choose(screens: 0.5, planet: true, arc: 10, eastward: true)
            == .turn(duration: MapStepMove.turnDuration(arc: 10), eastward: true))
        for arc in [0.0, 30, 90, 179] {
            let duration = MapStepMove.turnDuration(arc: arc)
            #expect(duration > 0 && duration <= 1)
        }
        #expect(MapStepMove.turnsEastward(bearing: 80) == true)
        #expect(MapStepMove.turnsEastward(bearing: 260) == false)
        #expect(MapStepMove.turnsEastward(bearing: -100) == false)
        #expect(MapStepMove.turnsEastward(bearing: 4) == nil)
        #expect(MapStepMove.turnsEastward(bearing: 355) == nil)
        #expect(MapStepMove.turnsEastward(bearing: 182) == nil)
        // A globe flung east turns east, past the short way round.
        #expect(MapSnappedReach.way(to: -150, from: 120, eastward: true) == 210)
    }

    /// Under Reduce Motion, fades instead of arcs: a cut for the bell and the
    /// turn; the pan stays. After the viewer's own move (#2924's way back),
    /// a pan or a cut.
    @Test func reduceMotionAndTheViewersOwnMoveCutInsteadOfABell() {
        #expect(Self.choose(screens: 5, reducesMotion: true) == .cut)
        #expect(Self.choose(screens: 0.5, planet: true, arc: 20, reducesMotion: true) == .cut)
        #expect(Self.choose(screens: 2, reducesMotion: true) == Self.choose(screens: 2))
        #expect(Self.choose(screens: 5, allowsBell: false) == .cut)
        #expect(Self.choose(screens: 2, allowsBell: false) == Self.choose(screens: 2))
    }

    /// Screens along the move: a screen's height down counts one, as a
    /// screen's width across does.
    @Test func screensAreMeasuredAlongTheMove() {
        let size = CGSize(width: 400, height: 800)
        #expect(MapStepMove.screens(offset: CGVector(dx: 400, dy: 0), in: size) == 1)
        #expect(MapStepMove.screens(offset: CGVector(dx: 0, dy: -800), in: size) == 1)
        #expect(MapStepMove.screens(offset: CGVector(dx: 100, dy: 1_600), in: size) == 2)
        #expect(MapStepMove.screens(offset: .zero, in: .zero) == 0)
    }

    /// A step's move is the viewer's own for the usage measure; a cut stays
    /// a cut (#2935).
    @Test func aStepsMoveCountsAsAStepAndACutAsACut() {
        #expect(MapStepMove.pan(duration: 0.3).usageCause == .step)
        #expect(MapStepMove.bell(levels: 2, duration: 0.9).usageCause == .step)
        #expect(MapStepMove.turn(duration: 0.8, eastward: true).usageCause == .step)
        #expect(MapStepMove.stay.usageCause == .step)
        #expect(MapStepMove.cut.usageCause == .cut)
    }

    // MARK: - The bell's faces

    /// Out: the departure keeps its faces, shrinking with the map, fading to
    /// nothing at the top. In: the arrival grows from the top and fades in
    /// to its own size at the end.
    @Test func theBellsFacesShrinkAndFadeThenGrowAndFadeIn() {
        var bell = MapFacesBell(startZoom: 14, topZoom: 11, endZoom: 14)
        #expect(bell.look(zoom: 14) == (scale: 1, alpha: 1))
        let halfway = bell.look(zoom: 12.5)
        #expect(abs(halfway.scale - exp2(-1.5)) < 1e-9 && abs(halfway.alpha - 0.5) < 1e-9)
        #expect(bell.look(zoom: 11).alpha == 0)
        bell.pastTop = true
        let top = bell.look(zoom: 11)
        #expect(abs(top.scale - 0.125) < 1e-9 && top.alpha == 0)
        #expect(bell.look(zoom: 14) == (scale: 1, alpha: 1))
        // Never larger than its own, nor more opaque.
        #expect(bell.look(zoom: 14.2) == (scale: 1, alpha: 1))
    }

    /// A face through the look stays on its map point: its offset from its
    /// anchor scales with its size.
    @Test func aFaceThroughTheBellStaysOnItsMapPoint() {
        let face = MapFaceInstance(
            mercHi: .zero, mercLo: .zero, ecef: .zero, offset: SIMD2(40, -20), scale: 0.5, size: 100, alpha: 0.8,
            dot: 0, cell: 0, badge: MapFaceInstance.noCell, flags: 0, rim: 1
        )
        let drawn = MapFacesBell.apply(face, scale: 0.25, alpha: 0.5)
        #expect(drawn.offset == SIMD2(10, -5))
        #expect(drawn.scale == 0.125)
        #expect(drawn.alpha == 0.4)
        #expect(drawn.cell == face.cell && drawn.rim == face.rim)
    }

    /// The arrival seen ahead: the frame moved on the flat map projects
    /// every anchor where a frame at the arrival itself does — flat or
    /// tilted — so the arrival's faces are laid for the camera they land at.
    @Test(arguments: [0.0, 45])
    func theArrivalIsSeenAheadAsTheCameraWillSeeIt(pitch: Double) throws {
        let paris = MapFacesTiltTests.paris
        let arrival = CLLocationCoordinate2D(latitude: paris.latitude - 0.03, longitude: paris.longitude + 0.05)
        let start = MapFacesTiltTests.frame(pitch: pitch, zoom: 14, centre: paris).frame
        let there = MapFacesTiltTests.frame(pitch: pitch, zoom: 14, centre: arrival).frame
        let ahead = try #require(start.translated(to: arrival))
        for (north, east) in [(0.0, 0.0), (0.004, -0.003), (-0.006, 0.002), (0.01, 0.01)] {
            let spot = MapFaceAnchor(CLLocationCoordinate2D(
                latitude: arrival.latitude + north, longitude: arrival.longitude + east
            ))
            let seen = ahead.project(spot), real = there.project(spot)
            #expect(hypot(seen.point.x - real.point.x, seen.point.y - real.point.y) < 0.01)
            #expect(abs(seen.scale - real.scale) < 1e-6)
        }
        #expect(ahead.latitude == arrival.latitude && ahead.zoom == start.zoom)
    }

    // MARK: - The cone and the empty map

    private static func candidate(_ id: String, _ x: CGFloat, _ y: CGFloat) -> MapSnappedPick.Candidate {
        MapSnappedPick.Candidate(id: id, centre: CGPoint(x: x, y: y))
    }

    /// The cone widens instead of stopping: a face 80° off the flick is
    /// taken with the MVP (40°, 70°, then 90°), none today.
    @Test func theConeWidensToNinetyDegrees() {
        let calm = MapSnappedNavTuning.launch(mvp: true)
        let today = MapSnappedNavTuning.launch(mvp: false)
        #expect(calm.cones == [40, 70, 90] && today.cones == [40, 70])
        let up = CGVector(dx: 0, dy: -1)
        // 80° off "up": almost straight to the right, a little up.
        let side = Self.candidate("side", 200 + 100 * sin(80 * .pi / 180), 400 - 100 * cos(80 * .pi / 180))
        func first(_ tuning: MapSnappedNavTuning) -> String? {
            MapSnappedAim.ranked(
                from: CGPoint(x: 200, y: 400), direction: up, onScreen: [side], offScreen: { [] }, reach: 0,
                excluding: nil, seen: [], tuning: tuning, whole: false
            ).first?.id
        }
        #expect(first(calm) == "side")
        #expect(first(today) == nil)
    }

    private static func post(_ id: String, _ latitude: Double, _ longitude: Double) -> MapSnappedReach.Post {
        MapSnappedReach.Post(id: id, point: .init(latitude: latitude, longitude: longitude))
    }

    /// Past 90°, anywhere: the post closest to the flick's way, the nearer
    /// of two as close; nothing only with no post at all.
    @Test func pastTheLastConeThePostClosestToTheWayAnywhere() {
        let tuning = MapSnappedNavTuning.launch(mvp: true)
        let origin = MapSnappedReach.Point(latitude: 48.85, longitude: 2.35)
        // A flick north (bearing 0); every post lies south of the origin.
        let southWest = Self.post("south-west", 48.0, 1.0)     // ~134° off
        let southEast = Self.post("south-east", 48.5, 3.5)     // ~115° off
        let due = Self.post("due-south", 47.0, 2.35)           // 180° off
        let posts = [southWest, southEast, due]
        #expect(MapSnappedReach.pick(from: origin, bearing: 0, among: posts, tuning: tuning) == nil)
        #expect(MapSnappedReach.pick(from: origin, bearing: 0, among: posts, tuning: tuning, anyWay: true) == southEast)
        #expect(MapSnappedReach.pick(from: origin, bearing: 0, among: [], tuning: tuning, anyWay: true) == nil)
        // The origin's own post is no target.
        let own = Self.post("own", origin.latitude, origin.longitude)
        #expect(MapSnappedReach.pick(from: origin, bearing: 0, among: [own], tuning: tuning, anyWay: true) == nil)
    }

    // MARK: - The navigator

    @MainActor
    final class Host: MapSnappedNavHost {
        var candidates: [MapSnappedPick.Candidate] = []
        var snappedViewSide: CGFloat = 800
        var snappedFocusSpot = CGPoint(x: 200, y: 300)
        var snappedDefaultFocus: String?
        var snappedZoom = 14.0
        var field: MapSnappedReach.Field?
        var answers: [[MapSnappedReach.Post]] = []
        var faceIDs: [String: String] = [:]
        /// The move the canvas would choose for each post (by id).
        var moves: [String: MapStepMove] = [:]
        var posts: [String: MapSnappedReach.Post] = [:]
        private(set) var steps: [(id: String, move: MapStepMove)] = []
        private(set) var asked: [(id: String, allowsBell: Bool)] = []
        private(set) var rebounds = 0
        private(set) var fetches = 0

        func snappedCandidates() -> [MapSnappedPick.Candidate] { candidates }
        func snappedOffscreenCandidates() -> [MapSnappedPick.Candidate] { [] }
        func snappedChanged() {}
        func snappedGlide(to target: MapSnappedPick.Candidate) { steps.append((target.id, .pan(duration: 0))) }
        func snappedReachField(_ direction: CGVector) -> MapSnappedReach.Field? { field }
        func snappedFetch(_ viewport: MapViewport, done: @escaping @MainActor ([MapSnappedReach.Post]) -> Void) {
            fetches += 1
            done(answers.isEmpty ? [] : answers.removeFirst())
        }
        func snappedIsOnScreen(_ post: MapSnappedReach.Post) -> Bool { false }
        func snappedFaceID(of post: MapSnappedReach.Post) -> String? { faceIDs[post.id] }
        func snappedScreenPoint(of post: MapSnappedReach.Post) -> CGPoint? { nil }
        func snappedFly(to target: MapSnappedReach.Post, from origin: MapSnappedReach.Point, bearing: Double) {
            Issue.record("the MVP zoomed out to frame \(target.id)")
        }
        func snappedRebound(_ direction: CGVector) { rebounds += 1 }
        func snappedLean(_ offset: CGVector) {}
        func snappedAim(_ aim: MapSnappedAim.Aim?, from origin: CGPoint?) {}
        func snappedPanBegan() {}
        func snappedPan(by delta: CGVector) {}
        func snappedPanEnded(velocity: CGVector) {}
        func snappedFreeLockChanged(_ isOn: Bool, at point: CGPoint?, landing: MapSnappedPick.Candidate?) {}
        func snappedPost(ofFace id: String) -> MapSnappedReach.Post? { posts[id] }
        func snappedStepMove(to post: MapSnappedReach.Post, direction: CGVector, allowsBell: Bool) -> MapStepMove {
            asked.append((post.id, allowsBell))
            return moves[post.id] ?? .pan(duration: 0.3)
        }
        func snappedStep(to target: MapSnappedPick.Candidate, move: MapStepMove) { steps.append((target.id, move)) }
        func snappedStep(toPost post: MapSnappedReach.Post, move: MapStepMove) { steps.append((post.id, move)) }
    }

    static func navigator(_ host: Host, haptics: @escaping (Haptic) -> Void = { _ in }) -> MapSnappedNavigator {
        let navigator = MapSnappedNavigator(host: host)
        navigator.tuning = .launch(mvp: true)
        navigator.playHaptic = haptics
        navigator.after = { _, _ in }
        return navigator
    }

    /// A face a pan reaches takes the focus at once, the pan the canvas
    /// chose; a farther one — a bell — sends the halo out, and it lands on
    /// the face once the camera rests. Never a zoom out to frame it.
    @Test func aPanFocusesAtOnceABellLandsAtTheRest() {
        let host = Host()
        host.candidates = [Self.candidate("a", 200, 300), Self.candidate("b", 200, 420), Self.candidate("c", 200, 700)]
        host.snappedDefaultFocus = "a"
        for id in ["a", "b", "c"] { host.posts[id] = Self.post("post-\(id)", 48, 2) }
        host.moves = ["post-b": .pan(duration: 0.4)]
        let nav = Self.navigator(host)
        nav.released(translation: CGVector(dx: 0, dy: -60), speed: 700)
        #expect(nav.focusedID == "b" && !nav.mode.isFree)
        #expect(host.steps.last.map { $0.id == "b" && $0.move == .pan(duration: 0.4) } == true)
        host.moves["post-c"] = .bell(levels: 2, duration: 0.9)
        host.faceIDs = ["post-c": "c"]
        nav.released(translation: CGVector(dx: 0, dy: -60), speed: 700)
        #expect(host.steps.last.map { $0.id == "post-c" && $0.move == .bell(levels: 2, duration: 0.9) } == true)
        #expect(nav.mode.isFree && nav.isFlying, "the halo out through the bell")
        #expect(nav.focusedID != "c", "landed mid-bell")
        nav.mapRested()
        #expect(!nav.mode.isFree && nav.focusedID == "c")
    }

    /// Nothing in any cone that way, on the screen or on the whole map:
    /// the post closest to the way anywhere, reached at the zoom now — no
    /// rebound, no note.
    @Test func theFlickAlwaysFindsAPost() {
        let host = Host()
        host.candidates = [Self.candidate("a", 200, 300)]
        host.snappedDefaultFocus = "a"
        host.field = MapSnappedReach.Field(
            origin: .init(latitude: 48.85, longitude: 2.35), bearing: 0, probes: [.world, .world]
        )
        // North is asked for; the world holds only posts to the south.
        host.answers = [[], [Self.post("south-east", 48.5, 3.5), Self.post("due-south", 47, 2.35)]]
        host.moves = ["south-east": .cut]
        var haptics: [Haptic] = []
        let nav = Self.navigator(host) { haptics.append($0) }
        nav.released(translation: CGVector(dx: 0, dy: 60), speed: 700)
        #expect(host.fetches == 2 && host.rebounds == 0 && haptics.isEmpty)
        #expect(host.steps.last.map { $0.id == "south-east" && $0.move == .cut } == true)
    }

    /// Only an empty map — no other post at all — rebounds: a small rubber
    /// band, the haptic, no words.
    @Test func onlyAnEmptyMapRebounds() {
        let host = Host()
        host.candidates = [Self.candidate("a", 200, 300)]
        host.snappedDefaultFocus = "a"
        host.field = MapSnappedReach.Field(origin: .init(latitude: 48.85, longitude: 2.35), bearing: 0, probes: [.world])
        host.answers = [[]]
        var haptics: [Haptic] = []
        let nav = Self.navigator(host) { haptics.append($0) }
        nav.released(translation: CGVector(dx: 0, dy: 60), speed: 700)
        #expect(host.rebounds == 1 && haptics == [.boundary] && host.steps.isEmpty)
        #expect(!nav.mode.isFree && nav.focusedID == "a")
    }
}
