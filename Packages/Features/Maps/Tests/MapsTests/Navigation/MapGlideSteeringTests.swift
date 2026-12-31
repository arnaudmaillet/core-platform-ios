import CoreGraphics
import Foundation
import TestSupport
import Testing
@testable import Maps

/// The steered glide at work (#3213): one decision a glide, and the arc run to
/// the post.
@MainActor
struct MapGlideSteeringTests {
    // MARK: - The map

    /// A map 400 × 800, its focus spot at the centre, `perPoint` map points a
    /// point; tilted, the ground grows up the screen as a camera's does.
    @MainActor
    private final class Host: MapGlideSteeringHost {
        nonisolated static let spot = CGPoint(x: 200, y: 400)
        var perPoint = 8.0
        var tilt = 0.0
        var centre = MapPoint(x: 1.3e8, y: 0.9e8)
        var posts: [(id: String, point: MapPoint)] = []
        var isLaid = true
        var isSteerable = true
        /// Nothing: no short swipe's ring (#3235), unless a test shows the map.
        var visible = CGRect.null
        /// The last look ahead asked for.
        private(set) var asked: (radius: CGFloat, stop: MapPoint, found: ([MapGlideScene.Face]) -> Void)?
        private(set) var said: [String] = []
        var onMove: (() -> Void)?

        nonisolated static func ground(
            under point: CGPoint, centre: MapPoint, perPoint: Double, tilt: Double
        ) -> MapPoint {
            let x = Double(point.x - spot.x), y = Double(point.y - spot.y)
            let depth = 1 + tilt * y / 800
            return MapPoint(x: centre.x + x * perPoint / depth, y: centre.y + y * perPoint / depth)
        }

        func glideScene() -> MapGlideScene? {
            guard isSteerable else { return nil }
            let centre = self.centre, perPoint = self.perPoint, tilt = self.tilt
            return MapGlideScene(
                spot: Self.spot, height: 800, centre: centre,
                faces: posts.map {
                    MapGlideScene.Face(id: $0.id, point: $0.point, offset: .zero, outline: .circle(radius: 24))
                },
                under: { Self.ground(under: $0, centre: centre, perPoint: perPoint, tilt: tilt) },
                visible: visible
            )
        }

        func glideFacesAreLaid(within radius: CGFloat, of stop: MapPoint) -> Bool {
            return isLaid
        }

        func glideLooksAhead(
            within radius: CGFloat, of stop: MapPoint, found: @escaping ([MapGlideScene.Face]) -> Void
        ) {
            asked = (radius, stop, found)
        }

        /// The look ahead's answer: one post, `dx`, `dy` further than now.
        func find(_ id: String, _ dx: Double, _ dy: Double = 0) {
            asked?.found([MapGlideScene.Face(
                id: id, point: MapPoint(x: centre.x - dx * perPoint, y: centre.y - dy * perPoint), offset: .zero,
                outline: .circle(radius: 24)
            )])
        }

        func glideWillSteer() { said.append("will") }
        func glideMoves(to centre: MapPoint) {
            self.centre = centre
            onMove?()
        }
        func glideDidSteer() { said.append("did") }

        /// A post the map must slide by `dx`, `dy` to bring under the reticle.
        func post(_ id: String, _ dx: Double, _ dy: Double = 0) {
            posts.append((id, MapPoint(x: centre.x - dx * perPoint, y: centre.y - dy * perPoint)))
        }

        /// How far the map has slid since `start`, in points.
        func slid(since start: MapPoint) -> CGVector {
            CGVector(dx: (start.x - centre.x) / perPoint, dy: (start.y - centre.y) / perPoint)
        }
    }

    private func steering(_ host: Host) -> MapGlideSteering {
        let steering = MapGlideSteering(runsOnDisplay: false)
        steering.host = host
        return steering
    }

    private func release(_ dx: CGFloat, _ dy: CGFloat = 0, at time: TimeInterval = 10) -> MapGlideRelease {
        MapGlideRelease(
            velocity: CGVector(dx: dx, dy: dy), finger: CGPoint(x: 260, y: 560),
            factor: Double(MapFreeNav.glideDeceleration), frame: 1.0 / 120, time: time
        )
    }

    // MARK: - The decision

