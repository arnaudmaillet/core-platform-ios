import Foundation

// The packed markers' placement engine (epic #2607, step 8): which markers
// show, at what size, and where. Engine-neutral and drawing-free: no UIKit,
// no Mapbox. Step 9's renderer reads its output.

/// A marker's size on screen. Ordered from the largest face to the dot.
///
/// The three top tiers are the three most popular faces in view (#2637,
/// `PlacementTopThree`, the packed faces' default since #2645): above the
/// large face, by rank.
/// Their raw values are negative so the others keep theirs (the golden
/// fingerprint, `PlacementDeterminismTests`, reads them).
enum PlacementTier: Int, Sendable, CaseIterable, Comparable {
    case topFirst = -3
    case topSecond = -2
    case topThird = -1
    case large = 0
    case medium
    case small
    /// A hollow dot: the marker that did not fit as a face.
    case dot

    /// The top tiers, by rank.
    static let tops: [PlacementTier] = [.topFirst, .topSecond, .topThird]

    /// Whether this tier draws a face (as opposed to a dot).
    var isFace: Bool { self != .dot }

    /// Whether this is one of the three most popular faces' tiers.
    var isTop: Bool { rawValue < PlacementTier.large.rawValue }

    /// The tier's position in `allCases`, from 0: an array index.
    var ordinal: Int { rawValue - PlacementTier.topFirst.rawValue }

    /// The next tier down, nil past the dot. A top face that does not fit
    /// at its rank's size is a large face, not the next rank's size: the
    /// ranks stay graded.
    var demoted: PlacementTier? {
        switch self {
        case .topFirst, .topSecond, .topThird: .large
        case .large: .medium
        case .medium: .small
        case .small: .dot
        case .dot: nil
        }
    }

    static func < (lhs: PlacementTier, rhs: PlacementTier) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Who a marker is to the viewer, in priority order: friends first, then
/// recent posts, then the rest. The top three outrank all three classes;
/// they are named per pass (`PlacementSnapshot.topIDs`), since the pick
/// changes while the data does not.
enum PlacementClass: Int, Sendable, CaseIterable, Comparable {
    case friend
    case recent
    case rest

    static func < (lhs: PlacementClass, rhs: PlacementClass) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// The placement's tunables. The defaults are the owner's (#2607, "The
/// owner's choices"); every number is a value here so the debug dashboard can
/// tune it before step 9 lands.
struct PlacementConfig: Sendable, Equatable {
    /// Each tier's diameter, in screen points: large 48, medium 32, small 24,
    /// dot 8.
    var largeDiameter: Double = 48
    var mediumDiameter: Double = 32
    var smallDiameter: Double = 24
    var dotDiameter: Double = 8
    /// The top three's diameters by rank (#2637): `PlacementTopThree`'s.
    var topDiameters: [Double] = PlacementTopThree.diameters
    /// The top three's diameters by rank when their post is a media (#2811;
    /// the side of their square's area): the first a third of the screen's
    /// width in 4:5 — the first alone since #2982, the three no longer a
    /// size (`PlacementTopThree.mediaDiameters`). Nil: `topDiameters`.
    var topMediaDiameters: [Double]?
    /// A media face's corner by its size (#2949): the map's grows slower
    /// than the side; the engine's own default keeps it proportional.
    var cornerRule: MapFaceCornerRule = .proportional
    /// The crown's one size (#2982, #2994, the owner 2026-12-17: one size
    /// for every satellite): the faces a step reaches from the heard face
    /// (`PlacementSatellites`) are all drawn at it, at the heard face's
    /// scale, in their own shape — a circle of this diameter, a media's
    /// rounded square of this side — the side of the grid's cells; out of
    /// the crown, a face takes its own size back. The size the top three's
    /// third seat had: above the large face, well below the heard one. A
    /// text post's bubble too. `crownSize`.
    var satelliteDiameter: Double = Self.crownSize
    /// The gap between the heard face's frame and the crown's grid cells,
    /// and between two cells, in points at scale 1 (#2982, the owner
    /// 2026-12-16: satellites glued round the heard face; #2994: one gap for
    /// every way, `PlacementSatellites.Grid`). `crownGap`.
    var satelliteCrownGap: Double = Self.crownGap
    /// The distance from its true point past which a satellite's true point
    /// shows (#2982): a dot there and a faint tether to the face
    /// (`PlacementLayout.tethers`).
    var satelliteTetherShift: Double = 12
    /// The heard face's drift toward the free map's centre as it grows
    /// (DEBUG `-map-free-nav`, `PlacementHeardDrift`); its true point shows
    /// past `satelliteTetherShift` too. Nil: none (the snapped map).
    var heardDrift: PlacementHeardDrift?
    /// The margin past the crown's outer edge that every face other than
    /// the satellites keeps from the heard face (#2982, the owner 2026-12-16
    /// after r18: no reachable-looking face by the heard face), in points at
    /// scale 1: the lens keeps them this far off the grid's room — the heard
    /// face and a cell on each side (#2994, `PlacementSatellites.Grid.room`)
    /// — or drops them to dots (`PlacementLens`). `crownKeepOut`.
    var crownClearance: Double = Self.crownKeepOut

