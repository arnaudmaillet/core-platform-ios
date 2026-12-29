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
                under: { Self.ground(under: $0, centre: centre, perPoint: perPoint, tilt: tilt) }
            )
        }

        func glideFacesAreLaid(within radius: CGFloat, of stop: MapPoint) -> Bool {
            return isLaid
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

    @Test func withNoPostNearItsStopAGlideStaysFree() {
        let host = Host(), steering = steering(host)
        host.post("far", 500)
        #expect(steering.released(release(700)) == nil)
        #expect(steering.slowed(at: 11) == nil, "decided: free")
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
        #expect(steering.slowed(at: 10.4) == nil, "one decision a glide")
    }

    /// A fling whose stop is not laid out waits for its glide to slow, then
    /// decides once, from the speed and the travel it has left.
    @Test func aFlingWithNoFacesLaidIsDecidedOnceItSlows() throws {
        let host = Host(), steering = steering(host)
        host.isLaid = false
        #expect(steering.released(release(2400)) == nil)
        // 0.4 s on, at 2,400 × 0.996^400 ≈ 483 pt/s.
        let lift = release(2400)
        let left = lift.velocity(at: 10.4).dx
        #expect(left > 470 && left < 500)
        host.post("post", 130)
        let glide = try #require(steering.slowed(at: 10.4))
        #expect(glide.id == "post" && glide.start == 10.4)
        #expect(abs(glide.arc.speed - Double(left)) < 1e-3, "the speed the map has then")
        #expect(steering.slowed(at: 10.5) == nil, "once")
    }

    /// A release already under the speed a glide is heard at never waits.
    @Test func aSlowReleaseIsDecidedAtTheLift() {
        let host = Host(), steering = steering(host)
        host.isLaid = false
        host.post("post", 100)
        #expect(steering.released(release(450))?.id == "post")
        #expect(!steering.awaitsSlowdown && steering.slowed(at: 10.1) == nil)
    }

    /// A gentler swipe toward a stop past the screen's edge, where no post
    /// was asked for, waits as a fling does.
    @Test func aSwipePastTheKnownPostsWaitsToo() {
        let host = Host(), steering = steering(host)
        host.isLaid = false
        #expect(steering.released(release(1200)) == nil && steering.awaitsSlowdown)
        host.post("post", 110)
        #expect(steering.slowed(at: 10.25)?.id == "post")
        #expect(!steering.awaitsSlowdown)
    }

    /// A finger landing before the late decision, or between it and its arc:
    /// nothing starts after it.
    @Test func aFingerLandingBeforeTheLateDecisionLeavesNothingToStart() async throws {
        let host = Host(), steering = steering(host)
        host.isLaid = false
        #expect(steering.released(release(1200)) == nil && steering.awaitsSlowdown)
        steering.caught()
        #expect(!steering.awaitsSlowdown && steering.slowed(at: 10.25) == nil)

        #expect(steering.released(release(1200)) == nil && steering.awaitsSlowdown)
        host.post("post", 110)
        steering.runNext(try #require(steering.slowed(at: 10.25))) { true }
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
        host.post("post", 110)
        let late = try #require(steering.slowed(at: 10.25))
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
        #expect(!steering.awaitsSlowdown)
    }

    /// A new gesture forgets what the last fling was waiting for.
    @Test func aNewReleaseForgetsTheLastFling() {
        let host = Host(), steering = steering(host)
        host.isLaid = false
        #expect(steering.released(release(2400)) == nil)
        #expect(steering.released(release(120, at: 11)) == nil)
        host.post("post", 100)
        #expect(steering.slowed(at: 11.1) == nil)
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
