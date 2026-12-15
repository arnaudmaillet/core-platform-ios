import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// A history of steps (#2924's device revision, `-map-mvp`): back and
/// forward like a browser's, each with the step's own move backwards; any
/// other step drops what lay ahead; the viewer's own pan or zoom keeps the
/// trail; a new visit starts a new one.
@MainActor
struct MapStepTrailTests {
    private static let down = CGVector(dx: 0, dy: 1)
    private static let up = CGVector(dx: 0, dy: -1)

    private static func step(_ from: String, _ to: String, _ direction: CGVector, _ move: MapStepMove) -> MapStepTrail.Step {
        MapStepTrail.Step(
            from: .init(face: from, post: nil), to: .init(face: to, post: nil), direction: direction, move: move
        )
    }

    // MARK: - The trail

    @Test func backWalksTheTrailAndForwardGoesAgain() throws {
        var trail = MapStepTrail()
        trail.record(Self.step("a", "b", Self.down, .pan(duration: 0.3)))
        trail.record(Self.step("b", "c", Self.down, .bell(levels: 2, duration: 0.9)))
        let first = try #require(trail.retrace(Self.up))
        #expect(first.backwards && first.target.face == "b")
        #expect(trail.move(for: first) == .bell(levels: 2, duration: 0.9))
        trail.retraced(first)
        let second = try #require(trail.retrace(Self.up))
        #expect(second.target.face == "a" && trail.move(for: second) == .pan(duration: 0.3))
        trail.retraced(second)
        #expect(trail.retrace(Self.up) == nil, "nothing behind the first post")
        let again = try #require(trail.retrace(Self.down))
        #expect(!again.backwards && again.target.face == "b")
    }

    /// Within ±45° of the way back; past it, a new step.
    @Test func theWayBackHasAFortyFiveDegreeCone() {
        var trail = MapStepTrail()
        trail.record(Self.step("a", "b", Self.down, .pan(duration: 0.3)))
        let at40 = CGVector(dx: sin(40 * Double.pi / 180), dy: -cos(40 * Double.pi / 180))
        let at50 = CGVector(dx: sin(50 * Double.pi / 180), dy: -cos(50 * Double.pi / 180))
        #expect(trail.retrace(at40)?.backwards == true)
        #expect(trail.retrace(at50) == nil)
        #expect(trail.retrace(Self.down) == nil, "the same way is a new step")
    }