    // MARK: The crown's tunables (#2995)

    /// The crown's one size, in points at the heard face's scale: 60, the
    /// owner to try 52 on device (#2995).
    static let crownSize = 60.0
    /// The crown's gap, in points (#2995, the owner 2026-12-17: the crown
    /// hugs the heard face with a very light gap — about 6 pt, so the halo
    /// stays visible between them; 8 before).
    static let crownGap = 6.0
    /// How far every other face keeps off the crown's grid, in points
    /// (#2995, the owner 2026-12-17: the crown pushed the other faces too
    /// far; 12 before).
    static let crownKeepOut = 4.0

    /// The largest tier each class may take. All large by default: priority
    /// alone decides who stays big, as in the reference video.
    var friendCeiling: PlacementTier = .large
    var recentCeiling: PlacementTier = .large
    var restCeiling: PlacementTier = .large

    /// The gap a NEW slot keeps from its neighbours, in points. A slot kept
    /// from the last pass only needs no overlap (a touch is fine): the gap is
    /// the hysteresis band that stops a pack at its limit from shimmering.
    var spacing: Double = 2
    /// The gap a circle face and a square one keep MORE than `spacing`, in
    /// points (#2925): a text post's bubble stays 12 pt from the media faces,
    /// so an emoji above a video never reads as a reaction to it. The map's
    /// faces take `map`'s; 0 (`default`, the engine's own tests): none.
    var bubbleGap: Double = 0
    /// The extra room a promotion needs, as a fraction of the bigger tier's
    /// radius: a marker grows only with room to spare, so it does not grow
    /// and shrink back on the next step.
    var promotionMargin: Double = 0.2
    /// How many displaced slots a candidate tries after its true point, on a
    /// golden-angle spiral (at most `PlacementSpiral.directions.count`).
    var displacedSlots: Int = 10
    /// How far the farthest slot is from the true point, in radii of the tier
    /// being tried.
    var maxDisplacement: Double = 1

    /// The most faces and the most dots one pass places, over its whole
    /// region (the screen and its overscan). The densest frame of the
    /// reference video shows about 150 faces and 300 dots on screen.
    var maxFaces: Int = 300
    var maxDots: Int = 600

    /// The collision grid's cell, in points: about one small face. It only
    /// changes how fast the pass runs, never what it places.
    var collisionCell: Double = 24

    /// How far past the screen a pass lays out, as a fraction of the visible
    /// width or height on each side, before snapping (`PlacementRegion`). A pan
    /// inside the region reuses the layout.
    var overscan: Double = 0.25
    /// The zoom step that reruns a pass while zooming.
    var zoomBandStep: Double = 0.1
    /// The shortest time between two passes while the globe turns: 10 Hz.
    var globeInterval: TimeInterval = 0.1

    static let `default` = PlacementConfig()

