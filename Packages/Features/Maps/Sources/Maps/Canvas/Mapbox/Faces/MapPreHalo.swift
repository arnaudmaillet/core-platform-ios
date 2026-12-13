import CoreGraphics
import DesignSystem
import Foundation

/// The swipe's target's QUIET PRE-HALO (#2906, the owner 2026-12-13: on a
/// dense map the lifted target could not be told apart, even frame by
/// frame). The halo's own component in a quiet state: a thin ring, about
/// half the halo at rest, in its gradient, round the target's own shape
/// (`MapHaloShape`: circle, rounded square, 4:5 / 5:4, less the badge's
/// cut), with no pulse. The halo's pass draws it at a steady pulse
/// (`quietLevel`) with its shape a little inside the face's visible edge, so
/// only the outer part of the glow shows past the face: a thin ring at about
/// half the halo's strength.
///
/// ONE pre-halo at most: a new target takes it over at once, where it is
/// (the bow's detents jump, #2832). At the release the halo takes it over
/// (`MapHaloHandoff.begin(preHalo:)`, `MapHaloHandoffUniforms.growing`): the
/// ring grows into the turning halo. The pre-halo IS the halo's first
/// frame, never a second halo swapped in (#2792's one component). Pure,
/// stepped each frame.
struct MapPreHalo: Equatable {
    /// Its steady pulse (`MapFaceHalo.level`): halfway between the halo's
    /// rest and its fullest — never beating.
    static let quietLevel: Float = 0.5
    /// How far inside the face's visible edge its shape is drawn when quiet
    /// (points): its glow then shows past the face at about 0.4, against the
    /// halo's 0.35 to 0.9, fading out within about 6 pt — a thin ring.
    static let quietInset = 2.5
    /// Hidden: its glow's reach inside the edge, so none shows.
    static let hiddenInset = Double(
        MapFaceHalo.restReach + (MapFaceHalo.fullReach - MapFaceHalo.restReach) * quietLevel
    )
    /// How long it takes to come up, and to go once nothing is aimed (s).
    static let rise = 0.12
    static let fall = 0.15

    /// The face it is round; nil, none (or gone).
    private(set) var id: String?
    /// How far up it is, 0 hidden … 1 quiet, linear in time.
    private(set) var progress: Double = 0
    /// Whether the swipe aims at it now; false, it goes.
    private(set) var isAimed = false

    /// The swipe aims at `target` now (nil: at nothing). A new target takes
    /// the ring over where it is: never two.
    mutating func aim(_ target: String?) {
        if let target { id = target }
        isAimed = target != nil
    }

    /// One frame, `elapsed` seconds after the last.
    mutating func step(elapsed: Double) {
        let elapsed = max(0, min(elapsed, 0.1))
        if isAimed {
            progress = min(1, progress + elapsed / Self.rise)
        } else {
            progress = max(0, progress - elapsed / Self.fall)
            if progress == 0 { id = nil }
        }
    }

    /// How far inside the face's visible edge its shape is now (points).
    var inset: Double {
        let eased = progress * progress * (3 - 2 * progress)
        return Self.hiddenInset + (Self.quietInset - Self.hiddenInset) * eased
    }

    /// Whether it shows now.
    var isShown: Bool { id != nil && progress > 0 }

    /// Whether it still has a way to go.
    var isMoving: Bool { isAimed ? progress < 1 : progress > 0 }

    /// The halo takes it over (a step released onto `face`): how far inside
    /// the face's edge it was, which the halo grows from, and it is gone.
    /// Nil when it was not round `face`.
    mutating func handOver(to face: String) -> Double? {
        guard id == face, progress > 0 else { return nil }
        let inset = self.inset
        self = MapPreHalo()
        return inset
    }

    /// Its numbers for the halo's pass round `shape`: the halo growing, at
    /// its very start (`MapHaloHandoffUniforms.growing`, growth 0), fully
    /// bright, at its steady pulse.
    func uniforms(on shape: MapHaloShape, viewSize: CGSize) -> MapHaloHandoffUniforms {
        .growing(on: shape, inset: inset, growth: 0, level: Self.quietLevel, brightness: 1, viewSize: viewSize)
    }
}

/// The halo growing out of the pre-halo in place (#2906), where no drop
/// travels (Reduce Motion, a target too far, the old face off the screen):
/// the ring thickens and brightens into the halo at rest. Under Reduce
/// Motion it is a short change in place. Pure, stepped each frame.
struct MapHaloGrowth: Equatable {
    static let duration = 0.3
    static let reducedDuration = 0.15

