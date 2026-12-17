import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// The free map's glide (#2996, DEBUG `-map-free-nav`): where a pan let go
/// at a velocity stops, worked out as Mapbox's own inertia runs it, so the
/// post that will rest nearest the focus point is heard at the lift.
struct MapFreeNavGlideTests {
    /// Mapbox's `GestureDecelerationCameraAnimator`, frame by frame (Maps
    /// SDK 11.36): each frame of `dt` moves the map `v·dt`, then the
    /// velocity decays ×`factor^(1000·dt)`, until both axes are under
    /// 35 pt/s.
    private static func simulated(velocity: CGVector, factor: Double, frame dt: Double) -> CGVector {
        var vx = Double(velocity.dx), vy = Double(velocity.dy)
        guard max(abs(vx), abs(vy)) > 0 else { return .zero }
        let decay = pow(factor, 1000 * dt)
        var x = 0.0, y = 0.0
        for _ in 0..<1_000_000 {
            x += vx * dt
            y += vy * dt
            vx *= decay
            vy *= decay
            if max(abs(vx), abs(vy)) < 35 { break }
        }
        return CGVector(dx: x, dy: y)
    }

    private static func close(_ lhs: CGVector, _ rhs: CGVector) -> Bool {
        let tolerance = 1e-9 * max(1, Double(hypot(rhs.dx, rhs.dy)))
        return abs(Double(lhs.dx - rhs.dx)) < tolerance && abs(Double(lhs.dy - rhs.dy)) < tolerance
    }

    /// The closed form is Mapbox's run, frame by frame: at its own 0.998
    /// and the free map's 0.996, at 60 and 120 Hz, fast and slow releases,
    /// a release already under the stop speed moving one frame.
    @Test func theTravelIsMapboxsInertiaRunFrameByFrame() {
        let velocities = [
            CGVector(dx: 1200, dy: -400), CGVector(dx: -3000, dy: 0), CGVector(dx: 0, dy: 800),
            CGVector(dx: -250, dy: 1900), CGVector(dx: 20, dy: -10), CGVector(dx: 36, dy: 5),
        ]
        for factor in [0.998, Double(MapFreeNav.glideDeceleration)] {
            for frame in [1.0 / 60, 1.0 / 120] {
                for velocity in velocities {
                    let travel = MapFreeNavGlide.travel(velocity: velocity, factor: factor, frame: frame)
                    let expected = Self.simulated(velocity: velocity, factor: factor, frame: frame)
                    #expect(Self.close(travel, expected), "\(velocity) ×\(factor) @\(frame): \(travel), \(expected)")
                }
            }
        }
    }

    /// A release with no velocity goes nowhere; nor does one the inertia
    /// could not run (no decay, or no frame).
    @Test func noVelocityMeansNoTravel() {
        #expect(MapFreeNavGlide.travel(velocity: .zero, factor: 0.996, frame: 1.0 / 60) == .zero)
        let fling = CGVector(dx: 900, dy: 300)
        #expect(MapFreeNavGlide.travel(velocity: fling, factor: 1, frame: 1.0 / 60) == .zero)
        #expect(MapFreeNavGlide.travel(velocity: fling, factor: 0.996, frame: 0) == .zero)
    }

    /// The glide carries the map the way the finger let it go: the same
    /// direction, the same sign on each axis.
    @Test func theTravelKeepsTheReleasesDirection() {
        for velocity in [CGVector(dx: 900, dy: -300), CGVector(dx: -150, dy: -1500), CGVector(dx: -700, dy: 0)] {
            let travel = MapFreeNavGlide.travel(velocity: velocity, factor: 0.996, frame: 1.0 / 60)
            #expect(abs(Double(travel.dx * velocity.dy - travel.dy * velocity.dx)) < 1e-6, "parallel: \(travel)")
            #expect(travel.dx * velocity.dx >= 0 && travel.dy * velocity.dy >= 0, "same way: \(travel)")
            #expect(hypot(travel.dx, travel.dy) > 0)
        }
    }

    /// A faster release goes farther, and the free map's 0.996 glide is
    /// about half Mapbox's 0.998 one.
    @Test func aFasterReleaseGoesFartherAndTheFreeGlideIsShorter() {
        let frame = 1.0 / 60
        let slow = MapFreeNavGlide.travel(velocity: CGVector(dx: 600, dy: 0), factor: 0.996, frame: frame)
        let fast = MapFreeNavGlide.travel(velocity: CGVector(dx: 1800, dy: 0), factor: 0.996, frame: frame)
        #expect(fast.dx > slow.dx && slow.dx > 0)
        let mapbox = MapFreeNavGlide.travel(velocity: CGVector(dx: 1800, dy: 0), factor: 0.998, frame: frame)
        let share = fast.dx / mapbox.dx
        #expect(share > 0.45 && share < 0.55, "free / Mapbox: \(share)")
    }

    /// As the frame shrinks, the travel tends to the continuous glide,
    /// `v·(1 − 35/|v|max)/λ`, `λ = −1000·ln(factor)`.
    @Test func theTravelTendsToTheContinuousGlide() {
        let velocity = CGVector(dx: 1500, dy: -500), factor = 0.996
        let travel = MapFreeNavGlide.travel(velocity: velocity, factor: factor, frame: 1e-4)
        let rate = -1000 * log(factor)
        let continuous = 1500 * (1 - 35.0 / 1500) / rate
        #expect(abs(Double(travel.dx) - continuous) / continuous < 0.01, "\(travel.dx) vs \(continuous)")
    }
}
