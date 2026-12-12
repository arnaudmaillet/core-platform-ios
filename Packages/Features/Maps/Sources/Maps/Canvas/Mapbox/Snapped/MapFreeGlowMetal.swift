import Metal
import QuartzCore
import UIKit

// The free mode's edge light in UIKit + Metal (#2809; the owner 2026-12-09
// kept it over a SwiftUI rendering: the app is UIKit). The "Siri animation
// using mesh gradient" prototype's look, transposed, drawn by one fragment
// shader in a layer of its own over the map and beneath the chrome:
//
// - the mesh gradient — our nine colours at the nine drifting points
//   (`MapFreeGlowLook`), blended smoothly (the prototype's SwiftUI mesh is a
//   bicubic patch whose maths are not public: this is its look);
// - the soft edge — the distance to the swaying outline, concentric with
//   the display's corners, faded over the blur's width instead of blurring
//   a picture each frame; the light whole at the screen's very edge (the
//   owner 2026-12-09: edge to edge, no white rim).
//
// It draws only while it shows or moves (its own display link), and never
// asks Mapbox for a frame.

/// What the shader reads, laid out as `GlowUniforms`.
private struct MapFreeGlowUniforms {
    /// xy: the view in points; z: the soft edge's fade, in blurs; w: the
    /// light's opacity.
    var view: SIMD4<Float>
    /// x: the soft edge's blur (points); y: the edge's inset; z, w: unused
    /// (the rim's blur and the display's corner, should the rim come back).
    var edge: SIMD4<Float>
    /// The swipe's arc (#2832): xy the point on the edge, z its half
    /// length (points), w 1 when only that stretch of the light shows.
    var arc: SIMD4<Float>
    /// The nine points (xy, view points) and colours (rgb).
    var points: MapFreeGlowNine
    var colours: MapFreeGlowNine
}

/// Nine `float4`s laid out as the shader's `float4 x[9]`: nine stored
/// SIMD4s, contiguous and 16-byte aligned, as a tuple would be.
private struct MapFreeGlowNine {
    var v0, v1, v2, v3, v4, v5, v6, v7, v8: SIMD4<Float>

    init(_ values: [SIMD4<Float>]) {
        let value = { (index: Int) in values.indices.contains(index) ? values[index] : .zero }
        v0 = value(0)
        v1 = value(1)
        v2 = value(2)
        v3 = value(3)
        v4 = value(4)
        v5 = value(5)
        v6 = value(6)
        v7 = value(7)
        v8 = value(8)
    }
}

/// The edge light, drawn by Metal.
@MainActor
final class MapFreeGlowMetalView: UIView, MapFreeIndicator {
    override class var layerClass: AnyClass { CAMetalLayer.self }
    private var metalLayer: CAMetalLayer { layer as! CAMetalLayer } // swiftlint:disable:this force_cast

    private let tuning: MapFreeModeTuning
    private let device = MTLCreateSystemDefaultDevice()
    private lazy var queue = device?.makeCommandQueue()
    private var pipeline: MTLRenderPipelineState?
    private var link: CADisplayLink?
    private let epoch = CACurrentMediaTime()
    /// The transition: from `from` to `to` (0 off, 1 on) since `since`.
    private var from: Double = 0
    private var to: Double = 0
    private var since: CFTimeInterval = 0
    private var settled: (() -> Void)?
    private let reduceMotion = UIAccessibility.isReduceMotionEnabled
    /// A short stretch of the light only (#2832): the swipe's arc toward a
    /// target off the screen, at `arcPoint` on the edge. Never the free
    /// mode's frame: whole at once, no scaling in.
    private let isArc: Bool
    private var arcPoint = CGPoint.zero
    private let arcLength: CGFloat

    init(tuning: MapFreeModeTuning = .standard, arcLength: CGFloat? = nil) {
        self.tuning = tuning
        isArc = arcLength != nil
        self.arcLength = arcLength ?? 0
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        isOpaque = false
        metalLayer.device = device
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.isOpaque = false
        metalLayer.framebufferOnly = true
        metalLayer.contentsScale = UIScreen.main.scale
        // The display's corner, read back in layout (`MapFreeGlowLook`).
        cornerConfiguration = .corners(radius: .containerConcentric())
        makePipeline()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = window?.screen.scale ?? UIScreen.main.scale
        metalLayer.contentsScale = scale
        metalLayer.drawableSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        if link != nil { draw(at: CACurrentMediaTime()) }
    }

    // MARK: - MapFreeIndicator

    func show(from point: CGPoint, wave: MapFreeWave) {
        transition(to: 1)
    }