    /// The face it grows on, and how far inside its edge it starts (points).
    let id: String
    let inset: Double
    /// How far it has grown, 0…1, linear in time.
    private(set) var progress: Double = 0

    init(id: String, inset: Double) {
        self.id = id
        self.inset = inset
    }

    mutating func step(elapsed: Double, reduceMotion: Bool) {
        let elapsed = max(0, min(elapsed, 0.1))
        progress = min(1, progress + elapsed / (reduceMotion ? Self.reducedDuration : Self.duration))
    }

    /// How far it has grown, eased in and out.
    var growth: Double { progress * progress * (3 - 2 * progress) }

    /// Its pulse, from the pre-halo's steady one to the halo's `level`.
    func level(halo level: Float) -> Float {
        MapPreHalo.quietLevel + (level - MapPreHalo.quietLevel) * Float(growth)
    }

    var isDone: Bool { progress >= 1 }
}

extension MapHaloShape {
    /// The signed distance from `point` to its edge, where its halo starts
    /// at rest (points; under 0 inside): the halo shader's `handoffShape` at
    /// its visible radius, or its `handoffCutShape` when it is cut by its
    /// badge (#2792), with the same tips (`AvatarMarkCut`). Pure.
    func edgeDistance(
        to point: CGPoint, pixelsPerPoint: Double = MapHaloHandoffUniforms.defaultPixelsPerPoint
    ) -> Double {
        edgeField(pixelsPerPoint: pixelsPerPoint)(point)
    }

    /// `edgeDistance` as a function of the point, its badge's tip found once.
    private func edgeField(pixelsPerPoint: Double) -> (CGPoint) -> Double {
        let centre = self.centre, visible = visibleRadius, corner = self.corner
        // The shader's `faceHalf`: its rectangle at its square's area.
        let root = aspect == 1 ? 1 : max(aspect, 1e-4).squareRoot()
        let halfWidth = root, halfHeight = 1 / root
        guard cuts else {
            return { point in
                let dx = Double(point.x - centre.x), dy = Double(point.y - centre.y)
                if visible <= 0.5 { return (dx * dx + dy * dy).squareRoot() - visible }
                return MapFaceShape.outlineDistance(
                    x: dx / visible, y: dy / visible, corner: corner, halfWidth: halfWidth, halfHeight: halfHeight
                ) * visible
            }
        }
        let outline = max(outlineRadius, 0.01), shift = outlineRadius - Double(MapFaceRim.width) - visible
        let exponent = MapFaceShape.exponent(corner: corner)
        let tip = AvatarMarkCut.tip(
            exponent: exponent,
            radius: max(AvatarMarkCut.unit.tip, Double(AvatarMarkCut.minimumTipPixels) / (outline * pixelsPerPoint)),
            inset: Double(MapFaceRim.width) / outline, halfWidth: halfWidth, halfHeight: halfHeight
        )
        return { point in
            let cut = AvatarMarkCut.cutDistance(
                x: Double(point.x - centre.x) / outline, y: Double(point.y - centre.y) / outline, exponent: exponent,
                tip: tip, halfWidth: halfWidth, halfHeight: halfHeight
            )
            return cut * outline + shift
        }
    }

    /// Where the ray from its centre toward `point` first leaves its edge:
    /// marched in half points, then halved to under a thousandth of a point.
    /// Nil when `point` is on its centre or inside it.
    func edgePoint(
        toward point: CGPoint, pixelsPerPoint: Double = MapHaloHandoffUniforms.defaultPixelsPerPoint
    ) -> CGPoint? {
        let dx = Double(point.x - centre.x), dy = Double(point.y - centre.y)
        let length = (dx * dx + dy * dy).squareRoot()
        guard length > 0.5 else { return nil }
        func along(_ distance: Double) -> CGPoint {
            CGPoint(x: Double(centre.x) + dx / length * distance, y: Double(centre.y) + dy / length * distance)
        }
        let field = edgeField(pixelsPerPoint: pixelsPerPoint)
        func isOutside(_ distance: Double) -> Bool { field(along(distance)) >= 0 }
        if isOutside(0) { return centre }
        var inside = 0.0, outside = 0.5
        while !isOutside(outside) {
            inside = outside
            outside += 0.5
            if outside > length { return nil }
        }
        for _ in 0..<12 {
            let middle = (inside + outside) / 2
            if isOutside(middle) { outside = middle } else { inside = middle }
        }
        return along(outside)
    }
}
