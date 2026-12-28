import CoreGraphics
import CoreVideo
import DesignSystem
import Metal
import simd
import VideoToolbox

/// The heard face's live picture on the GPU (#2769): the clip's decoded
/// frame — the very buffer the posts' renderer hands every surface (one
/// decoder, N surfaces, #83) — wrapped as Metal textures with no copy
/// (`CVMetalTextureCache`), drawn by the faces' shader in that face's disc
/// in place of its sheet, inside its outline and its mark's cut, at its
/// depth among the faces, following the map frame by frame. No video view
/// stands over the map (#2645).
///
/// - **The latest frame only** (`setFrame`, main): the renderer's ownership
///   rule — a buffer kept is one the decoder allocates around.
/// - **Its textures live until the GPU is done with them**: `textures`
///   hands back the `CVMetalTexture`s the frame's command buffer keeps.
/// - **Formats**: `420v`, `420f` (luma and chroma planes, BT.709) or `BGRA`
///   (a composed item), wrapped as they are.
/// - ⚠️ **A DEVICE'S DECODER HANDS OVER COMPRESSED FRAMES** (`&8v0`, the
///   lossless 420, measured on the owner's iPhone, 2026-12-06; the simulator
///   gives `420v`): a texture cache cannot wrap them. Those — and any other
///   format (a 10-bit clip) — go through one VideoToolbox transfer into a
///   plain `420v` frame of the disc's size (`converted`, `convertedSide`),
///   from a pool of our own: one small copy a frame, the heard face's only.
final class MapFacesLive: @unchecked Sendable {
    /// What the shader reads of a frame (`MapFaceUniforms.live.x`).
    enum Format: Float {
        case none = 0
        case videoRange = 1
        case fullRange = 2
        case bgra = 3

        init(pixelFormat: OSType) {
            switch pixelFormat {
            case kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange: self = .videoRange
            case kCVPixelFormatType_420YpCbCr8BiPlanarFullRange: self = .fullRange
            case kCVPixelFormatType_32BGRA: self = .bgra
            default: self = .none
            }
        }
    }

    /// One draw's textures and what the shader needs of them: the clip's
    /// frame (its planes; none before its first), and the sharp cover under
    /// it (#2811) while its face shows it (`drawsStill`).
    struct Bound {
        let luma: MTLTexture?
        let chroma: MTLTexture?
        /// The frame's numbers (`MapFaceUniforms.live`): zero with no frame.
        let uniforms: SIMD4<Float>
        let still: MTLTexture?
        /// `MapFaceUniforms.picture` (#2950): x the frame's share over the
        /// picture its face showed before, y 1 with the sharp cover bound,
        /// z that cover's width over its height.
        let picture: SIMD4<Float>
        /// Kept until the command buffer completes.
        let keep: Kept
    }

    /// The `CVMetalTexture`s a draw reads, handed to the command buffer's
    /// completion (Metal's thread), which only lets them go.
    struct Kept: @unchecked Sendable {
        let textures: [CVMetalTexture]
    }

    /// A converted frame's short side, in pixels: the heard media's 134 pt
    /// at 3x (#2811).
    static let convertedSide = 420

    // Main thread only.
    private var cache: CVMetalTextureCache?
    private(set) var frame: CVPixelBuffer?
    private var transfer: VTPixelTransferSession?
    private var pool: CVPixelBufferPool?
    private var poolSize: (width: Int, height: Int) = (0, 0)
    /// Whether the latest frame is one this converted.
    private(set) var isConverted = false
    /// The halo face's sharp cover (#2811), drawn while no frame is: a BGRA
    /// frame of its post's cover (`MapHeardCovers`).
    private(set) var still: CVPixelBuffer?
    /// Frames handed over since the heard face started. Tests and the HUD.
    private(set) var frameCount = 0
    /// Whether the face the live path draws on shows the sharp cover under
    /// the frame (#2950): its own cover, never a frozen face's. Set by the
    /// scene with the live face.
    var drawsStill = false
    /// How much of the frame shows over the picture its face showed before,
    /// 0…1 (#2950, `MapHeardPicture`): the cross-fade as the clip's first
    /// frame is ready. Set by the scene each frame.
    var share: Float = 1

