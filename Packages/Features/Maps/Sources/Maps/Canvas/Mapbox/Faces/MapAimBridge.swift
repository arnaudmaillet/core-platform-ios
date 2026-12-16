import CoreGraphics
import Foundation

/// The aim's BRIDGE THAT FILLS (#2982, r24, the owner's design 2026-12-16;
/// #2906's dotted bridge before it): while a finger aims, a stroke in the
/// halo's gradient — violet at the heard face, cyan at the target — runs
/// from the heard face's visible edge to the target's, on the line between
/// them, or to the edge thumbnail of a target off the screen.
///
/// - **It fills** from the heard face toward the target with the gesture's
///   progress toward the step (`MapStepScrub.commitProgress`): full, a
///   release now steps; short of it, a release cancels. The rest shows
///   faint from the aim's start, so the link reads at once. The fill is the
///   progress itself, no flourish (Reduce Motion alike).
/// - **A new target** re-aims it at once; **a cancel** fades it quickly.
/// - **A commit** hands it to the halo: the travelling drop (`MapHaloHandoff`)
///   runs along it and erases it behind itself; where no drop travels
///   (Reduce Motion, too far), it fades.
/// - **Drawn over the halo's pass, under the faces it lifts** (the heard face
///   and the target), so it shows over the heard face's glow.
///
/// Pure, stepped each frame: the scene places its ends from the faces where
/// they are drawn (`ends`), the shader draws it (`MapAimBridgeShaders`).
struct MapAimBridge: Equatable {
    /// Where it goes: face `id` (its edge where it is drawn), or a point on
    /// the screen (the edge thumbnail of a target off it).
    enum End: Equatable {
        case face(String)
        case edge(CGPoint)
    }

    /// A committed step's run: the drop goes from face `from` to face `to`.
    struct Run: Equatable {
        let from: String
        let to: String
    }

    /// Where it goes, kept while it fades out.
    private(set) var end: End?
    /// How full it is, 0…1.
    private(set) var fill = 0.0
    /// Whether the swipe aims somewhere now.
    private(set) var isAimed = false
    /// The committed step's drop running along it, and since when (s).
    private(set) var run: Run?
    private(set) var released = 0.0
    /// Whether that drop has set off along it: once it has landed (or gone),
    /// the bridge behind it is erased whole.
    private(set) var dropRan = false
    /// How much of it shows, 0…1, linear in time.
    private(set) var opacity = 0.0

    /// The swipe aims at `end` now, `fill` full (nil: at nothing; it fades).
    mutating func aim(_ end: End?, fill: Double) {
        isAimed = end != nil
        guard let end else { return }
        self.end = end
        self.fill = min(max(fill, 0), 1)
        run = nil
    }

    /// The finger lifted: a commit from face `from` runs the drop along it;
    /// a cancel fades it.
    mutating func release(from: String?, commits: Bool) {
        isAimed = false
        guard commits, let from, case .face(let to)? = end, opacity > 0 else { return }
        run = Run(from: from, to: to)
        released = 0
        dropRan = false
        fill = 1
    }

    /// One frame, `elapsed` seconds after the last; `dropHeading`, the
    /// travelling halo heads for its run's face.
    mutating func step(elapsed: Double, dropHeading: Bool, tuning: MapAimCueTuning) {
        let elapsed = max(0, min(elapsed, 0.1))
        // The drop landed: all of it behind the drop, erased.
        if run != nil, dropRan, !dropHeading {
            self = MapAimBridge()
            return
        }
        if dropHeading { dropRan = true }
        let holds = isAimed || (run != nil && (dropHeading || released < tuning.releaseGrace))
        if run != nil { released += elapsed }
        if holds {
            opacity = min(1, opacity + elapsed / tuning.fadeIn)
            return
        }
        opacity = max(0, opacity - elapsed / tuning.fadeOut)
        if opacity == 0 { self = MapAimBridge() }
    }

    /// Whether it shows now.
    var isShown: Bool { end != nil && opacity > 0 }

    /// Whether it still asks for frames.
    var isMoving: Bool { isAimed ? opacity < 1 : end != nil }

    // MARK: - Its ends

    /// Its ends between two faces: on `from`'s visible edge and `to`'s
    /// (`MapHaloShape.edgePoint`), on the line between their centres. Nil
    /// when the two overlap there.
    static func ends(
        from: MapHaloShape, to: MapHaloShape,
        pixelsPerPoint: Double = MapHaloHandoffUniforms.defaultPixelsPerPoint
    ) -> (start: CGPoint, end: CGPoint)? {
        guard let start = from.edgePoint(toward: to.centre, pixelsPerPoint: pixelsPerPoint),
              let end = to.edgePoint(toward: from.centre, pixelsPerPoint: pixelsPerPoint),
              runsForward(start, end, from: from.centre, to: to.centre) else { return nil }
        return (start, end)
    }

    /// Its ends from `from`'s visible edge to `point`. Nil when `point` is
    /// inside it.
    static func ends(
        from: MapHaloShape, toward point: CGPoint,
        pixelsPerPoint: Double = MapHaloHandoffUniforms.defaultPixelsPerPoint
    ) -> (start: CGPoint, end: CGPoint)? {
        guard let start = from.edgePoint(toward: point, pixelsPerPoint: pixelsPerPoint),
              runsForward(start, point, from: from.centre, to: point) else { return nil }
        return (start, point)
    }