    /// The free glide of 700 pt/s runs about 166 pt: a post 190 ahead and 30
    /// aside takes its end.
    @Test func aGlideCurvesOntoThePostNearItsStop() throws {
        let host = Host(), steering = steering(host)
        host.post("post", 190, 30)
        host.post("behind", -40)
        let glide = try #require(steering.released(release(700)))
        #expect(glide.id == "post")
        #expect(abs(glide.arc.speed - 700) < 1e-3, "the finger's speed")
        #expect(abs(glide.arc.along - 190) < 1e-3 && abs(glide.arc.side - 30) < 1e-3, "\(glide.arc)")
    }

    /// A short swipe (#3235): the first post that way, not the one near its
    /// stop; the next swipe goes on to the next one.
    @Test func aShortSwipeGoesToTheFirstPostInItsDirection() throws {
        let host = Host(), steering = steering(host)
        host.visible = CGRect(x: 0, y: 100, width: 400, height: 600)
        host.post("near its stop", 160, 5)
        host.post("first", 70, 20)
        let glide = try #require(steering.released(release(700)))
        #expect(glide.id == "first" && glide.arc.rate == nil, "\(glide.arc)")
        #expect(abs(glide.arc.speed - 700) < 1e-3, "the finger's speed")
        steering.run(glide)
        steering.tick(at: 20)
        #expect(steering.takeArrival() == "first")
        #expect(steering.released(release(700, at: 21))?.id == "near its stop", "not the one it is on")
    }

    /// Past the ring, or with no post on the screen that way: #3213's glide.
    @Test func aBigSwipeAndOneTowardNoPostAreAsBefore() throws {
        let host = Host(), steering = steering(host)
        host.visible = CGRect(x: 0, y: 100, width: 400, height: 600)
        host.post("first", 70)
        host.post("near a big swipe's stop", 190)
        // 830 pt/s run about 199 pt.
        #expect(steering.released(release(830))?.id == "near a big swipe's stop")
        host.posts = []
        host.post("off the screen", 215)
        let glide = try #require(steering.released(release(700)))
        #expect(glide.id == "off the screen" && glide.arc.rate != nil)
    }

    /// Decided late, what a fling has left to run falls in the ring: it does
    /// not turn into a short swipe.
    @Test func aFlingDecidedLateNeverUsesTheRing() {
        let host = Host(), steering = steering(host)
        host.visible = CGRect(x: 0, y: 100, width: 400, height: 600)
        host.isLaid = false
        #expect(steering.released(release(2400)) == nil && steering.isUndecided)
        // 0.35 s on, about 140 pt to run: a post on the way, far from the stop.
        host.find("on the way", 40)
        #expect(steering.lateDecision(at: 10.35) == nil && !steering.isUndecided)
    }

    @Test func withNoPostNearItsStopAGlideStaysFree() {
        let host = Host(), steering = steering(host)
        host.post("far", 500)
        #expect(steering.released(release(700)) == nil)
        #expect(steering.lateDecision(at: 11) == nil, "decided: free")
        #expect(host.said.isEmpty, "Mapbox's inertia is left alone")
    }

    /// The globe, two fingers, another move: the canvas gives no scene.
    @Test func whereTheMapIsNotSteerableEveryGlideIsFree() {
        let host = Host(), steering = steering(host)
        host.post("post", 166)
        host.isSteerable = false
        #expect(steering.released(release(700)) == nil)
    }

    /// Every face there laid out, none found: free, for good.
    @Test func aFlingWithItsFacesLaidIsDecidedAtTheLiftOnly() {
        let host = Host(), steering = steering(host)
        #expect(steering.released(release(2400)) == nil, "no post there: free")
        host.post("came later", 100)
        #expect(steering.lateDecision(at: 10.4) == nil, "one decision a glide")
    }

    /// A fling whose stop is not laid out waits for the faces there, then
    /// decides once, from the speed and the travel it has left.
    @Test func aFlingIsDecidedAsSoonAsTheFacesOfItsStopAreKnown() throws {
        let host = Host(), steering = steering(host)
        host.isLaid = false
        let lift = release(2400)
        #expect(steering.released(lift) == nil && steering.isUndecided)
        // 127 frames of Mapbox's inertia, 600 pt on; the circle a long swipe's.
        let asked = try #require(host.asked)
        #expect(abs(asked.radius - 70) < 1e-9 && abs((host.centre.x - asked.stop.x) / host.perPoint - 600) < 1)
        #expect(steering.lateDecision(at: 10.1) == nil && steering.isUndecided, "nothing known yet")
        // 0.2 s on, at 2,400 × 0.996^200 ≈ 1,077 pt/s, 260 pt still to run.
        host.find("post", 240, 20)
        let glide = try #require(steering.lateDecision(at: 10.2))
        #expect(glide.id == "post" && glide.start == 10.2)
        #expect(abs(glide.arc.speed - Double(lift.velocity(at: 10.2).dx)) < 1e-3, "the speed the map has then")
        #expect(!steering.isUndecided && steering.lateDecision(at: 10.3) == nil, "once")
    }