    func makeCache(device: MTLDevice) {
        guard cache == nil else { return }
        CVMetalTextureCacheCreate(nil, nil, device, nil, &cache)
    }

    /// The rendering ended: the cache goes, and the frame with it.
    func drop() {
        cache = nil
        frame = nil
        if let transfer { VTPixelTransferSessionInvalidate(transfer) }
        transfer = nil
        pool = nil
    }

    /// The clip's latest frame, or nil: none to draw. A frame the shader
    /// cannot read as it is is converted first (`converted`); one that
    /// cannot be converted either leaves the last one.
    func setFrame(_ buffer: CVPixelBuffer?) {
        guard let buffer else {
            frame = nil
            frameCount = 0
            isConverted = false
            return
        }
        frameCount += 1
        if Format(pixelFormat: CVPixelBufferGetPixelFormatType(buffer)) != .none {
            frame = buffer
            isConverted = false
        } else if let converted = converted(buffer) {
            frame = converted
            isConverted = true
        }
    }

    /// The size a `width` × `height` frame is converted to: its short side
    /// `convertedSide` (never larger than it was), even sides. Pure.
    static func convertedSize(width: Int, height: Int) -> (width: Int, height: Int) {
        guard width > 0, height > 0 else { return (0, 0) }
        let scale = min(1, Double(convertedSide) / Double(min(width, height)))
        let even = { (value: Double) in max(2, Int((value / 2).rounded()) * 2) }
        return (even(Double(width) * scale), even(Double(height) * scale))
    }

