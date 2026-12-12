import CoreGraphics
import Foundation
import simd

/// One shape of a flower's pass (#2863), as the shader reads it
/// (`MapFlowerShaders`, `FlowerInstance`): a shadow cone (a triangle from the
/// dot to the petal's silhouette) or a dot. Points, y down.
struct MapFlowerInstance: Equatable {
    /// The quad drawn: min x, min y, max x, max y.
    var bounds: SIMD4<Float>
    /// A cone: its apex (the dot) and one silhouette point; a dot: its
    /// centre.
    var shape: SIMD4<Float>
    /// A cone: its other silhouette point; z the kind (0 a cone, 1 a dot), w
    /// a cone's darkest point (`ramp`'s end) as a share of the way from its
    /// apex to its base, or a dot's radius.
    var extra: SIMD4<Float>
    /// Its opacity (w); rgb unused.
    var colour: SIMD4<Float>

    static let cone: Float = 0
    static let dot: Float = 1
}

/// A flower's dot and its petals' cast shadows (#2863), drawn by the faces'
/// layer in one pass under every face (`MapFacesRenderer`): above the map
/// and its labels, under the faces and the halo.
///
/// Drawn from where the petals stand NOW (their springs), never from the
/// layout: a petal that grows widens its cone, a petal that moves drags it,
/// and as the flower closes (`PlacementSpread.bloom`) each petal slides in
/// to its true point, its cone shortening to nothing, and the dot fades —
/// both by how far the petals still stand from the dot (`openness`). Pure.
enum MapFlowerShadows {
    /// A shadow's darkness at its fullest, where it meets its petal (the
    /// owner 2026-12-12: about 20 % black, reading on the light style).
    static let shadowOpacity = 0.24
    /// How wide a shadow's soft edge is, in points (about a 6 pt blur), on
    /// its sides.
    static let feather = 6.0
    /// The shadow's gradient from the dot to its petal (the owner
    /// 2026-12-12: ten even cones built a dark disc round the dot): its
    /// darkness is `shadowOpacity × ramp(t)`, `t` 0 at the dot and 1 at the
    /// petal's nearest edge, rising as `t` to this power — clear at the dot,
    /// a third of its darkest half way, darkest at the petal.
    static let gradientCurve = 1.6

    /// A shadow's darkness along it, 0…1 of `shadowOpacity`: 0 at the dot
    /// (`t` 0), 1 at its petal's nearest edge (`t` 1) and under it. The
    /// shader's (`flowerFragment`) rule.
    static func ramp(_ t: Double) -> Double {
        pow(min(max(t, 0), 1), gradientCurve)
    }

    /// A flower as the frame draws it: its anchor, its dot on the screen,
    /// the scale there (a tilted camera's distance), and its petals drawn now.
    struct Flower {
        let anchor: String
        let dot: CGPoint
        var scale = 1.0
        let petals: [MapFaceSlot]
    }

    /// A dot drawn: whose it is, where, and how much it shows (a tap's target
    /// once it shows).
    struct Dot: Equatable {
        let anchor: String
        let point: CGPoint
        let alpha: Double
    }

    /// How open `petal` stands round `dot`, 0…1: its gap from the dot's edge
    /// over the gap an open flower keeps (`PlacementSpread.dotClearance`).
    static func openness(of petal: MapFaceSlot, dot: CGPoint, scale: Double = 1) -> Double {
        let half = petal.halves
        let outline = PlacementSpread.Outline(halfWidth: half.width, halfHeight: half.height, corner: petal.corner)
        let gap = PlacementSpread.dotGap(
            outline, at: CGVector(dx: petal.centre.x - dot.x, dy: petal.centre.y - dot.y),
            dot: PlacementSpread.dotDiameter / 2 * scale
        )
        let open = gap / (PlacementSpread(allowance: 1).dotClearance * scale)
        return open.isFinite ? min(max(open, 0), 1) : 0
    }