    func hide(into point: CGPoint, wave: MapFreeWave, completion: @escaping () -> Void) {
        settled = completion
        transition(to: 0)
    }

    // MARK: - The swipe's arc (#2832)

    /// The arc at `point` on the edge: it fades in, then slides with the
    /// point.
    func showArc(at point: CGPoint) {
        arcPoint = point
        if to != 1 { return transition(to: 1) }
        if link == nil { draw(at: CACurrentMediaTime()) }
    }

    /// The arc fades out.
    func hideArc() {
        guard to != 0 else { return }
        transition(to: 0)
    }

    /// The transition's length: the arc's quick, the frame's the tuning's.
    private var span: Double { isArc ? 0.18 : (reduceMotion ? 0.25 : tuning.transition) }

    private func transition(to target: Double) {
        let now = CACurrentMediaTime()
        from = progress(at: now)
        to = target
        since = now
        startLink()
    }

    /// 0 off … 1 on, eased in and out over `transition`.
    private func progress(at now: CFTimeInterval) -> Double {
        let t = span > 0 ? (now - since) / span : 1
        return from + (to - from) * MapFreeGlowLook.easeInOut(t)
    }

    // MARK: - Frames

    private func startLink() {
        guard link == nil else { return }
        let link = CADisplayLink(target: MapFreeGlowTicker(self), selector: #selector(MapFreeGlowTicker.tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    fileprivate func tick() {
        let now = CACurrentMediaTime()
        draw(at: now)
        // Off and settled: nothing more to draw till the next time.
        if to == 0, now - since >= span {
            link?.invalidate()
            link = nil
            settled?()
            settled = nil
        } else if reduceMotion, now - since >= span {
            // Still once on: no drift, no wobble — one frame is enough.
            link?.invalidate()
            link = nil
        }
    }

    private func draw(at now: CFTimeInterval) {
        guard let pipeline, let queue, bounds.width > 0, bounds.height > 0,
              let drawable = metalLayer.nextDrawable() else { return }
        var uniforms = uniforms(at: now)
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        guard let buffer = queue.makeCommandBuffer(),
              let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<MapFreeGlowUniforms>.stride, index: 0)
        var outline = outline(at: now)
        encoder.setFragmentBytes(&outline, length: MemoryLayout<SIMD4<Float>>.stride * outline.count, index: 1)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }

    private func uniforms(at now: CFTimeInterval) -> MapFreeGlowUniforms {
        let size = bounds.size
        let p = progress(at: now)
        let t = reduceMotion ? 0 : (now - epoch) * tuning.drift
        // The gradient drawn 1.3 times the view, about its centre.
        let points = MapFreeGlowLook.points(t: Float(t)).map { point in
            SIMD4<Float>(
                Float(size.width) * (0.5 + (point.x - 0.5) * 1.3),
                Float(size.height) * (0.5 + (point.y - 0.5) * 1.3), 0, 0
            )
        }
        let colours = MapFreeGlowLook.colours.map { hex in
            SIMD4<Float>(
                Float((hex >> 16) & 0xFF) / 255, Float((hex >> 8) & 0xFF) / 255, Float(hex & 0xFF) / 255, 1
            )
        }
        // The soft edge scaled about the centre, 1.2 off → 1 on, its blur 8 → 28.
        // The arc is the whole light's stretch: never scaled or blurred in.
        let shape = isArc ? 1 : CGFloat(p)
        let blur = tuning.edgeBlurOff + (tuning.edgeBlurOn - tuning.edgeBlurOff) * shape
        return MapFreeGlowUniforms(
            view: SIMD4(Float(size.width), Float(size.height), tuning.softness, Float(p) * tuning.glowOpacity),
            edge: SIMD4(
                Float(blur), Float(tuning.edgeInset), Float(tuning.rimBlur),
                Float(MapFreeGlowLook.displayCorner(of: self))
            ),
            arc: SIMD4(Float(arcPoint.x), Float(arcPoint.y), Float(arcLength / 2), isArc ? 1 : 0),
            points: MapFreeGlowNine(points),
            colours: MapFreeGlowNine(colours)
        )
    }

    /// The soft edge's outline at `now`, scaled about the centre (1.2 off →
    /// 1 on), its corner concentric with the display's.
    private func outline(at now: CFTimeInterval) -> [SIMD4<Float>] {
        let size = bounds.size
        let p = progress(at: now)
        let t = reduceMotion ? 0 : (now - epoch) * tuning.drift
        let scale = isArc ? 1 : tuning.edgeScaleOff + (1 - tuning.edgeScaleOff) * CGFloat(p)
        let centre = CGPoint(x: size.width / 2, y: size.height / 2)
        let corner = MapFreeGlowLook.displayCorner(of: self) - tuning.edgeInset
        return MapFreeGlowLook.edge(
            size: size, inset: tuning.edgeInset, corner: corner, wobble: tuning.wobble, t: t
        ).map { point in
            SIMD4<Float>(
                Float(centre.x + (point.x - centre.x) * scale), Float(centre.y + (point.y - centre.y) * scale), 0, 0
            )
        }
    }

