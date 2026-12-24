import CoreGraphics
import Foundation
@testable import Maps

/// Cities on a flat map where one map point is one screen point at scale 1:
/// what the rings' tests (#3161) lay out and read back.
struct PlacementRingField {
    struct City {
        let id: String
        var x: Double
        var y: Double
        /// What the server counts there.
        var posts: Int
        /// How many posts are in hand, and how many people posted them.
        var loaded = 6
        var authors = 6
    }

    /// A post its author has just published in a city, above all others.
    struct Published {
        let id: String
        let city: String
        var author = "me"
        var score = PlacementPriority.takesSeatScore
    }

    var cities: [City]
    var published: [Published] = []
    /// The posts far from any city, by id.
    var lone: [String: CGPoint] = [:]
    var shape: (Int) -> PlacementShape = { _ in .circle }
    /// The screen's origin on the map, and its scale: a pan, a zoom.
    var origin = CGPoint.zero
    var scale = 1.0
    var land: PlacementRings.Land?
    static let config: PlacementConfig = .map

    /// `shape`s of a badged map: circles and squares, two by two.
    static func badged(_ number: Int) -> PlacementShape {
        var shape = number % 4 < 2 ? PlacementShape.circle : MapFaceShape.square.outline
        shape.isBadged = true
        return shape
    }

    func candidates() -> [PlacementCandidate] {
        var all: [PlacementCandidate] = []
        for city in cities {
            for number in 0..<city.loaded {
                var candidate = PlacementCandidate(
                    id: "\(city.id)-\(number)", anchor: MapPoint(x: city.x, y: city.y),
                    priority: PlacementPriority(rank: .rest, score: Double(1_000 - number)), shape: shape(number)
                )
                candidate.place = city.id
                candidate.author = "\(city.id)-author-\(number % max(city.authors, 1))"
                all.append(candidate)
            }
        }
        for post in published {
            guard let city = cities.first(where: { $0.id == post.city }) else { continue }
            var candidate = PlacementCandidate(
                id: post.id, anchor: MapPoint(x: city.x, y: city.y),
                priority: PlacementPriority(rank: .rest, score: post.score)
            )
            candidate.place = city.id
            candidate.author = post.author
            all.append(candidate)
        }
        for (number, post) in lone.sorted(by: { $0.key < $1.key }).enumerated() {
            all.append(PlacementCandidate(
                id: post.key, anchor: MapPoint(x: post.value.x, y: post.value.y),
                priority: PlacementPriority(rank: .rest, score: 10), shape: shape(number)
            ))
        }
        return all
    }

    func rings(_ memory: PlacementRings.Memory = .empty) -> PlacementRings {
        PlacementRings(
            places: cities.map { PlacementRings.Place(id: $0.id, centre: MapPoint(x: $0.x, y: $0.y), posts: $0.posts) },
            memory: memory, land: land
        )
    }

    var projection: PlacementProjection {
        .mercator(origin: MapPoint(x: Double(origin.x), y: Double(origin.y)), pointsPerMapPoint: scale)
    }

    func layouts(
        after previous: PlacementLayout? = nil, focus: String? = nil, rings: PlacementRings? = nil
    ) -> PlacementRoomLayouts {
        PlacementEngine.layouts(PlacementSnapshot(
            index: PlacementIndex(candidates()), region: .world, projection: projection,
            topIDs: focus.map { [$0] } ?? [], previous: previous, config: Self.config,
            rings: rings ?? self.rings(previous?.ringMemory ?? .empty)
        ))
    }

    func layout(after previous: PlacementLayout? = nil) -> PlacementLayout {
        layouts(after: previous).shown
    }

    /// Where a point of the map is on the screen.
    func onScreen(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: (x - Double(origin.x)) * scale, y: (y - Double(origin.y)) * scale)
    }

    /// A marker as drawn.
    struct Drawn {
        let id: String
        let city: String?
        let centre: CGPoint
        let outline: PlacementFlower.Outline
        /// Its badge: a disc below its centre. Nil: none.
        let badge: (centre: CGPoint, radius: Double)?
        let isDot: Bool
    }

    func drawn(_ layout: PlacementLayout) -> [Drawn] {
        let index = PlacementIndex(candidates())
        return layout.entries.compactMap { entry in
            guard let slot = index.slot(of: entry.id) else { return nil }
            let candidate = index.candidates[slot]
            let at = onScreen(candidate.anchor.x, candidate.anchor.y)
            let centre = CGPoint(x: at.x + entry.offset.dx, y: at.y + entry.offset.dy)
            let radius = entry.diameter.map { $0 / 2 } ?? Self.config.radius(of: entry.tier, shape: candidate.shape)
            let corner = entry.tier.isFace ? radius * candidate.shape.corner : radius
            let mark = candidate.shape.markDiameter(at: entry.tier, faceDiameter: 2 * radius)
            let hangs = MapFaceMark.centreOffset(halfHeight: radius, diameter: mark)
            let below = CGPoint(x: centre.x, y: centre.y + hangs)
            return Drawn(
                id: entry.id, city: candidate.place, centre: centre,
                outline: PlacementFlower.Outline(halfWidth: radius, halfHeight: radius, corner: corner),
                badge: mark > 0 ? (below, mark / 2) : nil, isDot: !entry.tier.isFace
            )
        }
    }

    static func distance(_ one: CGPoint, _ other: CGPoint) -> Double {
        Double(hypot(one.x - other.x, one.y - other.y))
    }

    /// The least gap between two markers, badges included: under 0, one
    /// covers the other.
    static func gap(_ one: Drawn, _ other: Drawn) -> Double {
        func between(_ first: PlacementFlower.Outline, _ at: CGPoint, _ second: PlacementFlower.Outline, _ to: CGPoint)
            -> Double {
            PlacementFlower.gap(first, at: CGVector(dx: at.x, dy: at.y), second, at: CGVector(dx: to.x, dy: to.y))
        }
        var least = between(one.outline, one.centre, other.outline, other.centre)
        if let badge = one.badge {
            least = min(least, between(.circle(badge.radius), badge.centre, other.outline, other.centre))
        }
        if let badge = other.badge {
            least = min(least, between(one.outline, one.centre, .circle(badge.radius), badge.centre))
        }
        if let first = one.badge, let second = other.badge {
            least = min(least, between(.circle(first.radius), first.centre, .circle(second.radius), second.centre))
        }
        return least
    }

    /// The state each city is in, read from what is drawn.
    func states(_ layout: PlacementLayout) -> [String: PlacementRings.State] {
        var states: [String: PlacementRings.State] = [:]
        let drawn = drawn(layout)
        for city in cities {
            let own = drawn.filter { $0.city == city.id }
            states[city.id] = own.isEmpty ? .hidden : own.count > 1 ? .ring : own[0].isDot ? .dot : .face
        }
        return states
    }
}
