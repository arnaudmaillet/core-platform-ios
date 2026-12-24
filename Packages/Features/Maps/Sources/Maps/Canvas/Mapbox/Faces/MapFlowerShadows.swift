import CoreGraphics
import Foundation
import QuartzCore
import simd

/// One shape of a flower's pass (#2863), as the shader reads it
/// (`MapFlowerShaders`, `FlowerInstance`): a flower's shadow field (one quad
/// over the whole flower, its branches in `MapFlowerPass.branches`) or a
/// dot. Points, y down.
struct MapFlowerInstance: Equatable {
    /// The quad drawn: min x, min y, max x, max y.
    var bounds: SIMD4<Float>
    /// The dot's centre; a field's first branch and how many it has.
    var shape: SIMD4<Float>
    /// A field: its core's radius and its fillet; z the kind (0 a field, 1 a
    /// dot); w a dot's radius.
    var extra: SIMD4<Float>
    /// A dot's opacity (w); rgb unused. A field's darkness rides on its
    /// branches.
    var colour: SIMD4<Float>

    static let field: Float = 0
    static let dot: Float = 1
    /// The reticle at the focus spot (`MapFreeNavReticle`).
    static let reticle: Float = 2
}

/// A frame's flowers as the GPU draws them: every field, then every dot,
/// and the branches the fields read.
struct MapFlowerPass: Equatable {
    var instances: [MapFlowerInstance] = []
    var branches: [MapFlowerBranchInstance] = []

    var isEmpty: Bool { instances.isEmpty }
}

/// A flower's dot and its petals' cast shadows (#2863), drawn by the faces'
/// layer in one pass under every face (`MapFacesRenderer`): above the map
/// and its labels, under the faces and the halo.
///
/// The shadows are ONE field per flower (`MapFlowerBranch`, the owner's
/// construction of 2026-12-12): the dot's core and a branch per petal —
/// thin, flaring late into the petal, its sides curved — merged by a smooth
/// minimum, evaluated per pixel on one quad over the flower.
///
/// Drawn from where the petals stand NOW (their springs), never from the
/// layout: a petal that grows widens its branch, a petal that moves drags
/// it, and as the flower closes (another scale, #3161) each petal springs
/// into the dot, its branch shortening to nothing,
/// and the dot fades — both by how far the petals still stand from the dot
/// (`openness`). Pure.
enum MapFlowerShadows {
    /// A shadow's darkness at its fullest, where it meets its petal (the
    /// owner 2026-12-12: about 20 % black, reading on the light style; a
    /// little more since the branches are thinner than the cones were).
    static let shadowOpacity = 0.28
    /// How wide a shadow's soft edge is, in points (about a 6 pt blur), on
    /// its sides.
    static let feather = 6.0
    /// The shadow's gradient from the dot to its petal (the owner
    /// 2026-12-12: ten even cones built a dark disc round the dot): its
    /// darkness is `shadowOpacity × ramp(t)`, `t` 0 at the dot and 1 at the
    /// petal's nearest edge, rising as `t` to this power — clear at the dot,
    /// a third of its darkest half way, darkest at the petal.
    static let gradientCurve = 1.6
    /// A tether's darkness, a share of a petal's (the owner 2026-12-16: a
    /// discreet tether from the drifted heard face to its true point).
    static let tetherStrength = 0.35

    /// A shadow's darkness along it, 0…1 of `shadowOpacity`: 0 at the dot
    /// (`t` 0), 1 at its petal's nearest edge (`t` 1) and under it. The
    /// shader's (`flowerFragment`) rule.
    static func ramp(_ t: Double) -> Double {
        pow(min(max(t, 0), 1), gradientCurve)
    }

    /// A flower as the frame draws it: its anchor, its dot on the screen,
    /// the scale there (a tilted camera's distance), and its petals drawn
    /// now; its shadows' share of their darkness (1; a tether,
    /// `tetherStrength`).
    struct Flower {
        let anchor: String
        let dot: CGPoint
        var scale = 1.0
        let petals: [MapFaceSlot]
        var strength = 1.0
        /// How much of it shows, its dot too: less as it goes (#3161).
        var share = 1.0
    }

