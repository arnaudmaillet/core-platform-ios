import CoreGraphics
import Foundation
@testable import Maps

/// A seeded generator (SplitMix64): the property tests draw from it so every
/// run, here and on CI, sees the same fields.
struct PlacementSeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }

    /// A double in 0..<1 from the top 53 bits: arithmetic only, the same on
    /// every device.
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
}

/// A camera over the flat map, as Mapbox frames it: 512-point tiles, a
/// phone-sized screen.
struct PlacementTestCamera {
    static let screen = CGSize(width: 393, height: 852)

    let centre: MapPoint
    let zoom: Double

    /// Screen points per map point at `zoom`.
    var scale: Double { 512 * exp2(zoom) / WebMercator.worldSide }

    var visible: MapRect {
        let width = Self.screen.width / scale
        let height = Self.screen.height / scale
        return MapRect(x: centre.x - width / 2, y: centre.y - height / 2, width: width, height: height)
    }

    var projection: PlacementProjection {
        let visible = visible
        return .mercator(origin: MapPoint(x: visible.minX, y: visible.minY), pointsPerMapPoint: scale)
    }

    func region(_ config: PlacementConfig = .default) -> MapRect {
        PlacementRegion.covering(visible: visible, overscan: config.overscan)
    }

    func snapshot(
        _ index: PlacementIndex, featuredID: String? = nil, previous: PlacementLayout? = nil,
        config: PlacementConfig = .default
    ) -> PlacementSnapshot {
        PlacementSnapshot(
            index: index, region: region(config), projection: projection,
            featuredID: featuredID, previous: previous, config: config
        )
    }

    func moved(by delta: CGVector) -> PlacementTestCamera {
        let moved = MapPoint(x: centre.x + delta.dx / scale, y: centre.y + delta.dy / scale)
        return PlacementTestCamera(centre: moved, zoom: zoom)
    }

    func zoomed(by step: Double) -> PlacementTestCamera {
        PlacementTestCamera(centre: centre, zoom: zoom + step)
    }
}

/// How the markers on screen changed placement across two layouts.
struct PlacementChurn {
    /// The markers on screen either layout placed.
    var counted = 0
    var appeared = 0
    var vanished = 0
    /// Changed tier.
    var resized = 0
    /// Moved more than half their radius: another slot.
    var jumped = 0
    /// Moved more than half a point and at most half their radius: the same
    /// slot, pushed off a neighbour the zoom brought closer (a glide on the
    /// springs, not a slot change).
    var nudged = 0

    /// The slot changes: shown or hidden, a tier, or another slot.
    var changed: Int { appeared + vanished + resized + jumped }
    var share: Double { counted == 0 ? 0 : Double(changed) / Double(counted) }
}

/// A placed marker as the screen shows it.
struct PlacedCircle {
    let id: String
    let x: Double
    let y: Double
    let radius: Double
}

enum PlacementFixtures {
    static let paris = MapPoint(x: 135_985_664, y: 92_330_500)
    static let france = MapPoint(x: 135_000_000, y: 92_500_000)
    static let worldCentre = MapPoint(x: WebMercator.worldSide / 2, y: WebMercator.worldSide / 2)

    /// `count` candidates around `centre`, `spread` map points either way:
    /// a third scattered evenly, the rest in `hotspots` crowds (a city's
    /// squares), with mixed classes and scores.
    static func field(
        count: Int, centre: MapPoint, spread: Double, hotspots: Int = 12, seed: UInt64
    ) -> [PlacementCandidate] {
        var random = PlacementSeededGenerator(seed: seed)
        let crowds = (0..<max(hotspots, 1)).map { _ in
            MapPoint(
                x: centre.x + (random.unit() * 2 - 1) * spread * 0.8,
                y: centre.y + (random.unit() * 2 - 1) * spread * 0.8
            )
        }
        return (0..<count).map { number in
            let anchor: MapPoint
            if number % 3 == 0 {
                anchor = MapPoint(
                    x: centre.x + (random.unit() * 2 - 1) * spread,
                    y: centre.y + (random.unit() * 2 - 1) * spread
                )
            } else {
                // Irwin–Hall: three uniforms summed, a bell without `log`.
                let crowd = crowds[Int(random.next() % UInt64(crowds.count))]
                let jitterX = (random.unit() + random.unit() + random.unit() - 1.5) * spread * 0.08
                let jitterY = (random.unit() + random.unit() + random.unit() - 1.5) * spread * 0.08
                anchor = MapPoint(x: crowd.x + jitterX, y: crowd.y + jitterY)
            }
            let roll = random.next() % 10
            let rank: PlacementClass = roll == 0 ? .friend : (roll < 4 ? .recent : .rest)
            let score = Double(random.next() % 1000)
            return PlacementCandidate(
                id: "m\(seed)-\(number)", anchor: anchor, priority: PlacementPriority(rank: rank, score: score)
            )
        }
    }