    /// The faces are known and none stands near its stop: free, for good.
    @Test func aFlingWithNoPostThereStaysFree() throws {
        let host = Host(), steering = steering(host)
        host.isLaid = false
        #expect(steering.released(release(2400)) == nil)
        host.find("far aside", 100, 300)
        #expect(steering.lateDecision(at: 10.2) == nil && !steering.isUndecided)
        host.post("came later", 200)
        #expect(steering.lateDecision(at: 10.3) == nil)
    }

    /// Not known in time: it decides among the faces on the map while the
    /// circle is still whole, at 41 pt to run, never after.
    @Test func aStopNotKnownInTimeIsDecidedAtTheLastMoment() throws {
        let host = Host(), steering = steering(host)
        host.isLaid = false
        let lift = release(1200)
        #expect(steering.released(lift) == nil)
        host.post("post", 45)
        var time = 10.0, decided: MapSteeredGlide?
        while steering.isUndecided, time < 12 {
            time += lift.frame
            decided = steering.lateDecision(at: time)
        }
        let left = MapFreeNavGlide.travel(
            velocity: lift.velocity(at: time), factor: lift.factor, frame: lift.frame
        ).dx
        #expect(left >= MapGlideSnap.whole - 0.5 && left < MapGlideSnap.whole + 3, "\(left) pt left")
        #expect(MapGlideSnap.radius(travel: left) > MapGlideSnap.brief, "a whole circle")
        #expect(decided?.id == "post")
        // The answer lands now: too late.
        host.find("post", 30)
        #expect(steering.lateDecision(at: time + 0.01) == nil)
    }

    /// What an earlier glide asked for lands on the next one: not its own.
    @Test func theFacesOfAnEarlierGlideAreNotTheNextOnes() throws {
        let host = Host(), steering = steering(host)
        host.isLaid = false
        #expect(steering.released(release(2400)) == nil)
        let first = try #require(host.asked)
        #expect(steering.released(release(1800, at: 11)) == nil)
        first.found([])
        #expect(steering.lateDecision(at: 11.05) == nil && steering.isUndecided, "still waiting for its own")
    }

    /// With no more to run than the circle is whole from, a release never
    /// waits.
    @Test func aShortReleaseIsDecidedAtTheLift() {
        let host = Host(), steering = steering(host)
        host.isLaid = false
        #expect(steering.released(release(190)) == nil && !steering.isUndecided && host.asked == nil)
        host.post("post", 40)
        #expect(steering.released(release(190))?.id == "post")
    }

