import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// A short, brisk swipe goes to the first post in its direction (#3235).
struct MapGlideRingTests {
    /// The free map, seen from the focus spot.
    private static let map = CGRect(x: -200, y: -350, width: 400, height: 700)

    /// A post whose true point stands `x`, `y` points from the focus spot.
    private func post(_ id: String, _ x: CGFloat, _ y: CGFloat) -> MapGlideSnap.Face {
        MapGlideSnap.Face(id: id, travel: CGVector(dx: -x, dy: -y), outline: .circle(radius: 24))
    }

    /// The finger pulls the map left, a glide of `stop` points: the posts to
    /// the right come.
    private func pick(_ stop: CGFloat, among posts: [MapGlideSnap.Face]) -> String? {
        MapGlideRing.pick(
            free: CGVector(dx: -stop, dy: 0), heading: CGVector(dx: -600, dy: 0), visible: Self.map, among: posts
        )?.id
    }

    @Test func onlyAGlideStoppingInTheRingIsAShortSwipe() {
        let far = [post("far", 190, 10)]
        #expect(pick(39, among: far) == nil, "a finger that held the map")
        #expect(pick(40, among: far) == "far")
        #expect(pick(180, among: far) == "far")
        #expect(pick(181, among: far) == nil, "a big swipe")
        #expect(pick(100, among: []) == nil)
    }

    @Test func itGoesToTheFirstPostThatWay() {
        #expect(pick(100, among: [post("second", 170, 0), post("first", 90, 5)]) == "first")
        #expect(pick(100, among: [post("aside", 80, 40), post("straight", 95, 0)]) == "straight")
        #expect(pick(100, among: [post("the one it is on", 20, 5), post("next", 120, 0)]) == "next")
    }

    @Test func aPostAsideBehindOrOffTheScreenIsNotThatWay() {
        #expect(pick(100, among: [post("at 34°", 100, 67)]) == "at 34°")
        #expect(pick(100, among: [post("at 36°", 100, 73)]) == nil)
        #expect(pick(100, among: [post("behind", -90, 0), post("above", 0, -100)]) == nil)
        #expect(pick(100, among: [post("off the screen", 201, 0)]) == nil)
        // Its face counts, not its true point.
        var drifted = post("face on the screen", 210, 0)
        drifted.offset = CGVector(dx: -20, dy: 0)
        #expect(pick(100, among: [drifted]) == "face on the screen")
    }

    /// The brisk arc, for every swipe the ring can take and far beyond: from
    /// the finger's speed, never back, onto the post, in about half a second.
    @Test func theBriskArcLeavesWithTheFingerAndNeverGoesBack() throws {
        for speed in stride(from: 150.0, through: 1_200, by: 50) {
            for along in stride(from: 25.0, through: 700, by: 25) {
                let arc = try #require(MapGlideArc(brisk: speed, along: along, side: along / 2))
                #expect(arc.duration > 0 && arc.duration <= 0.52 + 1e-9)
                let instant = arc.duration * 1e-5, first = arc.travelled(at: instant)
                #expect(abs(first.along / instant - speed) / speed < 1e-3, "\(arc)")
                #expect(abs(first.side) <= first.along * 1e-3, "straight: \(arc)")
                var before = 0.0, goesBack = false
                for step in 1...120 {
                    let now = arc.travelled(at: arc.duration * Double(step) / 120).along
                    goesBack = goesBack || now < before - 1e-9
                    before = now
                }
                #expect(!goesBack && before == along, "\(arc)")
                let end = arc.travelled(at: arc.duration - 1e-6)
                #expect(abs(end.along - along) < 1e-3 && abs(end.side - along / 2) < 1e-3, "no jump at the end: \(arc)")
            }
        }
        #expect(MapGlideArc(brisk: 500, along: 0, side: 10) == nil)
        #expect(MapGlideArc(brisk: 500, along: -20, side: 0) == nil)
    }
}