    /// The two outermost points of `petal`'s outline as seen from `dot`:
    /// its circle's tangents, or its rounded rectangle's corners' — the
    /// cone's base. Nil: the dot stands inside the petal.
    static func silhouette(of petal: MapFaceSlot, from dot: CGPoint) -> (left: CGPoint, right: CGPoint)? {
        let half = petal.halves
        let corner = min(petal.corner, half.width, half.height)
        let axis = atan2(Double(petal.centre.y - dot.y), Double(petal.centre.x - dot.x))
        var least: (turn: Double, point: CGPoint)?
        var most: (turn: Double, point: CGPoint)?
        for sx in [-1.0, 1.0] {
            for sy in [-1.0, 1.0] {
                let qx = Double(petal.centre.x) + sx * (half.width - corner) - Double(dot.x)
                let qy = Double(petal.centre.y) + sy * (half.height - corner) - Double(dot.y)
                let distance = (qx * qx + qy * qy).squareRoot()
                guard distance > corner + 0.5 else { return nil }
                let towards = atan2(qy, qx)
                let spread = asin(corner / distance)
                let reach = (distance * distance - corner * corner).squareRoot()
                for side in [-1.0, 1.0] {
                    let angle = towards + side * spread
                    var turn = angle - axis
                    while turn > Double.pi { turn -= 2 * Double.pi }
                    while turn <= -Double.pi { turn += 2 * Double.pi }
                    let point = CGPoint(x: Double(dot.x) + reach * cos(angle), y: Double(dot.y) + reach * sin(angle))
                    if least.map({ turn < $0.turn }) ?? true { least = (turn, point) }
                    if most.map({ turn > $0.turn }) ?? true { most = (turn, point) }
                }
            }
        }
        guard let least, let most else { return nil }
        return (least.point, most.point)
    }

    /// The pass for `flowers`: every cone first, then every dot — the
    /// shadows under every dot and face — and the dots drawn.
    static func draw(_ flowers: [Flower]) -> (instances: [MapFlowerInstance], dots: [Dot]) {
        var cones: [MapFlowerInstance] = []
        var dots: [MapFlowerInstance] = []
        var shown: [Dot] = []
        for flower in flowers {
            var open: [Double] = []
            for petal in flower.petals {
                let openness = openness(of: petal, dot: flower.dot, scale: flower.scale)
                open.append(openness)
                guard openness > 0.001, let base = silhouette(of: petal, from: flower.dot) else { continue }
                cones.append(cone(
                    apex: flower.dot, left: base.left, right: base.right, alpha: shadowOpacity * openness,
                    darkest: darkest(of: petal, dot: flower.dot, base: base)
                ))
            }
            guard !open.isEmpty else { continue }
            let alpha = open.reduce(0, +) / Double(open.count)
            guard alpha > 0.001 else { continue }
            let radius = PlacementSpread.dotDiameter / 2 * flower.scale
            dots.append(dot(at: flower.dot, radius: radius, alpha: alpha))
            shown.append(Dot(anchor: flower.anchor, point: flower.dot, alpha: alpha))
        }
        return (cones + dots, shown)
    }

    /// Where `petal`'s shadow is darkest, as a share of the way from the dot
    /// to its base's middle (`base`, its silhouette): at the petal's nearest
    /// edge, which hides the rest of the cone.
    static func darkest(of petal: MapFaceSlot, dot: CGPoint, base: (left: CGPoint, right: CGPoint)) -> Double {
        let half = petal.halves
        let outline = PlacementSpread.Outline(halfWidth: half.width, halfHeight: half.height, corner: petal.corner)
        let near = PlacementSpread.dotGap(
            outline, at: CGVector(dx: petal.centre.x - dot.x, dy: petal.centre.y - dot.y), dot: 0
        )
        let middle = CGPoint(x: (base.left.x + base.right.x) / 2, y: (base.left.y + base.right.y) / 2)
        let length = Double(hypot(middle.x - dot.x, middle.y - dot.y))
        guard length > 1e-6, near.isFinite else { return 1 }
        return min(max(near / length, 0.05), 1)
    }