    /// A dot drawn: whose it is, where, and how much it shows (a tap's target
    /// once it shows).
    struct Dot: Equatable {
        let anchor: String
        let point: CGPoint
        let alpha: Double
    }

    /// How open `petal` stands round `dot`, 0…1: its gap from the dot's edge
    /// over the gap an open flower keeps (`PlacementFlower.dotClearance`).
    static func openness(of petal: MapFaceSlot, dot: CGPoint, scale: Double = 1) -> Double {
        let half = petal.halves
        let outline = PlacementFlower.Outline(halfWidth: half.width, halfHeight: half.height, corner: petal.corner)
        let gap = PlacementFlower.dotGap(
            outline, at: CGVector(dx: petal.centre.x - dot.x, dy: petal.centre.y - dot.y),
            dot: PlacementFlower.dotDiameter / 2 * scale
        )
        let open = gap / (PlacementFlower.dotClearance * scale)
        return open.isFinite ? min(max(open, 0), 1) : 0
    }

    /// The branches of `flower`'s open petals, each as dark as its petal
    /// stands open.
    static func branches(of flower: Flower) -> (branches: [MapFlowerBranch], openness: [Double]) {
        var branches: [MapFlowerBranch] = []
        var open: [Double] = []
        for petal in flower.petals {
            let share = openness(of: petal, dot: flower.dot, scale: flower.scale)
            open.append(share)
            guard share > 0.001, let branch = MapFlowerBranch(
                dot: flower.dot, petal: petal, scale: flower.scale, alpha: shadowOpacity * share * flower.strength * flower.share
            ) else { continue }
            branches.append(branch)
        }
        return (branches, open)
    }

    /// The pass for `flowers`: every field first, then every dot — the
    /// shadows under every dot and face — and the dots drawn.
    static func draw(_ flowers: [Flower]) -> (pass: MapFlowerPass, dots: [Dot]) {
        var pass = MapFlowerPass()
        var fields: [MapFlowerInstance] = []
        var dots: [MapFlowerInstance] = []
        var shown: [Dot] = []
        for flower in flowers {
            let made = branches(of: flower)
            if !made.branches.isEmpty {
                fields.append(field(
                    dot: flower.dot, petals: flower.petals, first: pass.branches.count, count: made.branches.count,
                    scale: flower.scale
                ))
                pass.branches += made.branches.map(\.instance)
            }
            guard !made.openness.isEmpty else { continue }
            let alpha = made.openness.reduce(0, +) / Double(made.openness.count) * flower.share
            guard alpha > 0.001 else { continue }
            let radius = PlacementFlower.dotDiameter / 2 * flower.scale
            dots.append(dot(at: flower.dot, radius: radius, alpha: alpha))
            shown.append(Dot(anchor: flower.anchor, point: flower.dot, alpha: alpha))
        }
        pass.instances = fields + dots
        return (pass, shown)
    }

    /// A flower's field: one quad over its dot's core and its petals, grown
    /// by the soft edge and the fillets; the shader reads `count` branches
    /// from `first`.
    static func field(
        dot: CGPoint, petals: [MapFaceSlot], first: Int, count: Int, scale: Double = 1
    ) -> MapFlowerInstance {
        let core = MapFlowerBranch.coreRadius * scale
        var low = SIMD2(Double(dot.x) - core, Double(dot.y) - core)
        var high = SIMD2(Double(dot.x) + core, Double(dot.y) + core)
        for petal in petals {
            let half = petal.halves
            let centre = SIMD2(Double(petal.centre.x), Double(petal.centre.y))
            low = simd_min(low, centre - SIMD2(half.width, half.height))
            high = simd_max(high, centre + SIMD2(half.width, half.height))
        }
        let grow = feather + MapFlowerBranch.fillet * scale / 2
        return MapFlowerInstance(
            bounds: SIMD4(Float(low.x - grow), Float(low.y - grow), Float(high.x + grow), Float(high.y + grow)),
            shape: SIMD4(Float(dot.x), Float(dot.y), Float(first), Float(count)),
            extra: SIMD4(Float(core), Float(MapFlowerBranch.fillet * scale), MapFlowerInstance.field, 0),
            colour: SIMD4(0, 0, 0, 1)
        )
    }

