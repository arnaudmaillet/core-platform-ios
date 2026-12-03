#if DEBUG
import Foundation
import Metal
import QuartzCore

/// The faces' Metal source (#2628), compiled at run time and prewarmed.
///
/// ⚠️ NOT A `.metal` FILE: a package's `.metal` resource compiles into every
/// configuration, Release included, where no Mapbox map exists — and it
/// needs the Metal toolchain on the hosted Xcode 26 runner, which no run has
/// proven. The source compiles in DEBUG only, off the main thread, as soon as
/// the canvas is made (`MapFacesShaderCache.prewarm`): the 126 ms compile the
/// spike measured on its first frame (#2626) is paid before the style loads.
///
/// `projectAnchor` is the ONE projection: `MapFacesFrame.project` is its
/// Swift twin and `MapFacesShaderMath` its float arithmetic, line for line.
enum MapFacesShaders {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct FaceInstance {
        float2 mercHi; float2 mercLo; float4 ecef;
        float2 offset; float scale; float size;
        float alpha; float dot; uint cell; uint badge;
        uint flags; float rim; uint sheet; float sheetRate;
    };

    struct FaceUniforms {
        float4 mBase; float4 mCol0; float4 mCol1;
        float4 gBase; float4 gCol0; float4 gCol1; float4 gCol2;
        float4 eye; float4 centre; float4 ecCentre; float4 view; float4 misc; float4 rim; float4 clock;
        float4 tilt;
    };

    struct Projected { float4 clip; float visible; };

    // Mercator relative to the camera's centre (hi/lo, the nearest world
    // copy), mixed with the globe by the transition phase as in Mapbox's
    // custom-layer example, and the horizon's fade.
    static Projected projectAnchor(float2 mercHi, float2 mercLo, float3 ecef, FaceUniforms u) {
        float2 d = (mercHi - u.centre.xy) + (mercLo - u.centre.zw);
        d.x -= round(d.x);
        float4 clip = u.mBase + u.mCol0 * d.x + u.mCol1 * d.y;
        float visible = 1.0;
        float phase = u.view.w;
        if (phase > 0.0) {
            float3 de = ecef - u.ecCentre.xyz;
            float4 globe = u.gBase + u.gCol0 * de.x + u.gCol1 * de.y + u.gCol2 * de.z;
            clip = mix(clip, globe, phase);
            float c = dot(normalize(ecef), u.eye.xyz);
            visible = smoothstep(u.eye.w, u.eye.w + u.misc.x, c);
        }
        if (clip.w <= 0.0) { visible = 0.0; }
        Projected p; p.clip = clip; p.visible = visible;
        return p;
    }

    struct VOut {
        float4 position [[position]];
        float2 local;
        float radiusPx;
        float rimPx;
        float alpha;
        float dotMix;
        float2 uvOrigin;
        float2 badgeOrigin;
        uint page [[flat]];
        uint badgePage [[flat]];
        uint flags [[flat]];
        uint cell [[flat]];
        uint badge [[flat]];
        uint sheet [[flat]];
        float sheetRate [[flat]];
    };

    // Room around the disc for the badge, in radii. (It held a soft shadow
    // too until #2670; the quad keeps its size, so nothing moves.)
    constant float kMargin = 1.45;
    constant float2 kBadgeCentre = float2(-0.72, 0.72);
    constant float kBadgeRadius = 0.36;
    constant uint kNoCell = 4294967295u; // `MapFaceInstance.noCell`

    static float2 cellOrigin(uint cell, FaceUniforms u) {
        uint perRow = uint(u.misc.z);
        uint inPage = cell % uint(u.misc.w);
        return float2(float(inPage % perRow), float(inPage / perRow)) * u.misc.y;
    }

