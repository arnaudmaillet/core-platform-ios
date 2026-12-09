import LaunchArguments
import QuartzCore
import UIKit

// The lasting free mode's look (#2809; the owner on the device, 2026-12-09,
// on the "Siri animation using mesh gradient" prototype's look, transposed:
// our colours, no darkened map, no button). A double tap on the map's ground
// sends a ripple out from the finger across the map; at once a mesh gradient
// in the halo's colours rises round the screen's edges, behind a soft,
// slowly wobbling rounded edge, with a blurred white rim — the map seen
// through a frame of light. The next double tap ripples again and lets the
// light go. The pill variant wears a glass pill under the top bar instead.

/// Every number of the free mode's look, in one place.
struct MapFreeModeTuning {
    /// The ripple (WWDC24's, "Create custom visual effects"): how far it
    /// pushes the map (points), how fast it rings and dies away, how fast it
    /// travels (points a second), and how long it is drawn.
    var rippleAmplitude: Float = 12
    var rippleFrequency: Float = 15
    var rippleDecay: Float = 8
    var rippleSpeed: Float = 2000
    var rippleDuration: TimeInterval = 1.2
    /// How much it lightens the map where it lifts: WWDC's 0.3 on a dark
    /// screen washed our light map white in one go (its wavelength is the
    /// screen's height), so a third of it.
    var rippleLight: Float = 0.1
    /// The edge light (the owner 2026-12-09: discreet — about 19 pt where
    /// the prototype's was 53, a soft fade, a calm wobble, 80% opaque): how
    /// opaque it
    /// is at most, and the map's soft edge
    /// comes in from this scale (off,
    /// past the screen) to 1 (on), its blur from `edgeBlurOff` to
    /// `edgeBlurOn` points, over `transition`, eased in and out.
    var glowOpacity: Float = 0.8
    var edgeScaleOff: CGFloat = 1.2
    var edgeBlurOff: CGFloat = 3
    var edgeBlurOn: CGFloat = 8.5
    var transition: TimeInterval = 0.9
    /// The soft edge: its inset (its corner is the display's, less that),
    /// how far its sides wobble (points), and how fast the edge and the
    /// gradient drift (radians a second).
    var edgeInset: CGFloat = 2
    var wobble: CGFloat = 1.5
    var drift: Double = 1.5
    /// How wide the soft edge's fade is, as a multiple of its blur.
    var softness: Float = 2
    /// The prototype's white rim round the screen: none (the owner
    /// 2026-12-09: the light itself reaches the screen's edge). Its width and
    /// blur, should it come back.
    var rimWidth: CGFloat = 0
    var rimBlur: CGFloat = 4

    static let standard = MapFreeModeTuning()
}

/// The edge light's look (`MapFreeGlowMetalView`): the mesh's colours and
/// drifting points, and the soft edge's swaying outline.
enum MapFreeGlowLook {
    /// Our colours (the halo's violet → cyan, through its clear blue, with
    /// lighter and deeper steps between) where the prototype had a rainbow.
    static let colours: [UInt32] = [
        0x9D7BFF, 0x7235FF, 0x398DFA,
        0x00E5F5, 0x5B5BFF, 0x6FC3FF,
        0x4B1FD6, 0x00C2E0, 0xB59CFF,
    ]

