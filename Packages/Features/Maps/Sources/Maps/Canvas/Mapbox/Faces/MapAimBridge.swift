import CoreGraphics
import Foundation

/// The swipe's DOTTED BRIDGE (#2906, the owner's pick, 2026-12-13): while
/// the finger is down, a row of dots in the halo's gradient — violet at the
/// selection, cyan at the target — runs from the selection's halo edge to
/// the target's pre-halo edge (`MapPreHalo`), or to the edge light's short
/// arc where the line toward a target off the screen leaves it (#2832).
///
/// - **Dots, not a line:** a coloured line reads as a road on a map, and
///   the flower's grey tethers (#2863) mean "all of these are here". The
///   bridge means "you are going there": evenly spaced dots growing toward
///   the target, drifting slowly its way; still under Reduce Motion.
/// - **Under the faces, above the map**, in the faces' layer.
/// - **At the release** the travelling drop (#2792) runs along it — its
///   straight line (`MapHaloHandoff.begin(preHalo:)`) — and the dots fade
///   behind the drop; it is gone once the drop lands.
///
/// Pure, stepped each frame: the scene places its ends from the faces where
/// they are drawn (`ends`), the shader draws its dots
/// (`MapAimBridgeShaders`).
struct MapAimBridge: Equatable {
    /// Where it goes: face `id`'s pre-halo (standing at `point` if its face
    /// is not drawn), or a point on the screen's edge.
    enum End: Equatable {
        case face(String, CGPoint)
        case edge(CGPoint)
    }

    /// A released step's run: the drop goes from face `from` to face `to`.
    struct Run: Equatable {
        let from: String
        let to: String
    }

    // MARK: - Its look

    /// The dots' pitch, and their first and last diameters (points).
    static let spacing = 10.0
    static let firstDiameter = 2.0
    static let lastDiameter = 3.5
    /// The first dot stands past the selection's glow at rest, the last
    /// just off the pre-halo's ring (points from each end).
    static let startClearance = Double(MapFaceHalo.restReach) + 1
    static let endClearance = 2.0
    /// How fast the dots drift toward the target (points a second).
    static let drift = 14.0
    /// How long it takes to show and to go (s).
    static let fadeIn = 0.12
    static let fadeOut = 0.18
    /// How far behind the drop the dots take to fade (points).
    static let wake = 2 * spacing

    // MARK: - Its state

    /// Where it goes, kept while it fades out.
    private(set) var end: End?
    /// Whether the swipe aims somewhere now.
    private(set) var isAimed = false
    /// The released step's drop running along it, if one does.
    private(set) var run: Run?
    /// How much of it shows, 0…1, linear in time.
    private(set) var opacity: Double = 0
    /// How far the dots have drifted, within one pitch (points).
    private(set) var phase: Double = 0

    /// The swipe aims at `end` now (nil: nothing; it fades out).
    mutating func aim(_ end: End?) {
        if let end { self.end = end }
        isAimed = end != nil
        if end != nil { run = nil }
    }

    /// A step released from `from` onto `to`: the drop runs along it.
    mutating func release(from: String, to: String) {
        guard end != nil, opacity > 0 else { return }
        run = Run(from: from, to: to)
    }

    /// The drop landed (or went out): the bridge is gone.
    mutating func finish() {
        self = MapAimBridge()
    }

    /// One frame, `elapsed` seconds after the last. Reduce Motion: no drift.
    mutating func step(elapsed: Double, reduceMotion: Bool) {
        let elapsed = max(0, min(elapsed, 0.1))
        if isAimed || run != nil {
            opacity = min(1, opacity + elapsed / Self.fadeIn)
        } else {
            opacity = max(0, opacity - elapsed / Self.fadeOut)
            if opacity == 0 { end = nil }
        }
        if !reduceMotion {
            phase = (phase + elapsed * Self.drift).truncatingRemainder(dividingBy: Self.spacing)
        }
    }

    /// Whether it shows now.
    var isShown: Bool { end != nil && opacity > 0 }

    /// Whether it still asks for frames: fading, or drifting while shown.
    func isMoving(reduceMotion: Bool) -> Bool {
        if isAimed || run != nil { return opacity < 1 || !reduceMotion }
        return opacity > 0
    }

    // MARK: - Its ends

    /// Its ends between two halos: on the edge of `from`'s shape and of
    /// `to`'s (`MapHaloShape.edgePoint`), on the line between their centres.
    /// Nil when the two overlap there.
    static func ends(
        from: MapHaloShape, to: MapHaloShape,
        pixelsPerPoint: Double = MapHaloHandoffUniforms.defaultPixelsPerPoint
    ) -> (start: CGPoint, end: CGPoint)? {
        guard let start = from.edgePoint(toward: to.centre, pixelsPerPoint: pixelsPerPoint),
              let end = to.edgePoint(toward: from.centre, pixelsPerPoint: pixelsPerPoint),
              runsForward(start, end, from: from.centre, to: to.centre) else { return nil }
        return (start, end)
    }

