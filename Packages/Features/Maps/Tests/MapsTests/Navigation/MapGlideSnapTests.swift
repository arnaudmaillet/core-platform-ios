import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// Which post a glide curves onto (#3213): the circle round the predicted
/// stop, the turn, the choice.
struct MapGlideSnapTests {
    /// A round face 48 pt across, `ahead` and `aside` points from the focus
    /// spot for a swipe that slides the map to the right.
    private func face(_ id: String, _ ahead: CGFloat, _ aside: CGFloat = 0) -> MapGlideSnap.Face {
        MapGlideSnap.Face(id: id, travel: CGVector(dx: ahead, dy: aside), outline: .circle(radius: 24))
    }

    private func pick(_ travel: CGFloat, _ faces: [MapGlideSnap.Face]) -> String? {
        let free = CGVector(dx: travel, dy: 0)
        return MapGlideSnap.pick(free: free, heading: CGVector(dx: 1, dy: 0), among: faces)?.id
    }

    private func close(_ lhs: CGFloat, _ rhs: CGFloat) -> Bool { abs(lhs - rhs) < 1e-6 }

    /// The owner's numbers: 50 pt on a brief swipe, 70 pt from 200 pt of
    /// glide, on a line between them.
    @Test func theCircleGrowsFromABriefSwipeToALongOne() {
        #expect(close(MapGlideSnap.radius(travel: 50), 55))
        #expect(close(MapGlideSnap.radius(travel: 100), 60))
        #expect(close(MapGlideSnap.radius(travel: 200), 70))
        #expect(close(MapGlideSnap.radius(travel: 900), 70), "no farther")
    }

    /// A slow finger is aiming: the circle fades out along a ramp, whole
    /// from 41 pt of glide, gone at 16.
    @Test func theCircleFadesOutOnAVeryShortGlide() {
        #expect(close(MapGlideSnap.radius(travel: 41), 54.1))
        #expect(close(MapGlideSnap.radius(travel: 28.5), (50 + 20 * 28.5 / 200) / 2), "half way down the ramp")
        #expect(MapGlideSnap.radius(travel: 16) == 0 && MapGlideSnap.radius(travel: 0) == 0)
        #expect(pick(16, [face("under", 16)]) == nil, "gone: not even a post right under the stop")
        #expect(pick(20, [face("under", 20)]) == "under")
    }

    @Test func theTurnTightensFromABriefSwipeToALongOne() {
        #expect(MapGlideSnap.maxTurn(travel: 0) == 40)
        #expect(MapGlideSnap.maxTurn(travel: 100) == 32.5)
        #expect(MapGlideSnap.maxTurn(travel: 200) == 25)
        #expect(MapGlideSnap.maxTurn(travel: 700) == 25)
    }

    /// The edge of the face counts, not its centre: 60 pt of circle and 24 of
    /// face, 84 pt from the stop at 100.
    @Test func aPostCountsOnceItsEdgeTouchesTheCircle() {
        #expect(pick(100, [face("in", 183.5)]) == "in")
        #expect(pick(100, [face("out", 184.5)]) == nil)
        #expect(pick(100, [face("near", 16.5)]) == "near", "before the stop too")
        #expect(pick(100, [face("short", 15.5)]) == nil)
    }

    /// Among those that count, the centre nearest the predicted stop, however
    /// the faces are listed.
    @Test func theNearestToThePredictedStopWins() {
        let faces = [face("far", 150), face("nearest", 90, 10), face("near", 70)]
        #expect(pick(100, faces) == "nearest")
        #expect(pick(100, faces.reversed()) == "nearest")
    }

    /// The face is measured where it is drawn, aside from its true point when
    /// its neighbours pushed it.
    @Test func aPushedFaceIsMeasuredWhereItIsDrawn() {
        var pushed = face("pushed", 190)
        #expect(pick(100, [pushed]) == nil)
        pushed.offset = CGVector(dx: 20, dy: 0)
        #expect(pick(100, [pushed]) == "pushed", "drawn 20 pt nearer the stop")
    }

    @Test func aPostBehindTheStartIsIgnored() {
        #expect(pick(30, [face("behind", -5)]) == nil)
        #expect(pick(30, [face("here", 0)]) == nil)
        #expect(pick(30, [face("ahead", 5)]) == "ahead")
    }

    /// 32.5° at 100 pt of glide: tan 32° × 90 is 56, tan 33° × 90 is 58.
    @Test func aPostTooSharpATurnAwayIsIgnored() {
        #expect(pick(100, [face("within", 90, 56)]) == "within")
        #expect(pick(100, [face("within", 90, -56)]) == "within", "to either side")
        #expect(pick(100, [face("sharp", 90, 59)]) == nil)
        #expect(pick(100, [face("sharp", 90, 59), face("wide", 170)]) == "wide", "the next one that may")
    }