    /// `buffer` as a plain `420v` frame of the disc's size, in a buffer of
    /// this pool's; nil if VideoToolbox could not.
    private func converted(_ buffer: CVPixelBuffer) -> CVPixelBuffer? {
        let size = Self.convertedSize(width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer))
        guard size.width > 0 else { return nil }
        if transfer == nil {
            var session: VTPixelTransferSession?
            VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &session)
            if let session {
                VTSessionSetProperty(
                    session, key: kVTPixelTransferPropertyKey_ScalingMode, value: kVTScalingMode_CropSourceToCleanAperture
                )
            }
            transfer = session
        }
        if pool == nil || poolSize != size {
            let attributes: [CFString: Any] = [
                kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                kCVPixelBufferWidthKey: size.width, kCVPixelBufferHeightKey: size.height,
                kCVPixelBufferMetalCompatibilityKey: true, kCVPixelBufferIOSurfacePropertiesKey: [CFString: Any](),
            ]
            var made: CVPixelBufferPool?
            CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &made)
            pool = made
            poolSize = size
        }
        guard let transfer, let pool else { return nil }
        var out: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out) == kCVReturnSuccess, let out,
              VTPixelTransferSessionTransferImage(transfer, from: buffer, to: out) == noErr else { return nil }
        return out
    }

    /// The halo face's sharp cover, or nil (#2811).
    func setStill(_ buffer: CVPixelBuffer?) {
        still = buffer
    }

    /// Whether the latest frame (or the sharp cover) can be drawn.
    var canDraw: Bool {
        [frame, still].contains { buffer in
            buffer.map { Format(pixelFormat: CVPixelBufferGetPixelFormatType($0)) != .none } ?? false
        }
    }

    /// The side a frozen still's short side is scaled to (#2950): the
    /// converted frame's, enough for the heard media and the hero's card.
    static let snapshotSide = convertedSide

    /// The frame drawn now, as a still that keeps nothing of the player's
    /// (#2950): the face that stops being heard freezes on it. Scaled to
    /// `snapshotSide` on its short side and made BGRA by VideoToolbox, which
    /// reads the frame's own colour attachments. Nil with no frame, or if it
    /// could not.
    func snapshot() -> CGImage? {
        frame.flatMap { Self.image(of: $0, shortSide: Self.snapshotSide) }
    }

    /// `buffer` as an image, its short side at most `shortSide`. Any thread.
    static func image(of buffer: CVPixelBuffer, shortSide: Int) -> CGImage? {
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        guard width > 0, height > 0 else { return nil }
        let scale = min(1, Double(shortSide) / Double(min(width, height)))
        let size = (Int((Double(width) * scale).rounded()), Int((Double(height) * scale).rounded()))
        let attributes: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true, kCVPixelBufferIOSurfacePropertiesKey: [CFString: Any](),
        ]
        var out: CVPixelBuffer?
        var session: VTPixelTransferSession?
        VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &session)
        defer { if let session { VTPixelTransferSessionInvalidate(session) } }
        guard let session, CVPixelBufferCreate(
            nil, max(size.0, 1), max(size.1, 1), kCVPixelFormatType_32BGRA, attributes as CFDictionary, &out
        ) == kCVReturnSuccess, let out,
              VTPixelTransferSessionTransferImage(session, from: buffer, to: out) == noErr else { return nil }
        var image: CGImage?
        VTCreateCGImageFromCVPixelBuffer(out, options: nil, imageOut: &image)
        return image
    }

    /// The aspect fill of a `width` × `height` frame in a square: the UV
    /// scale on each axis, the short side over that side. Pure.
    static func fill(width: Int, height: Int) -> SIMD2<Float> {
        guard width > 0, height > 0 else { return SIMD2(1, 1) }
        let short = Float(min(width, height))
        return SIMD2(short / Float(width), short / Float(height))
    }

    /// A `width` × `height` frame's width over its height, which the shader
    /// fills the heard face's shape from (#2785, `MapFaceAspect.fill`; a
    /// square face's is `fill(width:height:)`). 1 with no size. Pure.
    static func aspect(width: Int, height: Int) -> Float {
        guard width > 0, height > 0 else { return 1 }
        return Float(width) / Float(height)
    }

    /// This draw's textures: the latest frame's, and the sharp cover's while
    /// `drawsStill`; nil with neither, or formats the shader does not read.
    func bind() -> Bound? {
        guard let cache else { return nil }
        var kept: [CVMetalTexture] = []
        var luma: MTLTexture?, chroma: MTLTexture?, uniforms = SIMD4<Float>()
        if let frame, let planes = Self.planes(of: frame, cache: cache) {
            (luma, chroma, uniforms) = (planes.luma, planes.chroma, planes.uniforms)
            kept += planes.kept
        }
        var stillTexture: MTLTexture?, picture = SIMD4<Float>(luma == nil ? 0 : share, 0, 1, 0)
        if drawsStill, let still, let planes = Self.planes(of: still, cache: cache), planes.chroma == nil {
            stillTexture = planes.luma
            picture.y = 1
            picture.z = planes.uniforms.w
            kept += planes.kept
        }
        guard luma != nil || stillTexture != nil else { return nil }
        return Bound(
            luma: luma, chroma: chroma, uniforms: uniforms, still: stillTexture, picture: picture,
            keep: Kept(textures: kept)
        )
    }

    /// `buffer`'s planes as textures, and the shader's numbers for it.
    private static func planes(
        of buffer: CVPixelBuffer, cache: CVMetalTextureCache
    ) -> (luma: MTLTexture, chroma: MTLTexture?, uniforms: SIMD4<Float>, kept: [CVMetalTexture])? {
        let format = Format(pixelFormat: CVPixelBufferGetPixelFormatType(buffer))
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        let fill = Self.fill(width: width, height: height)
        let uniforms = SIMD4(format.rawValue, fill.x, fill.y, Self.aspect(width: width, height: height))
        switch format {
        case .none:
            return nil
        case .bgra:
            guard let (texture, wrapped) = Self.texture(buffer, plane: 0, format: .bgra8Unorm, cache: cache) else {
                return nil
            }
            return (texture, nil, uniforms, [wrapped])
        case .videoRange, .fullRange:
            guard CVPixelBufferGetPlaneCount(buffer) == 2,
                  let (luma, lumaWrapped) = Self.texture(buffer, plane: 0, format: .r8Unorm, cache: cache),
                  let (chroma, chromaWrapped) = Self.texture(buffer, plane: 1, format: .rg8Unorm, cache: cache)
            else { return nil }
            return (luma, chroma, uniforms, [lumaWrapped, chromaWrapped])
        }
    }

    private static func texture(
        _ buffer: CVPixelBuffer, plane: Int, format: MTLPixelFormat, cache: CVMetalTextureCache
    ) -> (MTLTexture, CVMetalTexture)? {
        let planar = CVPixelBufferIsPlanar(buffer)
        let width = planar ? CVPixelBufferGetWidthOfPlane(buffer, plane) : CVPixelBufferGetWidth(buffer)
        let height = planar ? CVPixelBufferGetHeightOfPlane(buffer, plane) : CVPixelBufferGetHeight(buffer)
        var wrapped: CVMetalTexture?
        guard CVMetalTextureCacheCreateTextureFromImage(
            nil, cache, buffer, nil, format, width, height, plane, &wrapped
        ) == kCVReturnSuccess, let wrapped, let texture = CVMetalTextureGetTexture(wrapped) else { return nil }
        return (texture, wrapped)
    }
}

