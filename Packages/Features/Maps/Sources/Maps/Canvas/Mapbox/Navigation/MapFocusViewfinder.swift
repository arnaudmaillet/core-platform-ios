import CoreGraphics
import LaunchArguments

// The viewfinder (#3067, the owner's device check 2026-12-21: « l'annotation
// regardée doit se déclencher que si elle est dans le viseur »). A post is
// heard only when its face, at its PLAIN size, overlaps the reticle's ring
// (`MapFreeNavReticle`, 18 pt across); among those, the nearest to the focus
// spot wins. None there: nothing is heard — no halo, no tether, no sound —
// till the viewer brings a face onto the reticle. The same rule at rest, at
// a glide's lift (on the predicted stop) and after a zoom.
//
// ⚠️ THE PLAIN SIZE, NEVER THE HEARD ONE: the heard face grows to 88 pt and
// would always reach the ring once heard, so it could never leave it. Its
// outline is measured at the size it has when not heard
// (`MapFocusPick.Outline.plain`).

/// The viewfinder's rule: how far from the focus spot a face's plain outline
/// may stand and still be heard. Pure.
struct MapFocusViewfinder: Equatable {
    /// The face's outline may stand this far from the focus spot, in points:
    /// the ring's radius (it overlaps the ring), or less than nothing (it
    /// covers the centre dot whole).
    var reach: CGFloat
    /// The heard face keeps its place at rest until its outline stands this
    /// much farther than `reach` (hysteresis, as `MapFreeNav
    /// .correctionMargin` for the lift's pick): no flicker at the ring's edge.
    var keepMargin: CGFloat = 6
    /// Another face in the viewfinder takes the heard one's place only when
    /// its centre stands this much nearer the focus spot.
    var switchMargin: CGFloat = MapFreeNav.correctionMargin

    /// The face overlaps the ring: its outline within the ring's radius.
    static let ring = MapFocusViewfinder(reach: CGFloat(MapFreeNavReticle.ringDiameter) / 2)
    /// The face covers the centre dot whole.
    static let dot = MapFocusViewfinder(reach: -CGFloat(MapFreeNavReticle.dotRadius))

    /// The rule in use: the ring; in DEBUG, `-map-heard-viewfinder` and
    /// `-map-heard-viewfinder-margin` until the owner fixes it.
    static let standard: MapFocusViewfinder = {
        #if DEBUG
        var viewfinder = LaunchArgument.mapHeardViewfinder.value() == "dot" ? dot : ring
        if let reach = LaunchArgument.mapHeardViewfinder.doubleValue() { viewfinder.reach = CGFloat(reach) }
        if let margin = LaunchArgument.mapHeardViewfinderMargin.doubleValue() { viewfinder.keepMargin = CGFloat(margin) }
        return viewfinder
        #else
        return ring
        #endif
    }()

    /// Whether `candidate`'s plain outline reaches `spot`: within `reach`,
    /// or `reach` and `keepMargin` for the heard face (`keeping`).
    func reaches(_ candidate: MapFocusPick.Candidate, from spot: CGPoint, keeping: Bool) -> Bool {
        candidate.outline.distance(from: spot, centre: candidate.centre) <= reach + (keeping ? keepMargin : 0)
    }
}

extension MapFocusPick {
    /// A face's outline at its plain size, in points, centred on its
    /// candidate's centre: a circle, a rounded square or a rounded
    /// rectangle. `.point`: none — measured to the centre.
    struct Outline: Equatable {
        var halfWidth: CGFloat = 0
        var halfHeight: CGFloat = 0
        var corner: CGFloat = 0

        static let point = Outline()

        /// A circle `radius` across.
        static func circle(radius: CGFloat) -> Outline {
            Outline(halfWidth: radius, halfHeight: radius, corner: radius)
        }

        /// The signed distance from `point` to the outline centred on
        /// `centre`: negative inside.
        func distance(from point: CGPoint, centre: CGPoint) -> CGFloat {
            let corner = min(self.corner, halfWidth, halfHeight)
            return CGFloat(PlacementShape.roundedBoxDistance(
                dx: Double(point.x - centre.x), dy: Double(point.y - centre.y),
                halfWidth: Double(halfWidth), halfHeight: Double(halfHeight), corner: Double(corner)
            ))
        }

        /// A face of `shape` laid at `tier`, `diameter` across when not its
        /// tier's (a flower's petal), at its plain size: a top tier — the
        /// heard face's — counts as the large face it is when not heard. Every
        /// tier below the top is square (#2785): a round face a circle, a
        /// media a rounded square at the size's corner (#2949), a text post
        /// its bubble's circle (#2952: its tile is the heard size's). Pure.
        static func plain(
            shape: PlacementShape, tier: PlacementTier, diameter: Double?, config: PlacementConfig
        ) -> Outline {
            let plainTier = tier.isTop ? (tier.demoted ?? .large) : tier
            let half = (diameter ?? config.radius(of: plainTier, shape: shape) * 2) / 2
            let outline = shape.at(plainTier)
            guard outline.corner < 1 else { return .circle(radius: CGFloat(half)) }
            let corner = config.cornerRule.cornerPoints(outline.corner, shortHalf: half)
            return Outline(halfWidth: CGFloat(half), halfHeight: CGFloat(half), corner: CGFloat(corner))
        }
    }

    /// The post heard in `viewfinder` (#3067): among the candidates whose
    /// plain outline reaches `spot`, the nearest — `current`, the face heard
    /// till now, kept within the keep margin unless another stands clearly
    /// nearer (`switchMargin`). Nil: none in the viewfinder, nothing heard.
    static func inViewfinder(
        _ viewfinder: MapFocusViewfinder, spot: CGPoint, among candidates: [Candidate], keeping current: String? = nil
    ) -> String? {
        let reached = candidates.filter { viewfinder.reaches($0, from: spot, keeping: $0.id == current) }
        guard let closest = nearest(to: spot, among: reached) else { return nil }
        guard let current, closest != current, let kept = reached.first(where: { $0.id == current }),
              let other = reached.first(where: { $0.id == closest }) else { return closest }
        func distance(_ candidate: Candidate) -> CGFloat {
            hypot(candidate.centre.x - spot.x, candidate.centre.y - spot.y)
        }
        return distance(kept) - distance(other) > viewfinder.switchMargin ? closest : current
    }
}