    vertex VOut faceVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                           constant FaceInstance *instances [[buffer(0)]],
                           constant FaceUniforms &u [[buffer(1)]]) {
        FaceInstance f = instances[iid];
        VOut o;
        float2 corner = float2((vid & 1u) ? 1.0 : -1.0, (vid & 2u) ? 1.0 : -1.0);
        Projected p = projectAnchor(f.mercHi, f.mercLo, f.ecef.xyz, u);
        float alpha = f.alpha * p.visible;
        o.local = corner * kMargin;
        o.flags = f.flags;
        o.cell = f.cell;
        o.badge = f.badge;
        o.sheet = f.sheet;
        o.sheetRate = f.sheetRate;
        o.alpha = alpha;
        o.dotMix = f.dot;
        // A tilted camera (#2668): smaller in the distance, never bigger
        // than flat (`MapFacesFrame.perspectiveScale`). The offset stays in
        // points: the placement's room, which the face never outgrows.
        float persp = (u.tilt.x > 0.5 && p.clip.w > 0.0) ? min(1.0, 0.5 + 0.5 * u.mBase.w / p.clip.w) : 1.0;
        float radiusPt = f.size * 0.5 * f.scale * persp;
        o.radiusPx = radiusPt * u.view.z;
        o.rimPx = f.rim * u.view.z;
        uint perPage = uint(u.misc.w);
        o.page = f.cell == kNoCell ? 0u : f.cell / perPage;
        o.uvOrigin = f.cell == kNoCell ? float2(0.0) : cellOrigin(f.cell, u);
        o.badgePage = f.badge == kNoCell ? 0u : f.badge / perPage;
        o.badgeOrigin = f.badge == kNoCell ? float2(0.0) : cellOrigin(f.badge, u);
        if ((f.flags & 1u) != 0u || alpha <= 0.002 || radiusPt <= 0.05) {
            o.position = float4(2.0, 2.0, 2.0, 1.0); // outside the clip volume: culled
            return o;
        }
        float2 offsetPt = f.offset + corner * radiusPt * kMargin;
        float4 clip = p.clip;
        clip.x += offsetPt.x * 2.0 / u.view.x * clip.w;
        clip.y -= offsetPt.y * 2.0 / u.view.y * clip.w;
        clip.z = 0.5 * clip.w; // a billboard: no depth of its own
        o.position = clip;
        return o;
    }

    // One disc's coverage at signed distance `dpx` (pixels) from its edge.
    static float coverage(float dpx) { return clamp(0.5 - dpx, 0.0, 1.0); }

    // The signed distance to the face's outline, in its radii: the app's
    // rounded tile (#2673), the super-ellipse |x|^n + |y|^n = 1 whose
    // exponent the corner sets (2, the circle, at a corner of 1; the tile's
    // \(MapFaceShape.tileExponent) at the square's \(MapFaceShape.squareCorner)),
    // divided by its gradient so the rim stays one width all round.
    // `MapFaceShape.outlineDistance` is its Swift twin, line for line.
    static float outline(float2 p, float corner) {
        float t = clamp((1.0 - corner) / (1.0 - \(MapFaceShape.squareCorner)), 0.0, 1.0);
        float n = 2.0 + (\(MapFaceShape.tileExponent) - 2.0) * t;
        float2 a = abs(p);
        if (n < 2.0001) { return length(p) - 1.0; }
        float g = pow(pow(a.x, n) + pow(a.y, n), 1.0 / n);
        if (g < 1e-4) { return -1.0; }
        float2 grad = pow(a / g, float2(n - 1.0));
        return (g - 1.0) / max(length(grad), 1e-4);
    }

    // The corner a face's flags carry (`MapFaceInstance.Flags.corner(of:)`).
    static float faceCorner(uint flags) { return 1.0 - float(flags >> 16) / 65535.0; }

    // A top face's sheet (#2637): the frame by time, from its slot's grid
    // (`MapFaceSheetCode`, `MapFacesSheets`).
    static float3 sheetFrame(uint sheet, float rate, float2 local, texture2d_array<float> sheets,
                             sampler s, FaceUniforms u) {
        uint count = max((sheet >> 8) & 0xFFu, 1u);
        uint frame = (uint(floor(u.clock.x * rate)) + (sheet >> 16)) % count;
        uint perRow = uint(u.clock.w);
        float2 origin = float2(float(frame % perRow) * u.clock.y, float(frame / perRow) * u.clock.z);
        float2 uv = origin + (local * 0.48 + 0.5) * u.clock.yz;
        return sheets.sample(s, uv, sheet & 0xFFu).rgb;
    }

    fragment float4 faceFragment(VOut in [[stage_in]],
                                 texture2d_array<float> atlas [[texture(0)]],
                                 texture2d_array<float> sheets [[texture(1)]],
                                 sampler s [[sampler(0)]],
                                 constant FaceUniforms &u [[buffer(1)]]) {
        // The face's outline: its circle, or its rounded square (#2648). The
        // dot stays a circle (`dpx`).
        float corner = faceCorner(in.flags);
        float r = length(in.local);
        float dpx = (r - 1.0) * in.radiusPx;
        float dpxFace = outline(in.local, corner) * in.radiusPx;
        float aDisc = coverage(dpxFace);
        // No shadow behind a face or a dot (#2670, the owner, 2026-12-02):
        // the rim sets it off the map, and nothing is drawn outside it.

        // The face: a rim, the picture inside it.
        float inside = coverage(dpxFace + in.rimPx);
        float3 picture = float3(0.78, 0.78, 0.80);
        if (in.cell != kNoCell) {
            float2 uv = in.uvOrigin + (in.local * 0.48 + 0.5) * u.misc.y;
            picture = atlas.sample(s, uv, in.page).rgb;
        }
        if (in.sheet != kNoCell) {
            picture = sheetFrame(in.sheet, in.sheetRate, in.local, sheets, s, u);
        }
        if ((in.flags & 4u) != 0u) { picture *= 0.55; }
        float3 rim = (in.flags & 2u) != 0u ? float3(1.0) - u.rim.rgb : u.rim.rgb;
        float4 face = float4(mix(rim, picture, inside) * aDisc, aDisc);

        // The hollow dot: a white ring with a dark hairline round it.
        float ringPx = max(in.rimPx, 1.0);
        float outer = coverage(dpx);
        float hole = coverage(dpx + ringPx);
        float ringA = outer * (1.0 - hole);
        float edge = coverage(dpx - 0.5 * u.view.z) * (1.0 - outer);
        float4 dotColor = float4(float3(1.0) * ringA, ringA) + float4(0.0, 0.0, 0.0, 0.35 * edge);

        float4 color = mix(face, dotColor, in.dotMix);

        // The badge, lower left, over the rim: a second atlas lookup — on a
        // rounded square, on its lower-left corner's arc (the same point on
        // the circle).
        if (in.badge != kNoCell && in.dotMix < 0.999) {
            float2 bl = (in.local - (float2(corner - 1.0, 1.0 - corner) + kBadgeCentre * corner)) / kBadgeRadius;
            float bpx = (length(bl) - 1.0) * in.radiusPx * kBadgeRadius;
            float aBadge = coverage(bpx) * (1.0 - in.dotMix);
            float bInside = coverage(bpx + 1.0 * u.view.z);
            float2 buv = in.badgeOrigin + (bl * 0.48 + 0.5) * u.misc.y;
            float3 art = atlas.sample(s, buv, in.badgePage).rgb;
            float4 badge = float4(mix(float3(1.0), art, bInside) * aBadge, aBadge);
            color = badge + color * (1.0 - badge.a);
        }
        return color * in.alpha;
    }
    """

    static let vertexName = "faceVertex"
    static let fragmentName = "faceFragment"
}

/// The faces' library and pipelines, compiled once per process and off the
/// main thread (`prewarm`), so the custom layer's first frame finds them
/// ready. A frame that comes first compiles in place, as the spike did.
final class MapFacesShaderCache: @unchecked Sendable {
    static let shared = MapFacesShaderCache()

    /// The pipeline's formats: Mapbox's colour and depth attachments.
    struct Key: Hashable {
        let color: MTLPixelFormat
        let depth: MTLPixelFormat
        let samples: Int
    }

    private let lock = NSLock()
    private var library: MTLLibrary?
    private var pipelines: [Key: MTLRenderPipelineState] = [:]
    private var isCompiling = false
    /// How long the compile took, in ms, and where (for the log).
    private(set) var compileMs: Double = 0

    /// Compiles the library and Mapbox's usual pipeline in the background.
    func prewarm() {
        lock.lock()
        let started = isCompiling || library != nil
        isCompiling = true
        lock.unlock()
        guard !started, let device = MTLCreateSystemDefaultDevice() else { return }
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let begin = CACurrentMediaTime()
            guard let compiled = try? device.makeLibrary(source: MapFacesShaders.source, options: nil) else { return }
            lock.lock()
            if library == nil { library = compiled }
            compileMs = (CACurrentMediaTime() - begin) * 1000
            lock.unlock()
            _ = pipeline(device: device, key: Key(color: .bgra8Unorm, depth: .depth32Float_stencil8, samples: 1))
        }
    }

    /// The library for `device`, compiled now if the prewarm has not landed.
    func library(device: MTLDevice) -> MTLLibrary? {
        lock.lock()
        if let library, library.device === device {
            lock.unlock()
            return library
        }
        lock.unlock()
        let begin = CACurrentMediaTime()
        guard let compiled = try? device.makeLibrary(source: MapFacesShaders.source, options: nil) else {
            print("[faces] shader compile failed")
            return nil
        }
        lock.lock()
        library = compiled
        compileMs = (CACurrentMediaTime() - begin) * 1000
        lock.unlock()
        return compiled
    }

    /// The pipeline for `key`, made once.
    func pipeline(device: MTLDevice, key: Key) -> MTLRenderPipelineState? {
        lock.lock()
        if let cached = pipelines[key], cached.device === device {
            lock.unlock()
            return cached
        }
        lock.unlock()
        guard let library = library(device: device),
              let vertex = library.makeFunction(name: MapFacesShaders.vertexName),
              let fragment = library.makeFunction(name: MapFacesShaders.fragmentName) else { return nil }
        let descriptor = Self.descriptor(key: key, vertex: vertex, fragment: fragment)
        do {
            let state = try device.makeRenderPipelineState(descriptor: descriptor)
            lock.lock()
            pipelines[key] = state
            lock.unlock()
            return state
        } catch {
            print("[faces] pipeline not made: \(error)")
            return nil
        }
    }

    /// Premultiplied alpha over Mapbox's frame, its depth and stencil
    /// attachments declared and never written.
    private static func descriptor(
        key: Key, vertex: MTLFunction, fragment: MTLFunction
    ) -> MTLRenderPipelineDescriptor {
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.label = "map-faces"
        descriptor.vertexFunction = vertex
        descriptor.fragmentFunction = fragment
        descriptor.rasterSampleCount = key.samples
        if let color = descriptor.colorAttachments[0] {
            color.pixelFormat = key.color
            color.isBlendingEnabled = true
            color.rgbBlendOperation = .add
            color.alphaBlendOperation = .add
            color.sourceRGBBlendFactor = .one
            color.sourceAlphaBlendFactor = .one
            color.destinationRGBBlendFactor = .oneMinusSourceAlpha
            color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        }
        switch key.depth {
        case .depth32Float_stencil8:
            descriptor.depthAttachmentPixelFormat = key.depth
            descriptor.stencilAttachmentPixelFormat = key.depth
        case .depth32Float, .depth16Unorm:
            descriptor.depthAttachmentPixelFormat = key.depth
        case .stencil8:
            descriptor.stencilAttachmentPixelFormat = key.depth
        default:
            break
        }
        return descriptor
    }
}
#endif