    /// A cone's instance: the triangle, its quad grown by the feather, and
    /// where along it its gradient is darkest (`darkest`).
    static func cone(
        apex: CGPoint, left: CGPoint, right: CGPoint, alpha: Double, darkest: Double = 1
    ) -> MapFlowerInstance {
        let grow = feather
        let xs = [apex.x, left.x, right.x].map(Double.init), ys = [apex.y, left.y, right.y].map(Double.init)
        return MapFlowerInstance(
            bounds: SIMD4(Float((xs.min() ?? 0) - grow), Float((ys.min() ?? 0) - grow),
                          Float((xs.max() ?? 0) + grow), Float((ys.max() ?? 0) + grow)),
            shape: SIMD4(Float(apex.x), Float(apex.y), Float(left.x), Float(left.y)),
            extra: SIMD4(Float(right.x), Float(right.y), MapFlowerInstance.cone, Float(darkest)),
            colour: SIMD4(0, 0, 0, Float(alpha))
        )
    }

    /// A dot's instance: its quad grown by its faint shadow.
    static func dot(at point: CGPoint, radius: Double, alpha: Double) -> MapFlowerInstance {
        let reach = radius + 4
        let x = Double(point.x), y = Double(point.y)
        return MapFlowerInstance(
            bounds: SIMD4(Float(x - reach), Float(y - reach), Float(x + reach), Float(y + reach + 1)),
            shape: SIMD4(Float(x), Float(y), 0, 0),
            extra: SIMD4(0, 0, MapFlowerInstance.dot, Float(radius)),
            colour: SIMD4(1, 1, 1, Float(alpha))
        )
    }

    /// The dot a tap at `point` lands on, within a 44-point target, when no
    /// face took it: the anchor whose group it opens. Half shown at least.
    static func hitTest(_ point: CGPoint, in dots: [Dot]) -> String? {
        var best: (anchor: String, distance: Double)?
        for dot in dots where dot.alpha >= 0.5 {
            let distance = Double(hypot(dot.point.x - point.x, dot.point.y - point.y))
            guard distance <= MapFacesModel.minimumHitRadius else { continue }
            if best.map({ distance < $0.distance }) ?? true { best = (dot.anchor, distance) }
        }
        return best?.anchor
    }
}

/// The flowers' Metal source (#2863), compiled with the faces' library
/// (`MapFacesShaderCache`): one instanced quad per cone or dot. Points, y
/// down; premultiplied alpha.
enum MapFlowerShaders {
    static let vertexName = "flowerVertex"
    static let fragmentName = "flowerFragment"