    @Test func noPostLeavesTheGlideFree() {
        #expect(pick(100, []) == nil)
        #expect(pick(100, [face("far", 400), face("side", 100, 200)]) == nil)
    }
}

/// The arc onto a post (#3213), sampled at a 120 Hz iPhone's frames.
struct MapGlideArcTests {
    /// Every glide the rule can ask for: the releases from an aiming finger
    /// to a hard fling, the posts all over the circle.
    private static let arcs: [MapGlideArc] = {
        let heading = CGVector(dx: 1, dy: 0)
        var arcs: [MapGlideArc] = []
        for speed in stride(from: 100.0, through: 3000, by: 50) {
            let free = MapFreeNavGlide.travel(
                velocity: CGVector(dx: speed, dy: 0), factor: Double(MapFreeNav.glideDeceleration), frame: 1.0 / 120
            )
            for ahead in stride(from: free.dx - 95, through: free.dx + 95, by: 9.5) {
                for aside in stride(from: CGFloat(-95), through: 95, by: 19) {
                    let face = MapGlideSnap.Face(
                        id: "post", travel: CGVector(dx: ahead, dy: aside), outline: .circle(radius: 24)
                    )
                    guard MapGlideSnap.pick(free: free, heading: heading, among: [face]) != nil,
                          let arc = MapGlideArc(speed: speed, along: Double(ahead), side: Double(aside))
                    else { continue }
                    arcs.append(arc)
                }
            }
        }
        return arcs
    }()

    private static let frame = 1.0 / 120

    /// The map leaves as the finger left it: the same speed, straight ahead.
    /// The next instant differs only by the braking.
    @Test func itLeavesAtTheFingersSpeedAndDirection() {
        #expect(Self.arcs.count > 1000, "the sweep covers something: \(Self.arcs.count)")
        for arc in Self.arcs {
            let instant = arc.duration * 1e-5
            let first = arc.travelled(at: instant)
            #expect(abs(first.along / instant - arc.speed) / arc.speed < 1e-3, "\(arc)")
            #expect(abs(first.side) <= first.along * 1e-3, "straight: \(arc)")
        }
    }

    /// The first frame goes no farther than the finger would have, and never
    /// jumps aside.
    @Test func theFirstFrameHasNoJump() {
        for arc in Self.arcs {
            let first = arc.travelled(at: Self.frame)
            #expect(first.along > 0 && first.along <= arc.speed * Self.frame + 1e-9, "\(arc)")
            #expect(abs(first.side) <= abs(arc.side) + 1e-9)
        }
    }

    /// It never goes backwards along the swipe, and only slows down: no
    /// frame is longer than the one before.
    @Test func itOnlyEverSlowsDownAndNeverGoesBack() {
        for arc in Self.arcs {
            var before = (along: 0.0, side: 0.0), longest = Double.infinity
            var goesBack = false, speedsUp = false
            for index in 1...Int(arc.duration / Self.frame) + 2 {
                let now = arc.travelled(at: Double(index) * Self.frame)
                let step = hypot(now.along - before.along, now.side - before.side)
                goesBack = goesBack || now.along < before.along
                speedsUp = speedsUp || step > longest + 1e-9
                before = now
                longest = step
            }
            #expect(!goesBack && !speedsUp, "backwards \(goesBack), faster \(speedsUp): \(arc)")
            #expect(before.along == arc.along && before.side == arc.side, "ends on the post: \(arc)")
        }
    }

    /// It arrives as today's glide stops, at 35 pt/s, not in a crawl.
    @Test func itArrivesAtTheSpeedAGlideStopsAt() throws {
        let arc = try #require(MapGlideArc(speed: 800, along: 240, side: 60))
        let last = arc.travelled(at: arc.duration - 1e-5)
        #expect(abs((arc.along - last.along) / 1e-5 - 35) < 0.1)
        #expect(abs(last.side - arc.side) < 1e-2)
    }

    /// Its own rate at the free glide's own stop: the same glide.
    @Test func aPostOnTheFreeStopChangesNothing() throws {
        let rate = -1000 * log(Double(MapFreeNav.glideDeceleration)), speed = 700.0
        let arc = try #require(MapGlideArc(speed: speed, along: (speed - 35) / rate, side: 0))
        #expect(abs(try #require(arc.rate) - rate) < 1e-9)
    }

    @Test func thereIsNoArcToAPostBehindNorForAMapAlreadyStopped() {
        #expect(MapGlideArc(speed: 500, along: 0, side: 10) == nil)
        #expect(MapGlideArc(speed: 500, along: -20, side: 0) == nil)
        #expect(MapGlideArc(speed: 35, along: 20, side: 0) == nil)
    }
}