/// The halo's fade (#2773): out over 120 ms as its face lifts off into a
/// flight — it vanished at once before — and back once the face is down
/// again, over 450 ms and eased (#2805, the owner 2026-12-08: back over
/// 120 ms, it read as appearing at once at the end of the close). Pure,
/// stepped each frame.
struct MapFaceHaloFade: Equatable {
    static let fadeOut: Double = 0.12
    static let fadeIn: Double = 0.45
    /// The longest step a frame takes.
    static let maxStep: Double = 0.1
    /// How far the fade has gone, 0…1, linear in time.
    private(set) var progress: Float = 1
    /// How much of the halo shows, 0…1: `progress` eased in and out.
    var value: Float { progress * progress * (3 - 2 * progress) }

    /// One frame's step towards shown (1) or not (0).
    ///
    /// ⚠️ A FRAME'S WORTH AT MOST (#2805): the map draws nothing while a post
    /// covers it, and the first frame back measured the whole visit — the
    /// fade back ran in one step, and the halo popped at the close's end.
    mutating func step(shown: Bool, elapsed: Double) {
        let elapsed = max(0, min(elapsed, Self.maxStep))
        let delta = Float(elapsed / (shown ? Self.fadeIn : Self.fadeOut))
        progress = shown ? min(1, progress + delta) : max(0, progress - delta)
    }

    /// Whether it still has a way to go towards `shown`.
    func isMoving(shown: Bool) -> Bool { shown ? progress < 1 : progress > 0 }

    /// As far as `progress` at least: a face's twin on its way home brings the
    /// halo back in the landing's own time (`MapFaceReturn`).
    mutating func reach(_ progress: Float) { self.progress = max(self.progress, min(progress, 1)) }

    /// Fully shown at once: a halo riding its face's entrance (#2803) takes
    /// its brightness from the face's growth instead.
    mutating func show() { progress = 1 }

    /// From nothing again: the halo fades in on a new face (#2922, a quiet
    /// change), over `fadeIn`.
    mutating func restart() { progress = 0 }
}

/// The halo of the top three's largest face (#2769, the owner's picks over
/// equaliser bars and a gradient ring, 2026-12-07): a soft glow round the
/// face in the signature gradient (violet to cyan), that breathes once as it
/// lands then stands still, its gradient turning slowly (#2922, #2831) —
/// calm, and nothing to do with the sound: it marks the largest post of any
/// kind. Stepped as not heard, it settles to rest, faint and still. Pure,
/// stepped each frame.
struct MapFaceHalo: Equatable {
    /// How far it reaches off the face's outline, at rest and at the top of
    /// its pulse, in points, and how strong it is against the outline then.
    static let restReach: Float = 6
    static let fullReach: Float = 12
    static let restOpacity: Float = 0.35
    static let fullOpacity: Float = 0.9
    /// Its gradient's two ends, bottom left to top right: the signature's
    /// (`BrandTheme.signatureGradient`, violet `7235FF` to cyan `00E5F5`), in
    /// sRGB.
    static let start = colour(BrandTheme.current.signatureGradient.first ?? 0)
    static let end = colour(BrandTheme.current.signatureGradient.last ?? 0)

    static func colour(_ hex: UInt32) -> SIMD3<Float> {
        SIMD3(Float((hex >> 16) & 0xFF), Float((hex >> 8) & 0xFF), Float(hex & 0xFF)) / 255
    }

