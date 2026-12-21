import DesignSystem
import Metal
import UIKit

/// The heard face's speaker (#3070), drawn by the faces' shader IN its round
/// badge (`faceFragment`): the badge is ONE object — the cut, its ground and
/// the speaker in it move, scale and fade together on every frame, both ways.
///
/// ⚠️ NEVER A VIEW OVER THE BADGE (#3070, the owner's device 2026-12-21: as
/// the heard face shrank back, "the badge's dark disc goes up with the
/// shrinking face; the speaker glyph, on its own disc, stays where it was and
/// fades out there"). The speaker was a UIKit view laid over the Metal faces
/// (`MapSoundToggle`), stopped on the first frame and faded on its own clock
/// while the face and its cut shrank on theirs: two discs, then a ghost on
/// the map. Now the shader draws the glyph on the cut's own ground, by the
/// face's `speaker` share (`MapFacesModel.speakerShare(of:)`); the view is
/// only the tap target and VoiceOver's element.
///
/// Its texture: two tiles side by side, the sound on (left) and muted
/// (right), white coverage in one channel, each glyph centred at the
/// speaker's share of its disc (`glyphShare`) — the shader maps the disc's
/// square onto a tile. Mipmapped, each level drawn at its own size.
final class MapSpeakerGlyphs: @unchecked Sendable {
    /// One tile's side, in pixels: the 29-pt seat at 3× (`MapFaceMark.seatCap`).
    static let tile = 128
    /// Its mip levels, down to 4 pixels a tile.
    static let levels = 6
    /// The glyph's point size over its disc's diameter: 12 pt in 28, as the
    /// speaker's button drew it (#2929).
    static let glyphShare: CGFloat = 12 / 28

    private(set) var texture: MTLTexture?

    /// Made once per device (`MapFacesRenderer.renderingWillStart`).
    func makeTexture(device: MTLDevice) {
        guard texture?.device !== device else { return }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm, width: Self.tile * 2, height: Self.tile, mipmapped: true
        )
        descriptor.mipmapLevelCount = Self.levels
        descriptor.usage = .shaderRead
        guard let made = device.makeTexture(descriptor: descriptor) else { return }
        for level in 0..<Self.levels {
            let side = Self.tile >> level
            let bytes = Self.coverage(side: side)
            bytes.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return }
                made.replace(
                    region: MTLRegionMake2D(0, 0, side * 2, side), mipmapLevel: level, withBytes: base,
                    bytesPerRow: side * 2
                )
            }
        }
        texture = made
    }

    func drop() { texture = nil }

    /// Both glyphs' coverage at `side` pixels a tile, one byte a pixel, top
    /// row first: the sound on, then muted. Pure but for UIKit's symbols.
    static func coverage(side: Int) -> [UInt8] {
        let width = side * 2
        var bytes = [UInt8](repeating: 0, count: width * side)
        bytes.withUnsafeMutableBytes { raw in
            guard let context = CGContext(
                data: raw.baseAddress, width: width, height: side, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return }
            context.interpolationQuality = .high
            for (index, muted) in [false, true].enumerated() {
                guard let glyph = glyph(muted: muted, side: side) else { continue }
                let size = CGSize(width: glyph.width, height: glyph.height)
                context.draw(glyph, in: CGRect(
                    x: CGFloat(index * side) + (CGFloat(side) - size.width) / 2,
                    y: (CGFloat(side) - size.height) / 2, width: size.width, height: size.height
                ))
            }
        }
        return bytes
    }

    /// The glyph alone, white, for a disc `side` pixels across.
    static func glyph(muted: Bool, side: Int) -> CGImage? {
        let configuration = UIImage.SymbolConfiguration(
            pointSize: CGFloat(side) * glyphShare, weight: .medium, scale: .medium
        )
        guard let symbol = UIImage.symbol(named: MapSoundToggleView.symbol(muted: muted), configuration: configuration)?
            .withTintColor(.white, renderingMode: .alwaysOriginal) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: symbol.size, format: format).image { _ in symbol.draw(at: .zero) }.cgImage
    }
}

/// The speaker's glyph between the sound on and muted (#3070): a short
/// cross-fade in the badge, where the button's symbol was replaced. Pure,
/// stepped each frame.
struct MapSpeakerMute: Equatable {
    /// The cross-fade, in seconds.
    static let duration = 0.15
    /// How far the glyph has turned to the muted one, 0…1.
    private(set) var value = 0.0
    private(set) var isMuted = false
    private var time: Double?

    /// The choice now; at once with no `animated` (the first one known).
    mutating func set(_ muted: Bool, animated: Bool) {
        isMuted = muted
        if !animated { value = muted ? 1 : 0 }
    }

    /// One frame at `now`. True while it still moves.
    @discardableResult
    mutating func step(at now: Double) -> Bool {
        let target = isMuted ? 1.0 : 0.0
        guard value != target else {
            time = nil
            return false
        }
        let elapsed = time.map { now - $0 } ?? 0
        value = MapFaceMarkEase.approach(value, target, elapsed: elapsed, duration: Self.duration)
        time = now
        return value != target
    }
}