    /// A finger landing before the late decision, or between it and its arc:
    /// nothing starts after it.
    @Test func aFingerLandingBeforeTheLateDecisionLeavesNothingToStart() async throws {
        let host = Host(), steering = steering(host)
        host.isLaid = false
        #expect(steering.released(release(1200)) == nil && steering.isUndecided)
        steering.caught()
        host.find("post", 200)
        #expect(!steering.isUndecided && steering.lateDecision(at: 10.1) == nil)

        #expect(steering.released(release(1200)) == nil && steering.isUndecided)
        host.find("post", 110)
        steering.runNext(try #require(steering.lateDecision(at: 10.25))) { true }
        steering.caught()
        // Asked for after the arc's turn: once it ran, that turn has passed.
        var turned = false
        Task { @MainActor in turned = true }
        #expect(await settle { turned })
        #expect(steering.running == nil && host.said.isEmpty)
    }

    /// The late decision's arc runs on the next turn, if the map still glides.
    @Test func theLateArcRunsOnTheNextTurn() async throws {
        let host = Host(), steering = steering(host)
        host.isLaid = false
        #expect(steering.released(release(1200)) == nil)
        host.find("post", 110)
        let late = try #require(steering.lateDecision(at: 10.25))
        var asked = false
        steering.runNext(late) {
            asked = true
            return false
        }
        #expect(await settle { asked })
        #expect(steering.running == nil && host.said.isEmpty, "the map does not glide any more")
        steering.runNext(late) { true }
        #expect(steering.running == nil, "not in the camera's own event")
        #expect(await settle { steering.running == late })
        #expect(host.said == ["will"])
    }

    /// A post already there is taken at the lift, the rest known or not.
    @Test func aPostFoundAtTheLiftDoesNotWait() {
        let host = Host(), steering = steering(host)
        host.isLaid = false
        host.post("post", 600)
        #expect(steering.released(release(2400))?.id == "post")
        #expect(!steering.isUndecided && host.asked == nil)
    }

    /// A new gesture forgets what the last fling was waiting for.
    @Test func aNewReleaseForgetsTheLastFling() {
        let host = Host(), steering = steering(host)
        host.isLaid = false
        #expect(steering.released(release(2400)) == nil)
        #expect(steering.released(release(120, at: 11)) == nil)
        host.post("post", 100)
        #expect(steering.lateDecision(at: 11.1) == nil)
    }

    // MARK: - The arc

    /// Run at 120 Hz on a flat map and a tilted one, in every direction: it
    /// leaves at the speed the ground had under the finger, never goes back
    /// along the swipe, and ends with the post's true point under the
    /// reticle.
    @Test(arguments: [0.0, 0.8]) func theArcEndsWithThePostUnderTheReticle(tilt: Double) throws {
        for turn in stride(from: 0.0, to: 360, by: 30) {
            let host = Host(), steering = steering(host)
            host.tilt = tilt
            let way = turn * .pi / 180, start = host.centre
            let ahead = (x: cos(way), y: sin(way))
            host.post("post", 180 * ahead.x - 35 * ahead.y, 180 * ahead.y + 35 * ahead.x)
            let lift = release(700 * ahead.x, 700 * ahead.y)
            let ground = { (point: CGPoint) in
                Host.ground(under: point, centre: start, perPoint: host.perPoint, tilt: tilt)
            }
            let held = MapGlideGround(at: lift.finger, under: ground).camera(for: lift.velocity)
            let glide = try #require(steering.released(lift), "\(turn)°, tilt \(tilt)")
            steering.run(glide)
            #expect(host.said == ["will"])

            steering.tick(at: 10 + 1e-5)
            let first = MapGlideGround.way(from: start, to: host.centre) / 1e-5
            let gap = first - held
            #expect(hypot(gap.x, gap.y) < 0.01 * hypot(held.x, held.y), "no jolt at the lift: \(first) \(held)")

            var before = 0.0, frames = 0
            let forward = glide.ahead / hypot(glide.ahead.x, glide.ahead.y)
            while steering.running != nil, frames < 1000 {
                frames += 1
                steering.tick(at: 10 + Double(frames) / 120)
                // Along the swipe, whatever the ground's shape.
                let slide = try #require(MapGlideGround(at: Host.spot, under: ground)
                    .slide(for: MapGlideGround.way(from: start, to: host.centre)))
                let heading = try #require(MapGlideGround(at: Host.spot, under: ground).slide(for: forward))
                let along = Double(slide.dx * heading.dx + slide.dy * heading.dy)
                #expect(along >= before - 1e-6, "backwards at \(turn)°")
                before = along
            }
            #expect(steering.running == nil && host.said == ["will", "did"], "over, once")
            let post = try #require(host.posts.first?.point)
            let off = MapGlideGround.way(from: host.centre, to: post)
            #expect(hypot(off.x, off.y) / host.perPoint < 1e-3, "under the reticle: \(off)")
            #expect(steering.takeArrival() == "post")
            #expect(steering.takeArrival() == nil, "told once")
        }
    }