    /// Its ends from `from`'s halo edge to `point` (the edge's arc, or a
    /// target with no face drawn). Nil when `point` is inside the halo.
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

    /// Its numbers from `start` to `end`; `drop`, where the released step's
    /// drop is now — the dots behind it fade.
    func uniforms(
        start: CGPoint, end: CGPoint, drop: CGPoint?, viewSize: CGSize, pixelsPerPoint: Double
    ) -> MapAimBridgeUniforms {
        let wayX = Double(end.x - start.x), wayY = Double(end.y - start.y)
        let length = max((wayX * wayX + wayY * wayY).squareRoot(), 1e-6)
        // How far along it the drop has gone (points from its start; -1 none).
        var erased = -1.0
        if let drop {
            let alongX: Double = Double(drop.x - start.x) * wayX
            let alongY: Double = Double(drop.y - start.y) * wayY
            erased = (alongX + alongY) / length
        }
        return MapAimBridgeUniforms(
            ends: SIMD4(Float(start.x), Float(start.y), Float(end.x), Float(end.y)),
            view: SIMD4(Float(viewSize.width), Float(viewSize.height), Float(opacity), Float(phase)),
            dots: SIMD4(Float(Self.spacing), Float(Self.firstDiameter), Float(Self.lastDiameter), Float(erased)),
            margins: SIMD4(
                Float(Self.startClearance), Float(Self.endClearance), Float(Self.wake), Float(pixelsPerPoint)
            )
        )
    }
}

/// The bridge's numbers, the MSL `BridgeUniforms`' twin (#2906).
struct MapAimBridgeUniforms: Equatable {
    /// xy its start, zw its end (points).
    var ends = SIMD4<Float>()
    /// xy the view (points), z how much of it shows, w how far its dots have
    /// drifted (points).
    var view = SIMD4<Float>()
    /// x the dots' pitch, y the first dot's diameter, z the last's (points),
    /// w how far along the released step's drop has gone (points; under 0,
    /// none).
    var dots = SIMD4<Float>()
    /// x the first dot's clearance from the start, y the last's from the end,
    /// z how far behind the drop the dots fade (points); w the screen's
    /// pixels per point.
    var margins = SIMD4<Float>()
}

/// The bridge's dots (#2906): one quad round it, each pixel drawn from the
/// nearest dot. Evenly spaced from its start's clearance, drifting toward
/// its end, a dot fades in over one pitch where it appears and out over one
/// pitch where it goes, so the drift never pops one. Appended to the faces'
/// library, whose halo colours it uses.
enum MapAimBridgeShaders {
    static let vertexName = "bridgeVertex"
    static let fragmentName = "bridgeFragment"

    static let source = """

    struct BridgeUniforms { float4 ends; float4 view; float4 dots; float4 margins; };

    struct BridgeOut {
        float4 position [[position]];
        float2 pt;
    };

    vertex BridgeOut bridgeVertex(uint vid [[vertex_id]], constant BridgeUniforms &b [[buffer(1)]]) {
        float2 corner = float2((vid & 1u) ? 1.0 : 0.0, (vid & 2u) ? 1.0 : 0.0);
        float pad = b.dots.z + 2.0;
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
        float first = b.margins.x;
        float last = len - b.margins.y;
        if (len < 1.0 || last <= first) { discard_fragment(); }
        float2 dir = way / len;
        float2 rel = in.pt - b.ends.xy;
        float along = dot(rel, dir);
        float across = dot(rel, float2(-dir.y, dir.x));
        float pitch = max(b.dots.x, 1.0);
        // The nearest dot, drifted toward the end.
        float centre = first + b.view.w + round((along - first - b.view.w) / pitch) * pitch;
        float fade = clamp((centre - first) / pitch, 0.0, 1.0) * clamp((last - centre) / pitch, 0.0, 1.0);
        // Released, the dots behind the drop fade over its wake.
        if (b.dots.w >= 0.0) {
            fade *= clamp((centre - (b.dots.w - b.margins.z)) / max(b.margins.z, 1.0), 0.0, 1.0);
        }
        float at = clamp(centre / len, 0.0, 1.0);
        float radius = 0.5 * mix(b.dots.y, b.dots.z, at);
        float dpx = (length(float2(along - centre, across)) - radius) * b.margins.w;
        float alpha = clamp(0.5 - dpx, 0.0, 1.0) * fade * b.view.z;
        if (alpha <= 0.0) { discard_fragment(); }
        return float4(mix(kHaloStart, kHaloEnd, at) * alpha, alpha);
    }
    """
}