    /// One beat, in seconds: rest, full, rest — a slow breath's, calm.
    static let period: Double = 3.5

    /// One turn of its gradient round the face, in seconds (#2831, the owner
    /// 2026-12-11: "une rotation animée de façon lente"): steady, clockwise,
    /// no easing — the eye forgets it. Never in step with the beat.
    static let turnPeriod: Double = 11
    /// The gradient's axis before the turn: violet bottom left, cyan top
    /// right (y down) — where it starts, and where Reduce Motion keeps it.
    static let restingAxis = SIMD2<Float>(0.70710678, -0.70710678)

    /// The gradient's axis at `time`, in seconds on the frame's clock — one
    /// clock for the whole halo, the travelling drop included, so nothing
    /// jumps when it changes face: a unit vector turning clockwise once per
    /// `turnPeriod`, the colours going its way. Pure.
    ///
    /// Kept with #2922's one breath (its device revision, the owner
    /// 2026-12-15: "le refaire tourner lentement"); under Reduce Motion it
    /// stands still.
    static func axis(at time: Double, reducesMotion: Bool) -> SIMD2<Float> {
        guard turns(reducesMotion: reducesMotion), time.isFinite else { return restingAxis }
        var turn = time.truncatingRemainder(dividingBy: turnPeriod) / turnPeriod
        if turn < 0 { turn += 1 }
        let angle = -Double.pi / 4 + 2 * Double.pi * turn
        return SIMD2(Float(cos(angle)), Float(sin(angle)))
    }
    /// How fast it follows the beat, and settles to rest when the face falls
    /// silent, at 60 Hz: soft enough that no change jumps.
    static let follow: Float = 0.3

    /// How the halo breathes (#2922, one meaning for the light): once as it
    /// lands, then still; or never, under Reduce Motion.
    enum Breath: Equatable {
        case once
        case none

        /// The breath under `reducesMotion`.
        static func of(reducesMotion: Bool) -> Breath {
            reducesMotion ? .none : .once
        }
    }

    var breath = Breath.once

    /// Where the pulse is now, 0 (rest) … 1 (full).
    private(set) var level: Float = 0
    /// How long it has pulsed, in seconds: the beat starts from rest.
    private(set) var beat: Double = 0

    /// Where the beat is `beat` seconds in: a smooth wave from rest to full
    /// and back, once a period. Pure.
    static func pulse(at beat: Double) -> Float {
        Float(0.5 - 0.5 * cos(2 * Double.pi * beat / period))
    }

    /// The pulse `beat` seconds in for `breath`: once, one period then rest;
    /// none, rest. Pure.
    static func pulse(at beat: Double, breath: Breath) -> Float {
        switch breath {
        case .once: beat < period ? pulse(at: beat) : 0
        case .none: 0
        }
    }

    /// Whether its gradient turns (#2831): always, but under Reduce Motion.
    /// Pure.
    static func turns(reducesMotion: Bool) -> Bool { !reducesMotion }

    /// Whether the halo asks for frames: breathing, settling to rest, or
    /// turning. Under Reduce Motion the halo (no breath, no turn) asks for
    /// none (#2922): the map draws nothing at rest but the heard clip.
    func asksFrames(reducesMotion: Bool) -> Bool {
        isMoving || Self.turns(reducesMotion: reducesMotion)
    }

    /// Whether its breath still moves: breathing, or settling to rest.
    var isMoving: Bool {
        switch breath {
        case .once: beat < Self.period || level > 0.002
        case .none: level > 0.002
        }
    }

    /// One frame's step, `elapsed` seconds after the last: on the beat while
    /// `heard`, towards rest when not.
    mutating func step(heard: Bool, elapsed: Double) {
        let elapsed = max(0, min(elapsed, 0.25))
        if heard { beat += elapsed }
        let target = heard ? Self.pulse(at: beat, breath: breath) : 0
        let frames = Float(elapsed * 60)
        level += (target - level) * (1 - pow(1 - Self.follow, frames))
    }

    /// Back to rest at once, the beat from its start.
    mutating func reset() {
        level = 0
        beat = 0
    }
}