    /// A finger landing on the glide stops the map in that very event; its
    /// rest follows on the next turn, and it arrived nowhere.
    @Test func aFingerLandingOnTheGlideStopsItAtOnce() async throws {
        let host = Host(), steering = steering(host)
        host.post("post", 166)
        steering.run(try #require(steering.released(release(700))))
        steering.tick(at: 10.05)
        let caught = host.centre
        steering.caught()
        #expect(steering.running == nil)
        steering.tick(at: 10.1)
        #expect(host.centre == caught, "still")
        #expect(host.said == ["will"], "the finger is not counted down yet")
        #expect(await settle { host.said == ["will", "did"] })
        #expect(steering.takeArrival() == nil)
    }

    /// Another move of the map's takes over: the arc is over where it stands.
    @Test func anotherMoveTakesTheMap() throws {
        let host = Host(), steering = steering(host)
        host.post("post", 166)
        steering.run(try #require(steering.released(release(700))))
        host.onMove = { steering.giveWay() }
        steering.tick(at: 10.05)
        #expect(steering.running == nil && host.said == ["will", "did"])
        #expect(steering.takeArrival() == nil)
    }

    /// The post it chose is its choice from the decision till the rest takes
    /// it, and no longer once a finger lands or another move begins — a new
    /// drag, a zoom, a flight.
    @Test func theChoiceLastsTillTheRestOrAnotherMove() async throws {
        let host = Host(), steering = steering(host)
        #expect(steering.chosen == nil)
        host.post("post", 166)
        func glide() throws { steering.run(try #require(steering.released(release(700)))) }

        try glide()
        #expect(steering.chosen == "post")
        steering.tick(at: 20)
        #expect(steering.running == nil && steering.chosen == "post", "arrived, not at rest yet")
        #expect(steering.takeArrival() == "post" && steering.chosen == nil)

        let start = MapPoint(x: 1.3e8, y: 0.9e8)
        for takes in [{ steering.caught() }, { steering.giveWay() }] {
            host.centre = start
            try glide()
            #expect(steering.chosen == "post")
            takes()
            #expect(steering.chosen == nil)
        }
        // Arrived, and a finger lands before the rest.
        host.centre = start
        try glide()
        steering.tick(at: 20)
        steering.giveWay()
        #expect(steering.chosen == nil)

        // Decided late: from the decision, not from the arc's first frame.
        host.centre = start
        host.posts = []
        host.isLaid = false
        #expect(steering.released(release(1200)) == nil && steering.chosen == nil)
        host.find("late", 110)
        steering.runNext(try #require(steering.lateDecision(at: 10.25))) { true }
        #expect(steering.chosen == "late")
    }

    /// Across the date line, the short way round.
    @Test func aGlideCrossesTheDateLine() throws {
        let host = Host(), steering = steering(host)
        host.centre = MapPoint(x: 400, y: 0.9e8)
        host.posts = [("post", MapPoint(x: WebMercator.worldSide + 400 - 166 * host.perPoint, y: 0.9e8))]
        let glide = try #require(steering.released(release(700)))
        #expect(abs(glide.arc.along - 166) < 1e-3)
    }

    // MARK: - The faces laid out

    /// The posts are asked for a screen at a time, and have no face under the
    /// chrome: a circle past an edge or on a bar is not known.
    @Test func aStopIsKnownOnlyClearOfTheEdgesAndTheChrome() {
        let run = PlacementRun(
            camera: PlacementCamera(
                zoom: 12, visible: MapRect(x: 1000, y: 2000, width: 800, height: 1600), isGlobe: false,
                isMoving: false, time: 0
            ),
            region: MapRect(x: 800, y: 1600, width: 1200, height: 2400), dataVersion: 1
        )
        let size = CGSize(width: 400, height: 800), bar = CGRect(x: 0, y: 700, width: 400, height: 100)
        #expect(run.screenPoint(MapPoint(x: 1200, y: 2600), size: size) == CGPoint(x: 100, y: 300))
        func knows(_ x: CGFloat, _ y: CGFloat) -> Bool {
            run.knows(CGPoint(x: x, y: y), within: 80, size: size, keepOut: [bar])
        }
        #expect(knows(200, 300) && knows(320, 610))
        #expect(!knows(330, 300) && !knows(450, 300), "past the right edge")
        #expect(!knows(200, 630), "on the bar")
        // Its posts known past the edges too, as far as the pass went: 100 pt
        // on each side, 200 above and below.
        func reaches(_ x: CGFloat, _ y: CGFloat) -> Bool {
            run.knows(CGPoint(x: x, y: y), within: 80, size: size, keepOut: [bar], pastEdges: true)
        }
        #expect(reaches(420, 300) && reaches(-20, 300) && reaches(200, -120))
        #expect(!reaches(425, 300) && !reaches(200, -125), "past the pass's region")
        #expect(!reaches(200, 630), "on the bar")
    }

    // MARK: - The fingers

    /// The most fingers at once, kept after they lift: the swipe of two is
    /// told from the swipe of one at its release.
    @Test func theFingerWatchKeepsTheMostFingersOfAGesture() {
        let watch = MapFingerWatch {}
        watch.fingersLanded(1)
        #expect(watch.mostAtOnce == 1)
        watch.fingersLanded(1)
        watch.fingersLifted(1)
        watch.fingersLifted(1)
        #expect(watch.mostAtOnce == 2)
        watch.fingersLanded(1)
        #expect(watch.mostAtOnce == 1, "a new touch counts afresh")
    }
}