    /// The mesh's nine points, in the gradient's unit square: the top row
    /// fixed, the rest drifting, each on its own slow sine within its own
    /// range — some past the screen, so the colours sweep in and out.
    static func points(t: Float) -> [SIMD2<Float>] {
        func swing(_ range: ClosedRange<Float>, _ phase: Float, _ rate: Float) -> Float {
            let middle = (range.lowerBound + range.upperBound) / 2
            let half = (range.upperBound - range.lowerBound) / 2
            return middle + half * sin(rate * t + phase)
        }
        return [
            [0, 0], [0.5, 0], [1, 0],
            [swing(-0.7...(-0.1), 0.4, 0.33), swing(0.3...0.7, 3.4, 0.97)],
            [swing(0.15...0.85, 0.2, 0.09), swing(0.25...0.8, 5.2, 0.25)],
            [swing(1.0...1.5, 0.9, 0.08), swing(0.4...0.8, 0.3, 0.63)],
            [swing(-0.8...0.0, 1.4, 0.45), swing(1.4...1.9, 3.4, 0.97)],
            [swing(0.3...0.65, 0.3, 0.77), swing(1.0...1.2, 1.2, 0.78)],
            [swing(1.0...1.5, 0.9, 0.06), swing(1.3...1.7, 0.5, 0.35)],
        ]
    }

    /// How many points the soft edge's outline holds (`edge`).
    static let outlineCount = 40

    /// The soft edge's outline in a `size` view: a rounded rectangle `inset`
    /// in, its corners `corner` round (concentric with the display's: the
    /// owner 2026-12-09, the light did not hug the screen), drawn through
    /// forty points — four along each side, six round each corner — that
    /// sway `wobble` points on long, slow sines, so each side stays even.
    static func edge(size: CGSize, inset i: CGFloat, corner: CGFloat, wobble: CGFloat, t: Double) -> [CGPoint] {
        let (w, h) = (size.width, size.height)
        let r = max(0, min(corner, min(w, h) / 2 - i))
        // Each side from its start (four points), then its corner's arc
        // from its start (six points): top, right, bottom, left.
        let sides: [(CGPoint, CGPoint, CGPoint, Double)] = [
            (CGPoint(x: i + r, y: i), CGPoint(x: w - i - r, y: i), CGPoint(x: w - i - r, y: i + r), -90),
            (CGPoint(x: w - i, y: i + r), CGPoint(x: w - i, y: h - i - r), CGPoint(x: w - i - r, y: h - i - r), 0),
            (CGPoint(x: w - i - r, y: h - i), CGPoint(x: i + r, y: h - i), CGPoint(x: i + r, y: h - i - r), 90),
            (CGPoint(x: i, y: h - i - r), CGPoint(x: i, y: i + r), CGPoint(x: i + r, y: i + r), 180),
        ]
        var points: [CGPoint] = []
        for (start, end, centre, angle) in sides {
            for k in 0..<4 {
                let f = CGFloat(k) / 4
                points.append(CGPoint(x: start.x + (end.x - start.x) * f, y: start.y + (end.y - start.y) * f))
            }
            for k in 0..<6 {
                let a = (angle + Double(k) * 15) * .pi / 180
                points.append(CGPoint(x: centre.x + r * CGFloat(cos(a)), y: centre.y + r * CGFloat(sin(a))))
            }
        }
        return points.map { point in
            CGPoint(
                x: point.x + wobble * CGFloat(sin(t + Double(point.y) * 0.015)),
                y: point.y + wobble * CGFloat(sin(t + Double(point.x) * 0.015))
            )
        }
    }

    /// The display's corner radius as `view` sees it (concentric with its
    /// container, iOS 26's `effectiveRadius`); `fallback` before it is laid
    /// out in a window.
    @MainActor
    static func displayCorner(of view: UIView, fallback: CGFloat = 55) -> CGFloat {
        let radius = view.effectiveRadius(corner: .topLeft)
        return radius > 0 ? radius : fallback
    }

    /// The transition's ease, in and out (cubic).
    static func easeInOut(_ t: Double) -> Double {
        let x = min(1, max(0, t))
        return x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
    }
}

/// Which indicator the free mode wears (`-map-free-indicator edge|pill`):
/// the edge light by default.
enum MapFreeIndicatorStyle: String {
    case edge
    case pill

    static func launch(arguments: [String] = ProcessInfo.processInfo.arguments) -> MapFreeIndicatorStyle {
        LaunchArgument.mapFreeIndicator.value(in: arguments).flatMap(Self.init(rawValue:)) ?? .edge
    }
}