    /// A dot's instance: its quad grown by its soft area and its shadow
    /// (#2930: twice its radius, and the shadow's point below).
    static func dot(at point: CGPoint, radius: Double, alpha: Double) -> MapFlowerInstance {
        let reach = radius * 2 + 1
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
/// (`MapFacesShaderCache`): one instanced quad per flower's field or dot.
/// Points, y down; premultiplied alpha. The field mirrors `MapFlowerBranch`.
enum MapFlowerShaders {
    static let vertexName = "flowerVertex"
    static let fragmentName = "flowerFragment"

    static let source = """

    struct FlowerInstance { float4 bounds; float4 shape; float4 extra; float4 colour; };
    // axis: the petal's centre and the unit axis from the dot; leaf: half
    // width, half height, corner, darkness; profile: neck, flare (0: no
    // branch), flare's power, swell; span: start, landing, nearest edge,
    // centre — along the axis from the dot (`MapFlowerBranchInstance`).
    struct FlowerBranch { float4 axis; float4 leaf; float4 profile; float4 span; };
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

    // The reticle (`MapFreeNavReticle`): a dot and a thin ring,
    // white, over their own soft shadow a little lower; x the ring's radius,
    // y its half width, w the dot's radius; colour.w the opacity.
    static float4 reticleColour(FlowerOut in) {
        float2 q = in.pt - in.shape.xy;
        float r = length(q);
        float aa = max(fwidth(r), 1e-3) * 0.5;
        float mark = min(abs(r - in.extra.x) - in.extra.y, r - in.extra.w);
        float cover = 1.0 - smoothstep(-aa, aa, mark);
        float low = length(q - float2(0.0, 0.75));
        float under = min(abs(low - in.extra.x) - in.extra.y, low - in.extra.w);
        float shade = 0.35 * (1.0 - smoothstep(-0.5, 1.75, under));
        float a = (cover + shade * (1.0 - cover)) * in.colour.w;
        return float4(float3(cover * in.colour.w), a);
    }

    // A rounded rectangle's signed distance (`PlacementShape.roundedBoxDistance`).
    static float flowerBox(float2 q, float2 extent, float corner) {
        float2 v = abs(q) - (extent - corner);
        return length(max(v, 0.0)) + min(max(v.x, v.y), 0.0) - corner;
    }

    // The polynomial smooth minimum over k, its blend in y (1: all of a).
    static float2 flowerSmoothMin(float a, float b, float k) {
        float h = clamp(0.5 + (b - a) / (2.0 * k), 0.0, 1.0);
        return float2(b * (1.0 - h) + a * h - k * h * (1.0 - h), h);
    }

    // One branch and its leaf (`MapFlowerBranch.distance`, `.shade`): the
    // signed distance in x, the shade in y.
    static float2 flowerBranch(float2 p, float2 core, FlowerBranch b, float curve) {
        float2 rel = p - core;
        float2 e = b.axis.zw;
        float along = rel.x * e.x + rel.y * e.y;
        float across = -rel.x * e.y + rel.y * e.x;
        float d = flowerBox(p - b.axis.xy, b.leaf.xy, b.leaf.z);
        float start = b.span.x;
        float end = b.span.y;
        if (b.profile.y > 0.0) {
            float span = max(end - start, 1e-3);
            float u = clamp((along - start) / span, 0.0, 1.0);
            float up = pow(max(u, 1e-6), b.profile.z);
            float down = pow(1.0 - u, 6.0);
            float w = b.profile.x + b.profile.y * up + b.profile.w * down * (1.0 - u);
            float slope = (b.profile.y * b.profile.z * up / max(u, 1e-6) - b.profile.w * 7.0 * down) / span;
            float side = (abs(across) - w) * rsqrt(1.0 + slope * slope);
            float ends = abs(along - (start + end) * 0.5) - span * 0.5;
            float branch = length(max(float2(ends, side), 0.0)) + min(max(ends, side), 0.0);
            d = min(branch, d);
        }
        float t = clamp(along / max(b.span.z, 1e-3), 0.0, 1.0);
        float past = smoothstep(0.0, 1.0, (along - end) / max(b.span.w - end, 1e-3));
        return float2(d, b.leaf.w * pow(max(t, 1e-4), curve) * (1.0 - past));
    }

    // A cheap lower bound of `flowerBranch`'s distance where it is positive
    // (`MapFlowerBranch.lowerBound`): the profile held under u² (or u) and
    // (1 − u), divided by the steepest its slope gets.
    static float flowerBound(float2 p, float2 core, FlowerBranch b) {
        float leaf = flowerBox(p - b.axis.xy, b.leaf.xy, b.leaf.z);
        if (b.profile.y <= 0.0) { return leaf; }
        float2 rel = p - core;
        float2 e = b.axis.zw;
        float along = rel.x * e.x + rel.y * e.y;
        float across = -rel.x * e.y + rel.y * e.x;
        float start = b.span.x;
        float end = b.span.y;
        float span = max(end - start, 1e-3);
        float u = clamp((along - start) / span, 0.0, 1.0);
        float square = b.profile.z >= 2.0 ? 1.0 : 0.0;
        float upper = b.profile.x + b.profile.w * (1.0 - u) + b.profile.y * mix(u, u * u, square);
        float rise = (b.profile.y * max(b.profile.z, 2.0) + b.profile.w * 7.0) / span;
        float side = (abs(across) - upper) * rsqrt(1.0 + rise * rise);
        float ends = abs(along - (start + end) * 0.5) - span * 0.5;
        return min(max(side, ends), leaf);
    }

    fragment float4 flowerFragment(FlowerOut in [[stage_in]], constant FlowerView &v [[buffer(1)]],
                                   const device FlowerBranch *branches [[buffer(2)]]) {
        if (in.extra.z > 1.5) { return reticleColour(in); }
        if (in.extra.z < 0.5) {
            // The field: the core's disc and every branch, merged by the
            // smooth minimum; black, its shade riding with it, its edge
            // feathered. The nearest branch by its bound merges first, then
            // the others in order, each skipped when it cannot change the
            // field; a pixel out of every branch's reach draws nothing.
            float2 core = in.shape.xy;
            float fillet = in.extra.y;
            float edge = v.view.z * 0.5;
            float d = length(in.pt - core) - in.extra.x;
            uint first = uint(in.shape.z + 0.5);
            uint count = min(uint(in.shape.w + 0.5), 16u);
            float bounds[16];
            uint best = 0u;
            float nearest = 1e9;
            for (uint i = 0u; i < count; i++) {
                bounds[i] = flowerBound(in.pt, core, branches[first + i]);
                if (bounds[i] < nearest) { nearest = bounds[i]; best = i; }
            }
            if (min(d, nearest) > edge + fillet) { discard_fragment(); }
            float shade = 0.0;
            for (uint turn = 0u; turn <= count; turn++) {
                uint i = turn == 0u ? best : turn - 1u;
                if (turn > 0u && i == best) { continue; }
                if (i >= count) { break; }
                if (bounds[i] > 0.0 && bounds[i] > d + fillet) { continue; }
                float2 one = flowerBranch(in.pt, core, branches[first + i], v.view.w);
                float2 merged = flowerSmoothMin(d, one.x, fillet);
                shade = shade * merged.y + one.y * (1.0 - merged.y);
                d = merged.x;
            }
            float a = shade * (1.0 - smoothstep(-edge, edge, d));
            if (a < 0.001) { discard_fragment(); }
            return float4(0.0, 0.0, 0.0, a);
        }
        // The dot reads "around here" (#2930): posts stand at neighbourhood
        // precision, so nothing marks an exact point — a soft white area,
        // no crisp edge, no hairline, over a wide faint shadow that keeps it
        // on the light map, the satellite imagery and the globe alike.
        float alpha = in.colour.w;
        float r = in.extra.w;
        float dist = length(in.pt - in.shape.xy);
        float fill = 0.9 * (1.0 - smoothstep(r * 0.15, r * 1.35, dist));
        float shade = 0.16 * (1.0 - smoothstep(r * 0.5, r * 2.0, length(in.pt - in.shape.xy - float2(0.0, 1.0))));
        float a = fill + shade * (1.0 - fill);
        return float4(float3(fill) * alpha, a * alpha);
    }
    """
}

// MARK: - The scene's flowers

extension MapFacesScene {
    /// The frame's flower pass (#2863): the last layout's rings, and those
    /// it dropped while they fade, from where their faces stand now — and the drifted heard face's tether (#2996), a flower of
    /// one petal on its own true point, fainter. Remembers the dots drawn, for
    /// the taps.
    func flowerPass(_ frame: MapFacesFrame) -> MapFlowerPass {
        var flowers: [MapFlowerShadows.Flower] = []
        let now = CACurrentMediaTime()
        // The gone ones: nothing left to draw.
        closingFlowers = closingFlowers.filter { $0.value.share(at: now) > 0 }
        let open = openRings()
        for (key, ring) in open.merging(closingFlowers, uniquingKeysWith: { own, _ in own })
            .sorted(by: { $0.key < $1.key }) {
            let tethered = Self.tetheredID(key)
            guard let dot = frame.placed(ring.anchor) else { continue }
            let slots = ring.petals.compactMap { model.slot(of: $0, placing: { frame.placed($0) }) }
                .filter { !$0.isDot }
            flowers.append(MapFlowerShadows.Flower(
                anchor: tethered ?? key, dot: dot.point, scale: dot.scale, petals: slots,
                strength: tethered == nil ? 1 : MapFlowerShadows.tetherStrength,
                share: open[key] == nil ? ring.share(at: now) : 1
            ))
        }
        var drawn = MapFlowerShadows.draw(flowers)
        flowerDots = drawn.dots
        // Under everything the pass draws, taken by no tap — at rest; over
        // the faces while the viewer aims (#3073, `reticleOverFaces`).
        if let reticle = reticleUnderFaces(at: CACurrentMediaTime()) {
            drawn.pass.instances.insert(reticle, at: 0)
        }
        return drawn.pass
    }

    /// A layout is about to land, `lastLayout` still the one drawn: the rings
    /// it no longer holds fade; one it holds again is open.
    func noteClosingFlowers(from old: PlacementLayout?, to new: PlacementLayout) {
        let shown = Self.drawnFlowers(new)
        // A ring whose best face changed keeps its dot: only its key is new.
        let places = Set(shown.keys.compactMap { model.records[$0]?.place })
        for (key, ring) in openRings() where shown[key] == nil {
            if let place = model.records[key]?.place, places.contains(place) { continue }
            closingFlowers[key] = ring
        }
        for key in shown.keys { closingFlowers[key] = nil }
        #if DEBUG
        if MapboxCanvas.logsTopThree, old?.flowers != new.flowers {
            let shown = new.flowers.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value.count)" }
            print("MAPFACES flowers \(shown.joined(separator: " ")) closing=\(closingFlowers.count)")
        }
        #endif
    }

    /// `layout`'s flowers and its tethers (#2996): each tether a flower of
    /// one petal, the drifted heard face, on its own true point, keyed apart
    /// (`tetheredID`) so it closes as a flower does — its face gliding home,
    /// its shadow shortening to nothing, its dot fading.
    static func drawnFlowers(_ layout: PlacementLayout?) -> [String: [String]] {
        guard let layout else { return [:] }
        var drawn = layout.flowers
        for id in layout.tethers { drawn[tetherPrefix + id] = [id] }
        return drawn
    }

    /// The face a tether's key stands for; nil for a flower's.
    static func tetheredID(_ key: String) -> String? {
        key.hasPrefix(tetherPrefix) ? String(key.dropFirst(tetherPrefix.count)) : nil
    }

    private static let tetherPrefix = "tether:"
}