    /// A new step drops what lay ahead, as a browser does; a new visit
    /// starts a new trail.
    @Test func aNewStepDropsWhatLayAheadAndAVisitStartsAgain() throws {
        var trail = MapStepTrail()
        trail.record(Self.step("a", "b", Self.down, .pan(duration: 0.3)))
        trail.retraced(try #require(trail.retrace(Self.up)))
        #expect(trail.ahead.count == 1)
        trail.record(Self.step("a", "e", CGVector(dx: 1, dy: 0), .pan(duration: 0.3)))
        #expect(trail.ahead.isEmpty && trail.retrace(Self.down) == nil)
        trail.reset()
        #expect(trail.behind.isEmpty && trail.retrace(CGVector(dx: -1, dy: 0)) == nil)
    }

    /// The viewer's own move keeps the trail, its move chosen again.
    @Test func theViewersOwnMoveKeepsTheTrailButNotItsMove() throws {
        var trail = MapStepTrail()
        trail.record(Self.step("a", "b", Self.down, .bell(levels: 2, duration: 0.9)))
        trail.viewerMovedMap()
        let back = try #require(trail.retrace(Self.up))
        #expect(back.target.face == "a")
        #expect(trail.move(for: back) == nil)
        trail.retraced(back)
        #expect(trail.move(for: try #require(trail.retrace(Self.down))) == .bell(levels: 2, duration: 0.9))
    }

    // MARK: - The navigator

    private typealias Host = MapStepMoveTests.Host

    private static func candidate(_ id: String, _ x: CGFloat, _ y: CGFloat) -> MapSnappedPick.Candidate {
        MapSnappedPick.Candidate(id: id, centre: CGPoint(x: x, y: y))
    }

    /// a, b on the screen; c and d below it, reached by a bell and a cut.
    private static func host() -> Host {
        let host = Host()
        host.candidates = [candidate("a", 200, 300), candidate("b", 200, 420), candidate("c", 200, 700),
                           candidate("d", 200, 900), candidate("e", 350, 420)]
        host.snappedDefaultFocus = "a"
        for id in ["a", "b", "c", "d", "e"] {
            host.posts[id] = MapSnappedReach.Post(id: "post-\(id)", point: .init(latitude: 48, longitude: 2))
            host.faceIDs["post-\(id)"] = id
        }
        host.moves = ["post-b": .pan(duration: 0.4), "post-c": .bell(levels: 2, duration: 0.9), "post-d": .cut]
        return host
    }

    private static let stepDown = CGVector(dx: 0, dy: -60)   // the finger up: a step down
    private static let stepUp = CGVector(dx: 0, dy: 60)

    private func flick(_ nav: MapSnappedNavigator, _ translation: CGVector) {
        nav.released(translation: translation, speed: 1_200)
        // A bell or a cut lands at the camera's rest.
        if nav.isFlying { nav.mapRested() }
    }

    /// Three steps — a pan, a bell, a cut — then three flicks back: the three
    /// posts in reverse order, each with its own move backwards; then a flick
    /// the original way goes forward again.
    @Test func threeStepsThenThreeBacksThenForward() {
        let host = Self.host()
        let nav = MapStepMoveTests.navigator(host)
        for expected in ["b", "c", "d"] {
            flick(nav, Self.stepDown)
            #expect(nav.focusedID == expected)
        }
        let asked = host.asked.count
        var landed: [String] = [], moves: [MapStepMove] = []
        for _ in 0..<3 {
            flick(nav, Self.stepUp)
            landed.append(nav.focusedID ?? "-")
            moves.append(host.steps.last?.move ?? .stay)
        }
        #expect(landed == ["c", "b", "a"])
        #expect(moves == [.cut, .bell(levels: 2, duration: 0.9), .pan(duration: 0.4)])
        #expect(host.asked.count == asked, "the moves were replayed, not chosen again")
        flick(nav, Self.stepDown)
        #expect(nav.focusedID == "b" && host.steps.last?.move == .pan(duration: 0.4))
        flick(nav, Self.stepDown)
        #expect(nav.focusedID == "c" && host.steps.last?.move == .bell(levels: 2, duration: 0.9))
    }

    /// A step then a flick back returns to the same post, 10 times out of
    /// 10, bell or not.
    @Test func aStepThenAFlickBackReturnsTenTimesOutOfTen() {
        let host = Self.host()
        host.candidates.removeAll { $0.id == "b" }
        let nav = MapStepMoveTests.navigator(host)
        var returns = 0
        for _ in 0..<10 {
            flick(nav, Self.stepDown)
            guard nav.focusedID == "c" else { continue }
            flick(nav, Self.stepUp)
            if nav.focusedID == "a" { returns += 1 }
        }
        #expect(returns == 10)
    }

    /// Any other step drops what lay ahead: the original way is a new step.
    @Test func anotherStepDropsTheWayForward() {
        let host = Self.host()
        let nav = MapStepMoveTests.navigator(host)
        flick(nav, Self.stepDown)
        flick(nav, Self.stepDown)
        flick(nav, Self.stepUp)
        #expect(nav.focusedID == "b" && nav.trail.ahead.count == 1)
        flick(nav, CGVector(dx: -80, dy: 0))                  // a step right
        #expect(nav.focusedID == "e" && nav.trail.ahead.isEmpty)
        let asked = host.asked.count
        flick(nav, CGVector(dx: 80, dy: 0))                   // back left
        #expect(nav.focusedID == "b" && host.asked.count == asked)
    }

    /// The viewer's own pan or zoom keeps the trail: the flick back still
    /// returns, its move chosen again from where the map is — a pan or a
    /// cut, no bell.
    @Test func theViewersOwnZoomKeepsTheWayBack() {
        let host = Self.host()
        let nav = MapStepMoveTests.navigator(host)
        flick(nav, Self.stepDown)
        #expect(nav.focusedID == "b")
        nav.zoomGestureBegan()
        #expect(nav.mode.isFree)
        host.snappedFocusSpot = CGPoint(x: 200, y: 420)
        flick(nav, Self.stepUp)
        #expect(nav.focusedID == "a")
        #expect(host.asked.last.map { $0.id == "post-a" && !$0.allowsBell } == true)
    }

    /// A new visit starts a new trail: the flick back is a new step.
    @Test func aNewVisitStartsANewTrail() {
        let host = Self.host()
        let nav = MapStepMoveTests.navigator(host)
        flick(nav, Self.stepDown)
        nav.startTrail()
        flick(nav, Self.stepUp)
        #expect(nav.focusedID == "a")
        #expect(host.asked.last.map { $0.id == "post-a" && $0.allowsBell } == true, "a new step, not the trail's")
    }

    /// The flag off: no trail.
    @Test func theFlagOffHasNoTrail() {
        let host = Self.host()
        let nav = MapStepMoveTests.navigator(host)
        nav.tuning = .launch(mvp: false)
        flick(nav, Self.stepDown)
        #expect(nav.trail.behind.isEmpty && nav.retrace(CGVector(dx: 0, dy: -1)) == nil)
    }
}