    /// The map's faces' config (`MapFacesScene`): the default with the
    /// bubble gap (#2925) and the corner that grows slower than the side
    /// (#2949). One seat (#2982, the owner 2026-12-16: the top three are no
    /// longer a size): the heard face's; "bigger" is a satellite.
    static let map: PlacementConfig = {
        var config = PlacementConfig.default
        config.topDiameters = Array(PlacementTopThree.diameters.prefix(1))
        config.bubbleGap = mapBubbleGap
        config.cornerRule = .shipped
        return config
    }()

    /// The map's bubble gap: 12 pt in all with the spacing.
    static let mapBubbleGap = 10.0

    /// `tier`'s radius, in points.
    func radius(of tier: PlacementTier) -> Double {
        switch tier {
        case .topFirst, .topSecond, .topThird: topDiameter(of: tier) / 2
        case .large: largeDiameter / 2
        case .medium: mediumDiameter / 2
        case .small: smallDiameter / 2
        case .dot: dotDiameter / 2
        }
    }

    /// The largest tier `rank` may take.
    func ceiling(for rank: PlacementClass) -> PlacementTier {
        switch rank {
        case .friend: friendCeiling
        case .recent: recentCeiling
        case .rest: restCeiling
        }
    }

    /// The largest radius a tier below the top three has: what the
    /// collision grid pads by when no face is boosted.
    var largestRadius: Double {
        PlacementTier.allCases.filter { !$0.isTop }.map(radius(of:)).max() ?? 0
    }

    /// The largest radius any tier has, the top three's included — a
    /// media's (#2811).
    var largestTopRadius: Double {
        max(PlacementTier.allCases.map(radius(of:)).max() ?? 0, (topMediaDiameters?.max() ?? 0) / 2)
    }

    /// `tier`'s radius for a face whose post is a `media` or not (#2811): a
    /// media among the top three takes `topMediaDiameters`.
    func radius(of tier: PlacementTier, media: Bool) -> Double {
        guard media, tier.isTop, let diameters = topMediaDiameters, tier.ordinal < diameters.count else {
            return radius(of: tier)
        }
        return diameters[tier.ordinal] / 2
    }

    /// `tier`'s radius for a face of `shape` (#2952): a tile's own at the
    /// first top tier, a media's heard size (#2811), else the tier's.
    func radius(of tier: PlacementTier, shape: PlacementShape) -> Double {
        if let side = shape.side(at: tier) { return side / 2 }
        return radius(of: tier, media: !shape.at(tier).isCircle)
    }

    /// A top tier's diameter; the large face's when none is set for it.
    private func topDiameter(of tier: PlacementTier) -> Double {
        let rank = tier.ordinal
        return rank < topDiameters.count ? topDiameters[rank] : largeDiameter
    }
}

/// The directions of the displaced slots: golden-angle steps (137.5°),
/// starting straight up, so consecutive tries fan out instead of circling.
///
/// ⚠️ LITERALS, NOT `cos`/`sin`. The math library may differ in the last bit
/// between devices, and a slot exactly at a touch would then fit on one and
/// not on another. Rounded to 1e-6; the engine itself uses no transcendental
/// function, so the same snapshot places the same way everywhere.
enum PlacementSpiral {
    static let directions: [(dx: Double, dy: Double)] = [
        (0.000000, -1.000000),
        (0.675490, 0.737369),
        (-0.996171, -0.087426),
        (0.793601, -0.608439),
        (-0.174182, 0.984713),
        (-0.536728, -0.843755),
        (0.965715, 0.259604),
        (-0.887448, 0.460907),
        (0.343039, -0.939321),
        (0.381556, 0.924346),
        (-0.905734, -0.423846),
        (0.954164, -0.299284),
    ]

    /// The offsets a candidate of `radius` tries after its true point: from
    /// 0.3 to `maxDisplacement` radii away, growing linearly.
    static func offsets(radius: Double, count: Int, maxDisplacement: Double) -> [(dx: Double, dy: Double)] {
        let slots = min(max(count, 0), directions.count)
        guard slots > 0 else { return [] }
        let reach = radius * maxDisplacement
        return (0..<slots).map { slot in
            let fraction = slots == 1 ? 1 : 0.3 + 0.7 * Double(slot) / Double(slots - 1)
            let direction = directions[slot]
            return (direction.dx * reach * fraction, direction.dy * reach * fraction)
        }
    }
}