    // MARK: - The shader

    private func makePipeline() {
        guard let device else { return }
        let library: MTLLibrary
        do {
            library = try device.makeLibrary(source: Self.source, options: nil)
        } catch {
            #if DEBUG
            print("[free-glow] shader not compiled: \(error)")
            #endif
            return
        }
        guard let vertex = library.makeFunction(name: "glowVertex"),
              let fragment = library.makeFunction(name: "glowFragment") else { return }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.label = "map-free-glow"
        descriptor.vertexFunction = vertex
        descriptor.fragmentFunction = fragment
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipeline = try? device.makeRenderPipelineState(descriptor: descriptor)
    }

    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct GlowUniforms {
        float4 view;         // xy: points; z: the soft fade, in blurs; w: opacity
        float4 edge;         // x: the soft edge's blur; y: its inset from the screen
        float4 arc;          // xy: the swipe's arc's point; z: its half length; w: 1 the arc only
        float4 points[9];
        float4 colours[9];
    };

    constant int kOutline = 40;

    struct GOut {
        float4 position [[position]];
        float2 uv;
    };

    vertex GOut glowVertex(uint vid [[vertex_id]]) {
        float2 corner = float2((vid & 1u) ? 1.0 : 0.0, (vid & 2u) ? 1.0 : 0.0);
        GOut o;
        o.uv = corner;
        o.position = float4(corner.x * 2.0 - 1.0, 1.0 - corner.y * 2.0, 0.0, 1.0);
        return o;
    }

    // The signed distance to the swaying outline: negative inside.
    static float outlineDistance(float2 p, constant float4 *outline) {
        float d = INFINITY;
        bool inside = false;
        for (int i = 0, j = kOutline - 1; i < kOutline; j = i, i++) {
            float2 a = outline[i].xy, b = outline[j].xy;
            float2 e = b - a, w = p - a;
            float2 q = w - e * clamp(dot(w, e) / max(dot(e, e), 1e-4), 0.0, 1.0);
            d = min(d, dot(q, q));
            if ((a.y > p.y) != (b.y > p.y) && p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x) {
                inside = !inside;
            }
        }
        return (inside ? -1.0 : 1.0) * sqrt(d);
    }

    fragment float4 glowFragment(GOut in [[stage_in]], constant GlowUniforms &u [[buffer(0)]],
                                 constant float4 *outline [[buffer(1)]]) {
        float2 size = u.view.xy;
        float2 p = in.uv * size;
        // Outside the map's soft edge, the light: the prototype's blur of the
        // edge's picture, as a fade over the blur's width.
        float soft = max(u.edge.x, 0.5) * u.view.z;
        // Whole at the screen's very edge (the owner 2026-12-09: edge to
        // edge) — the outline lies `inset` in from it — fading in over the
        // map across the soft edge's width.
        // Squared: a long, gentle tail into the map, no visible inner edge.
        float light = smoothstep(-soft, u.edge.y, outlineDistance(p, outline));
        light *= light;
        float alpha = light * u.view.w;
        // The swipe's arc (#2832): only the light near its point on the
        // edge, fading out at both ends — it follows a corner's curve.
        if (u.arc.w > 0.5) {
            float2 off = (p - u.arc.xy) / max(u.arc.z, 1.0);
            alpha *= exp(-dot(off, off) * 2.0);
        }
        if (alpha < 0.002) { discard_fragment(); }
        // The mesh: each colour weighs by its point's nearness.
        float3 colour = float3(0.0);
        float total = 0.0;
        float spread = 0.42 * max(size.x, size.y);
        for (int i = 0; i < 9; i++) {
            float2 d = (p - u.points[i].xy) / spread;
            float weight = exp(-dot(d, d) * 2.0);
            colour += u.colours[i].rgb * weight;
            total += weight;
        }
        colour /= max(total, 1e-4);
        return float4(colour * alpha, alpha);
    }
    """
}

/// The display link's target, weakly holding the view (a link retains its
/// target).
@MainActor
private final class MapFreeGlowTicker: NSObject {
    weak var view: MapFreeGlowMetalView?

    init(_ view: MapFreeGlowMetalView) {
        self.view = view
    }

    @objc func tick(_ link: CADisplayLink) {
        guard let view else { return link.invalidate() }
        view.tick()
    }
}
