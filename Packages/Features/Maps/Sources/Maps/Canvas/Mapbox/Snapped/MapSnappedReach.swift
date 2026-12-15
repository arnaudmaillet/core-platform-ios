import CoreGraphics
import Foundation

// Snapped navigation's reach (#2803, the owner 2026-12-09): a swipe towards
// an edge with no post that way, on the screen or just off it, no longer
// turns a page and leaves the map free: the map asks for the posts farther
// that way, picks the nearest in the swipe's cone, and the camera backs out
// and glides in one move till it is in view, the halo landing on it. Nothing
// that way on the whole map: the map rebounds. This file is the pure half:
// the geography, the pick and the probes. The navigator runs it.

enum MapSnappedReach {
    /// A point on the globe, in degrees.
    struct Point: Equatable, Sendable {
        let latitude: Double
        let longitude: Double
    }

    /// A post the probe found, where it stands; `id` is the post's.
    struct Post: Equatable, Sendable {
        let id: String
        let point: Point
    }

    /// What a reach starts from: the focused post (else the camera's
    /// centre), the swipe as a compass bearing, and the regions to ask for,
    /// nearest first.
    struct Field: Equatable {
        let origin: Point
        let bearing: Double
        let probes: [MapViewport]
    }

    // MARK: - Geography

    /// The step's direction on the screen as a compass bearing (0 north,
    /// clockwise), the camera turned by `cameraBearing`.
    static func bearing(of direction: CGVector, cameraBearing: Double) -> Double {
        let screen = atan2(Double(direction.dx), Double(-direction.dy)) * 180 / .pi
        return normalised(screen + cameraBearing)
    }

    /// The great-circle distance from `a` to `b`, in metres.
    static func distance(from a: Point, to b: Point) -> Double {
        let lat1 = radians(a.latitude), lat2 = radians(b.latitude)
        let dLat = lat2 - lat1, dLon = radians(b.longitude - a.longitude)
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * 6_371_000 * asin(min(1, sqrt(h)))
    }

    /// The initial bearing from `a` to `b`, degrees clockwise from north.
    static func initialBearing(from a: Point, to b: Point) -> Double {
        let lat1 = radians(a.latitude), lat2 = radians(b.latitude)
        let dLon = radians(b.longitude - a.longitude)
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        return normalised(atan2(y, x) * 180 / .pi)
    }

    /// Half the globe's circumference, in metres: the antipode's distance.
    static let halfTurn = Double.pi * 6_371_000

    /// Whether `point` faces the camera looking down on `centre`: within
    /// `arc` degrees of it. Past that it is behind the globe — where Mapbox
    /// may still project it onto the screen, through the globe (the owner
    /// 2026-12-09: Paris, behind the antipode, counted as on the screen).
    static func isOnNearSide(_ point: Point, of centre: Point, arc: Double = 80) -> Bool {
        distance(from: centre, to: point) < halfTurn * arc / 180
    }

    /// Whether the camera can hold `a` and `b` together: within a quarter
    /// turn of each other. Farther, the flight goes to `b` alone.
    static func fitTogether(_ a: Point, _ b: Point) -> Bool {
        distance(from: a, to: b) < halfTurn / 2
    }

    // MARK: - The camera's way round

    // A camera ease runs the raw longitude: from -170° to 120° it crosses
    // the Atlantic, not the Pacific (the owner 2026-12-09). Every move is
    // sent the short way round. Only a half turn exactly — the antipode —
    // has two ways (the owner 2026-12-09): there the swipe chooses.

    /// The arithmetic's slack on a half turn, in degrees.
    static let tieTolerance = 1e-6

    /// Whether `b` is a half turn of longitude from `a`: east and west are
    /// as short (the antipode; or across a pole, which the camera's
    /// longitude cannot take).
    static func isTie(_ a: Point, _ b: Point) -> Bool {
        abs(abs(unwrapped(b.longitude, near: a.longitude) - a.longitude) - 180) <= tieTolerance
    }

    /// `target` unwrapped the short way from `start`; a half turn goes east
    /// if `eastOnTie`, else west.
    static func shortWay(to target: Double, from start: Double, eastOnTie: Bool) -> Double {
        let value = unwrapped(target, near: start)
        guard abs(abs(value - start) - 180) <= tieTolerance else { return value }
        return way(to: value, from: start, eastward: eastOnTie)
    }