    static let source = """

    struct FlowerInstance { float4 bounds; float4 shape; float4 extra; float4 colour; };
    // xy the screen in points, z the shadows' feather in points, w their
    // gradient's curve (`MapFlowerShadows.gradientCurve`).
    struct FlowerView { float4 view; };

    struct FlowerOut {
        float4 position [[position]];
        float2 pt;
        float4 shape [[flat]];
        float4 extra [[flat]];
        float4 colour [[flat]];
    };

    vertex FlowerOut flowerVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                                  const device FlowerInstance *items [[buffer(0)]],
                                  constant FlowerView &v [[buffer(1)]]) {
        FlowerInstance item = items[iid];
        float2 corner = float2((vid & 1u) ? 1.0 : 0.0, (vid & 2u) ? 1.0 : 0.0);
        FlowerOut o;
        o.pt = mix(item.bounds.xy, item.bounds.zw, corner);
        o.position = float4(o.pt.x / v.view.x * 2.0 - 1.0, 1.0 - o.pt.y / v.view.y * 2.0, 0.5, 1.0);
        o.shape = item.shape;
        o.extra = item.extra;
        o.colour = item.colour;
        return o;
    }

    // A triangle's signed distance (iq's): negative inside.
    static float flowerTriangle(float2 p, float2 p0, float2 p1, float2 p2) {
        float2 e0 = p1 - p0; float2 e1 = p2 - p1; float2 e2 = p0 - p2;
        float2 v0 = p - p0; float2 v1 = p - p1; float2 v2 = p - p2;
        float2 pq0 = v0 - e0 * clamp(dot(v0, e0) / max(dot(e0, e0), 1e-6), 0.0, 1.0);
        float2 pq1 = v1 - e1 * clamp(dot(v1, e1) / max(dot(e1, e1), 1e-6), 0.0, 1.0);
        float2 pq2 = v2 - e2 * clamp(dot(v2, e2) / max(dot(e2, e2), 1e-6), 0.0, 1.0);
        float s = sign(e0.x * e2.y - e0.y * e2.x);
        float2 d = min(min(float2(dot(pq0, pq0), s * (v0.x * e0.y - v0.y * e0.x)),
                           float2(dot(pq1, pq1), s * (v1.x * e1.y - v1.y * e1.x))),
                       float2(dot(pq2, pq2), s * (v2.x * e2.y - v2.y * e2.x)));
        return -sqrt(d.x) * sign(d.y);
    }

    fragment float4 flowerFragment(FlowerOut in [[stage_in]], constant FlowerView &v [[buffer(1)]]) {
        float alpha = in.colour.w;
        if (in.extra.z < 0.5) {
            // The cone: black, feathered on its sides, clear at the dot and
            // darkest at its petal (`MapFlowerShadows.ramp`): t runs from the
            // apex to the base's middle, 1 at the petal's nearest edge.
            float d = flowerTriangle(in.pt, in.shape.xy, in.shape.zw, in.extra.xy);
            float edge = v.view.z * 0.5;
            float2 axis = (in.shape.zw + in.extra.xy) * 0.5 - in.shape.xy;
            float along = dot(in.pt - in.shape.xy, axis) / max(dot(axis, axis), 1e-6);
            float t = clamp(along / max(in.extra.w, 1e-3), 0.0, 1.0);
            float a = alpha * pow(max(t, 1e-4), v.view.w) * (1.0 - smoothstep(-edge, edge, d));
            return float4(0.0, 0.0, 0.0, a);
        }
        // The dot: a faint shadow a point below, a white disc, a dark
        // hairline round it — it reads on the light map, the satellite and
        // the globe alike.
        float r = in.extra.w;
        float d = length(in.pt - in.shape.xy) - r;
        float shade = 0.18 * (1.0 - smoothstep(-1.0, 3.0, length(in.pt - in.shape.xy - float2(0.0, 1.0)) - r));
        float fill = 1.0 - smoothstep(-0.6, 0.6, d);
        float line = 0.45 * (1.0 - smoothstep(0.0, 0.6, abs(d + 0.35)));
        float3 colour = float3(1.0) * fill;
        float a = fill + shade * (1.0 - fill);
        colour = mix(colour, float3(0.0), line);
        a = max(a, line);
        return float4(colour * alpha, a * alpha);
    }
    """
}

// MARK: - The scene's flowers

extension MapFacesScene {
    /// The frame's flower pass (#2863): the last layout's flowers, and those
    /// it dropped while their petals glide home, from where their faces
    /// stand now. Remembers the dots drawn, for the taps.
    func flowerInstances(_ frame: MapFacesFrame) -> [MapFlowerInstance] {
        guard Self.spreadHidden else { return [] }
        var flowers: [MapFlowerShadows.Flower] = []
        let open = lastLayout?.flowers ?? [:]
        for (anchor, petals) in open.merging(closingFlowers, uniquingKeysWith: { own, _ in own })
            .sorted(by: { $0.key < $1.key }) {
            if open[anchor] == nil, petals.allSatisfy({ !model.active.contains($0) }) {
                // Home: nothing left to draw.
                closingFlowers[anchor] = nil
                continue
            }
            guard let record = model.records[anchor], let dot = frame.placed(record.anchor) else { continue }
            let slots = petals.compactMap { model.slot(of: $0, placing: { frame.placed($0) }) }.filter { !$0.isDot }
            flowers.append(MapFlowerShadows.Flower(anchor: anchor, dot: dot.point, scale: dot.scale, petals: slots))
        }
        let drawn = MapFlowerShadows.draw(flowers)
        flowerDots = drawn.dots
        return drawn.instances
    }

    /// A layout landed: the flowers it no longer holds close as their petals
    /// glide home; one it holds again is open.
    func noteClosingFlowers(from old: PlacementLayout?, to new: PlacementLayout) {
        for (anchor, petals) in old?.flowers ?? [:] where new.flowers[anchor] == nil {
            closingFlowers[anchor] = petals
        }
        for anchor in new.flowers.keys { closingFlowers[anchor] = nil }
        #if DEBUG
        if MapboxCanvas.logsTopThree, old?.flowers != new.flowers {
            let shown = new.flowers.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value.count)" }
            print("MAPFACES flowers \(shown.joined(separator: " ")) closing=\(closingFlowers.count)")
        }
        #endif
    }
}