    private static func runsForward(_ start: CGPoint, _ end: CGPoint, from: CGPoint, to: CGPoint) -> Bool {
        let wayX = Double(to.x - from.x), wayY = Double(to.y - from.y)
        return Double(end.x - start.x) * wayX + Double(end.y - start.y) * wayY > 0
    }

    /// Its numbers from `start` to `end`; `drop`, where the committed
    /// step's drop is now — the bridge behind it fades.
    func uniforms(
        start: CGPoint, end: CGPoint, drop: CGPoint?, viewSize: CGSize, pixelsPerPoint: Double,
        tuning: MapAimCueTuning
    ) -> MapAimBridgeUniforms {
        let wayX = Double(end.x - start.x), wayY = Double(end.y - start.y)
        let length = max((wayX * wayX + wayY * wayY).squareRoot(), 1e-6)
        // How far along it the drop has gone (points from its start; -1 none).
        var erased = -1.0
        if let drop {
            let alongX = Double(drop.x - start.x) * wayX
            let alongY = Double(drop.y - start.y) * wayY
            erased = (alongX + alongY) / length
        }
        return MapAimBridgeUniforms(
            ends: SIMD4(Float(start.x), Float(start.y), Float(end.x), Float(end.y)),
            view: SIMD4(Float(viewSize.width), Float(viewSize.height), Float(opacity), Float(fill)),
            stroke: SIMD4(
                Float(tuning.bridgeWidth), Float(tuning.bridgeFaint), Float(erased), Float(pixelsPerPoint)
            ),
            wake: SIMD4(Float(tuning.wake), 0, 0, 0)
        )
    }
}

/// The bridge's numbers, the MSL `BridgeUniforms`' twin.
struct MapAimBridgeUniforms: Equatable {
    /// xy its start, zw its end (points).
    var ends = SIMD4<Float>()
    /// xy the view (points), z how much of it shows, w how full it is.
    var view = SIMD4<Float>()
    /// x its width (points), y its unfilled part's strength, z how far along
    /// the committed step's drop has gone (points; under 0, none), w the
    /// screen's pixels per point.
    var stroke = SIMD4<Float>()
    /// x how far behind the drop it fades (points).
    var wake = SIMD4<Float>()
}

/// The bridge's stroke: one quad round it, each pixel from its distance to
/// the segment (round caps), antialiased over a pixel; whole up to the fill,
/// faint past it, the fill's front a pixel soft. Appended to the faces'
/// library, whose halo colours it uses.
enum MapAimBridgeShaders {
    static let vertexName = "bridgeVertex"
    static let fragmentName = "bridgeFragment"

    static let source = """

    struct BridgeUniforms { float4 ends; float4 view; float4 stroke; float4 wake; };

    struct BridgeOut {
        float4 position [[position]];
        float2 pt;
    };

    vertex BridgeOut bridgeVertex(uint vid [[vertex_id]], constant BridgeUniforms &b [[buffer(1)]]) {
        float2 corner = float2((vid & 1u) ? 1.0 : 0.0, (vid & 2u) ? 1.0 : 0.0);
        float pad = b.stroke.x + 2.0;
        float2 lo = min(b.ends.xy, b.ends.zw) - pad;
        float2 hi = max(b.ends.xy, b.ends.zw) + pad;
        BridgeOut o;
        o.pt = mix(lo, hi, corner);
        o.position = float4(o.pt.x / b.view.x * 2.0 - 1.0, 1.0 - o.pt.y / b.view.y * 2.0, 0.5, 1.0);
        return o;
    }

    fragment float4 bridgeFragment(BridgeOut in [[stage_in]], constant BridgeUniforms &b [[buffer(1)]]) {
        float2 way = b.ends.zw - b.ends.xy;
        float len = length(way);
        if (len < 0.5) { discard_fragment(); }
        float2 dir = way / len;
        float2 rel = in.pt - b.ends.xy;
        float along = dot(rel, dir);
        float across = dot(rel, float2(-dir.y, dir.x));
        float ppp = max(b.stroke.w, 1.0);
        float t = clamp(along, 0.0, len);
        float d = length(float2(along - t, across)) - 0.5 * b.stroke.x;
        float cover = clamp(0.5 - d * ppp, 0.0, 1.0);
        // Whole up to the fill's front, faint past it.
        float front = clamp(b.view.w, 0.0, 1.0) * len;
        float filled = clamp(0.5 - (along - front) * ppp, 0.0, 1.0);
        float strength = mix(b.stroke.y, 1.0, filled);
        // Committed, erased behind the drop over its wake.
        if (b.stroke.z >= 0.0) {
            strength *= clamp((along - b.stroke.z) / max(b.wake.x, 1.0), 0.0, 1.0);
        }
        float alpha = cover * strength * b.view.z;
        if (alpha <= 0.0) { discard_fragment(); }
        float at = clamp(along / len, 0.0, 1.0);
        return float4(mix(kHaloStart, kHaloEnd, at) * alpha, alpha);
    }
    """
}