    /// The circles `layout` puts on the screen under `projection`.
    static func circles(
        _ layout: PlacementLayout, index: PlacementIndex, projection: PlacementProjection,
        config: PlacementConfig = .default
    ) -> [PlacedCircle] {
        layout.entries.compactMap { entry in
            guard let slot = index.slot(of: entry.id),
                  let point = projection.screenPoint(index.candidates[slot].anchor)
            else { return nil }
            return PlacedCircle(
                id: entry.id, x: point.x + entry.offset.dx, y: point.y + entry.offset.dy,
                radius: config.radius(of: entry.tier)
            )
        }
    }

    /// The deepest overlap between two placed circles, in points (0 when
    /// none overlaps), and the pair. A sweep on x keeps it near-linear.
    static func worstOverlap(_ circles: [PlacedCircle]) -> (depth: Double, pair: String) {
        let sorted = circles.sorted { $0.x < $1.x }
        let widest = sorted.map(\.radius).max() ?? 0
        var worst = (depth: 0.0, pair: "")
        for first in sorted.indices {
            var second = first + 1
            while second < sorted.count, sorted[second].x - sorted[first].x < sorted[first].radius + widest {
                let deltaX = sorted[second].x - sorted[first].x
                let deltaY = sorted[second].y - sorted[first].y
                let distance = (deltaX * deltaX + deltaY * deltaY).squareRoot()
                let depth = sorted[first].radius + sorted[second].radius - distance
                if depth > worst.depth { worst = (depth, "\(sorted[first].id) / \(sorted[second].id)") }
                second += 1
            }
        }
        return worst
    }

    /// How the markers' placement changed between two layouts: shown or
    /// hidden, a tier, another slot (moved past half the radius), or a nudge.
    /// Counted over the markers either layout placed whose anchor `inner`
    /// holds, so markers entering or leaving at the region's edge don't
    /// count.
    static func churn(
        from before: PlacementLayout, to after: PlacementLayout, index: PlacementIndex, inner: MapRect,
        config: PlacementConfig = .default
    ) -> PlacementChurn {
        let old = Dictionary(uniqueKeysWithValues: before.entries.map { ($0.id, $0) })
        let new = Dictionary(uniqueKeysWithValues: after.entries.map { ($0.id, $0) })
        var churn = PlacementChurn()
        for id in Set(old.keys).union(new.keys) {
            guard let slot = index.slot(of: id), inner.contains(index.candidates[slot].anchor) else { continue }
            churn.counted += 1
            guard let was = old[id], let now = new[id] else {
                if old[id] == nil { churn.appeared += 1 } else { churn.vanished += 1 }
                continue
            }
            let moved = hypot(was.offset.dx - now.offset.dx, was.offset.dy - now.offset.dy)
            if was.tier != now.tier {
                churn.resized += 1
            } else if moved > config.radius(of: now.tier) / 2 {
                churn.jumped += 1
            } else if moved > 0.5 {
                churn.nudged += 1
            }
        }
        return churn
    }

    /// The fields the churn and cost suites measure.
    enum Scene: CaseIterable {
        /// 2,000 markers over a city's centre, about 6 km across, at zoom 13.
        case denseCity
        /// 300 markers over a country, at zoom 6.
        case sparseCountry
        /// 2,000 markers over the whole world, at zoom 1.5 (the flat map).
        case worldZoom

        var camera: PlacementTestCamera {
            switch self {
            case .denseCity: PlacementTestCamera(centre: PlacementFixtures.paris, zoom: 13)
            case .sparseCountry: PlacementTestCamera(centre: PlacementFixtures.france, zoom: 6)
            case .worldZoom: PlacementTestCamera(centre: PlacementFixtures.worldCentre, zoom: 1.5)
            }
        }

        var candidates: [PlacementCandidate] {
            switch self {
            case .denseCity:
                PlacementFixtures.field(count: 2000, centre: PlacementFixtures.paris, spread: 40_000, seed: 11)
            case .sparseCountry:
                PlacementFixtures.field(
                    count: 300, centre: PlacementFixtures.france, spread: 3_000_000, hotspots: 8, seed: 12
                )
            case .worldZoom:
                PlacementFixtures.field(
                    count: 2000, centre: PlacementFixtures.worldCentre, spread: WebMercator.worldSide * 0.45,
                    hotspots: 30, seed: 13
                )
            }
        }
    }
}