    /// `target` unwrapped so that `start` reaches it going east, or west.
    static func way(to target: Double, from start: Double, eastward: Bool) -> Double {
        var value = unwrapped(target, near: start)
        if eastward, value < start { value += 360 }
        if !eastward, value > start { value -= 360 }
        return value
    }

    /// Whether a compass bearing points east (below 180°) — a half turn's
    /// way.
    static func isEastward(_ bearing: Double) -> Bool {
        normalised(bearing) < 180
    }

    /// The longitude to fly to `target` at: the short way round from
    /// `origin`; the antipode, the swipe's way.
    static func flightLongitude(to target: Point, from origin: Point, bearing: Double) -> Double {
        shortWay(to: target.longitude, from: origin.longitude, eastOnTie: isEastward(bearing))
    }

    /// `longitude` moved by whole turns to within 180° of `origin`: a camera
    /// fit then goes the short way round the antimeridian.
    static func unwrapped(_ longitude: Double, near origin: Double) -> Double {
        var value = longitude
        while value - origin > 180 { value -= 360 }
        while value - origin < -180 { value += 360 }
        return value
    }

    // MARK: - The pick

    /// The post to reach from `origin` along `bearing`: within the first
    /// cone, else the wider ones, the lowest `distance × (1 + w × angle)` —
    /// the screen pick's rule (`MapSnappedPick`), on the globe. Every cone
    /// empty: nil — or, `anyWay` (#2923, revision 2: the flick always finds
    /// a post), the post closest to `bearing` whatever its angle, the
    /// nearest of those equally close; nil only with no post at all.
    static func pick(
        from origin: Point, bearing: Double, among posts: [Post], tuning: MapSnappedNavTuning = .standard,
        anyWay: Bool = false
    ) -> Post? {
        let measured: [(post: Post, distance: Double, off: Double)] = posts.compactMap { post in
            let distance = distance(from: origin, to: post.point)
            guard distance > 1 else { return nil }
            // By the antipode every bearing leads there: no angle.
            let off = distance > halfTurn - tuning.antipodeSlack
                ? 0 : abs(normalised(initialBearing(from: origin, to: post.point) - bearing + 180) - 180)
            return (post, distance, off)
        }
        for cone in tuning.cones {
            var best: (post: Post, score: Double)?
            for entry in measured where entry.off <= cone {
                let score = entry.distance * (1 + tuning.angleWeight * radians(entry.off))
                if best.map({ score < $0.score }) ?? true { best = (entry.post, score) }
            }
            if let best { return best.post }
        }
        guard anyWay else { return nil }
        return measured.min { ($0.off, $0.distance) < ($1.off, $1.distance) }?.post
    }

    // MARK: - The probes

    /// The regions to ask for, nearest first: the view grown `reachGrowth`
    /// times round `origin`, again and again while narrower than the world,
    /// then the world. A wide region comes back sparse (the server keeps a
    /// few posts per cell): asked for at once, the world's nearest post that
    /// way was a country off (the owner 2026-12-09, Paris to Lisbon).
    static func probes(
        around origin: Point, latitudeSpan: Double, longitudeSpan: Double, tuning: MapSnappedNavTuning = .standard
    ) -> [MapViewport] {
        guard longitudeSpan.isFinite, latitudeSpan.isFinite, longitudeSpan > 0, tuning.reachGrowth > 1 else {
            return [.world]
        }
        var probes: [MapViewport] = []
        var scale = tuning.reachGrowth
        while longitudeSpan * scale < 360 {
            probes.append(MapViewport.make(
                centerLat: origin.latitude, centerLng: origin.longitude,
                latitudeSpan: min(180, latitudeSpan * scale), longitudeSpan: longitudeSpan * scale
            ))
            scale *= tuning.reachGrowth
        }
        return probes + [.world]
    }

    // MARK: - Helpers

    private static func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }

    private static func normalised(_ degrees: Double) -> Double {
        let value = degrees.truncatingRemainder(dividingBy: 360)
        return value < 0 ? value + 360 : value
    }
}