/// One ripple (#2809): out from `origin` across the map, or — `inward` —
/// in from the screen's edges onto it (the free mode's end, onto the face
/// the halo goes back to). Pure timing; the faces' layer draws it
/// (`MapFreeWaveUniforms`).
struct MapFreeWave {
    let origin: CGPoint
    let size: CGSize
    let start: CFTimeInterval
    let inward: Bool
    let tuning: MapFreeModeTuning

    init(
        origin: CGPoint, in size: CGSize, start: CFTimeInterval, inward: Bool = false,
        tuning: MapFreeModeTuning = .standard
    ) {
        self.origin = origin
        self.size = size
        self.start = start
        self.inward = inward
        self.tuning = tuning
    }

    /// The farthest corner's distance from `origin`: where an inward ripple
    /// sets off.
    var reach: CGFloat {
        let corners = [CGPoint.zero, CGPoint(x: size.width, y: 0), CGPoint(x: 0, y: size.height),
                       CGPoint(x: size.width, y: size.height)]
        return corners.map { hypot($0.x - origin.x, $0.y - origin.y) }.max() ?? 0
    }

    /// Long enough to reach the farthest pixel and die away there.
    var duration: TimeInterval { tuning.rippleDuration + (inward ? 0.15 : 0) }

    func isOver(at now: CFTimeInterval) -> Bool { now - start >= duration }

    /// How far a point `distance` from the origin is pushed, `elapsed`
    /// seconds in: nothing till the ripple reaches it — out from the origin,
    /// or in from `reach` (an inward one) — then a sine dying away.
    static func push(
        distance: Float, elapsed: Float, inwardFrom reach: Float? = nil, tuning: MapFreeModeTuning = .standard
    ) -> Float {
        let travel = reach.map { max(0, $0 - distance) } ?? distance
        let time = max(0, elapsed - travel / tuning.rippleSpeed)
        return tuning.rippleAmplitude * sin(tuning.rippleFrequency * time) * exp(-tuning.rippleDecay * time)
    }

    /// What the shader reads at `now`.
    func uniforms(at now: CFTimeInterval) -> MapFreeWaveUniforms {
        MapFreeWaveUniforms(
            view: SIMD4(Float(size.width), Float(size.height), Float(now - start), 0),
            origin: SIMD4(Float(origin.x), Float(origin.y), inward ? 1 : 0, Float(reach)),
            ripple: SIMD4(tuning.rippleAmplitude, tuning.rippleFrequency, tuning.rippleDecay, tuning.rippleSpeed),
            light: SIMD4(tuning.rippleLight, 0, 0, 0)
        )
    }
}

/// The ripple's uniforms, as the shader lays them out (`WaveUniforms`).
struct MapFreeWaveUniforms: Equatable {
    /// x, y: the screen in points; z: seconds since the tap.
    var view: SIMD4<Float>
    /// x, y: the tap (or, inward, where it closes in); z: 1 inward; w: the
    /// farthest corner's distance, where an inward ripple sets off.
    var origin: SIMD4<Float>
    /// x: amplitude (points); y: frequency; z: decay; w: speed (points/s).
    var ripple: SIMD4<Float>
    /// x: how much it lightens where it lifts.
    var light: SIMD4<Float>
}

extension MapFacesScene {
    /// Sends a ripple across the map (#2809): frames until it is over.
    func startWave(_ wave: MapFreeWave) {
        freeWave = wave
        setNeedsFrame()
    }

    /// This frame's ripple, nil once it is over (and from then on).
    func stepWave(_ frame: MapFacesFrame, at now: CFTimeInterval) -> MapFreeWaveUniforms? {
        guard let wave = freeWave else { return nil }
        guard !wave.isOver(at: now) else {
            freeWave = nil
            return nil
        }
        return wave.uniforms(at: now)
    }
}
