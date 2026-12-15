import CoreGraphics
import CoreText
import Foundation
import Metal

/// A heard text tile's picture (#2952): its ground and its lines, drawn by
/// Core Text off the main thread at the screen's scale and handed to the
/// faces' shader as one texture (`MapTextTileTexture`), which lays it in the
/// face like the heard media's sharp cover (#2811).
///
/// ⚠️ IN THE FACES' METAL PASS, NOT A VIEW OVER THE MAP. The faces are one
/// instanced draw (#2628, #2645: no view stands over them); the tile is one
/// of them — placed, hit, haloed and flown as a face — so its words are its
/// picture. The atlas's 144 px cells are too small for words at ~240 pt
/// (720 px), so the tile has its own texture at the screen's scale, as the
/// heard media has its sharp cover.
///
/// - **The text posts' look** (#2243, #2901): the page's ground — white in
///   light mode, the elevated `.content` grey in dark — and its ink.
/// - **The last line fades at its end** when the post says more (`fades`).
/// - **Laid for the shader's sampling**: a face reads its picture across
///   the middle 96 % (`0.5 ± 0.48`), so the picture is drawn that much
///   larger, the face's own content in its middle.
struct MapTextTileArt: Sendable, Equatable {
    /// The colours, in sRGB, resolved for the appearance on the main thread.
    struct Inks: Sendable, Equatable {
        var ground: [Double]
        var text: [Double]

        static let light = Inks(ground: [1, 1, 1, 1], text: [0, 0, 0, 1])
        /// `systemBackground` at the elevated level (#2901): #1C1C1E.
        static let dark = Inks(ground: [0.110, 0.110, 0.118, 1], text: [1, 1, 1, 1])
    }

    /// The face's share of the picture across each side (the shader's 0.48).
    static let faceShare = 0.96
    /// How long the last line's fade is, in points.
    static let fadeLength = 48.0

    let tile: MapTextTile
    let inks: Inks
    /// Pixels per point.
    let scale: Double
    let rules: MapTextTile.Rules

    /// The picture's size in pixels.
    var pixelSize: (width: Int, height: Int) {
        (Int((tile.width * scale / Self.faceShare).rounded(.up)), Int((tile.height * scale / Self.faceShare).rounded(.up)))
    }

    /// Its width over its height: the tile's.
    var aspect: Double { tile.ratio }

    /// The picture, RGBA premultiplied, with the voice panel's (`panel`, the
    /// shared view's picture, #2205) on top for a voice post. Any thread.
    func draw(panel: CGImage? = nil) -> CGImage? {
        let size = pixelSize
        guard size.width > 0, size.height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: size.width, height: size.height, bitsPerComponent: 8, bytesPerRow: size.width * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        let ground = Self.color(inks.ground, space: space)
        context.setFillColor(ground)
        context.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height))
        // The face's points from here on: y up, its bottom-left corner at
        // the picture's margin.
        let points = CGFloat(scale)
        context.scaleBy(x: points, y: points)
        let margin = CGSize(
            width: CGFloat(Double(size.width) / scale - tile.width) / 2,
            height: CGFloat(Double(size.height) / scale - tile.height) / 2
        )
        context.translateBy(x: margin.width, y: margin.height)
        context.textMatrix = .identity
        let measure = MapTextTileType()
        let lineHeight = measure.lineHeight(size: tile.fontSize)
        let font = MapTextTileType.font(size: tile.fontSize)
        let descent = Double(CTFontGetDescent(font))
        var top = tile.height - rules.endInset
        if tile.hasVoice {
            let rect = CGRect(
                x: rules.sideInset, y: top - rules.voicePanel, width: tile.width - 2 * rules.sideInset,
                height: rules.voicePanel
            )
            if let panel { context.draw(panel, in: rect) }
            top -= rules.voicePanel + rules.voiceGap
        }
        let ink = Self.color(inks.text, space: space)
        let column = tile.width - 2 * rules.sideInset
        for (index, words) in tile.lines.enumerated() {
            let line = CTLineCreateWithAttributedString(MapTextTileType.attributed(words, size: tile.fontSize, ink: ink))
            let width = CTLineGetTypographicBounds(line, nil, nil, nil)
            let baseline = top - Double(index + 1) * lineHeight + descent
            let x = tile.isShort || tile.lines.count == 1 ? (tile.width - width) / 2 : rules.sideInset
            context.textPosition = CGPoint(x: x, y: baseline)
            CTLineDraw(line, context)
            // The last line's end fades into the ground: there is more.
            if tile.fades, index == tile.lines.count - 1 {
                let end = min(x + width, rules.sideInset + column)
                let start = max(x, end - Self.fadeLength)
                fade(context, ground: inks.ground, space: space, rect: CGRect(
                    x: start, y: top - Double(index + 1) * lineHeight, width: end - start, height: lineHeight
                ))
            }
        }
        return context.makeImage()
    }

    /// The ground over `rect`, from none at its start to whole at its end.
    private func fade(_ context: CGContext, ground: [Double], space: CGColorSpace, rect: CGRect) {
        var clear = ground
        clear[3] = 0
        guard let gradient = CGGradient(
            colorSpace: space, colorComponents: (clear + ground).map { CGFloat($0) }, locations: [0, 1], count: 2
        ) else { return }
        context.saveGState()
        context.clip(to: rect)
        context.drawLinearGradient(
            gradient, start: CGPoint(x: rect.minX, y: rect.midY), end: CGPoint(x: rect.maxX, y: rect.midY), options: []
        )
        context.restoreGState()
    }

    private static func color(_ components: [Double], space: CGColorSpace) -> CGColor {
        CGColor(colorSpace: space, components: components.map { CGFloat($0) })
            ?? CGColor(gray: CGFloat(components.first ?? 0), alpha: 1)
    }
}

/// The tile's picture as bytes the GPU takes (#2952): RGBA, premultiplied,
/// its first row the top — as the atlas's cells are (`MapFacesAtlas.levels`).
struct MapTextTilePixels: Sendable {
    let key: String
    let width: Int
    let height: Int
    let bytes: Data

    /// `image`'s pixels under `key`. Any thread.
    static func of(_ image: CGImage, key: String) -> MapTextTilePixels? {
        let width = image.width, height = image.height
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var bytes = Data(count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? MapTextTilePixels(key: key, width: width, height: height, bytes: bytes) : nil
    }
}

/// The heard text tiles' words on the GPU (#2952): the face wearing the
/// words binds its picture (`MapFaceRecord.wearsText`) — the scrub hands them
/// from the face being left to the one growing at mid-slide, where neither
/// shows any (`MapTextTileFade`). A few pictures are kept, by key, so the
/// next heard tile's is drawn AHEAD (a scrub aiming at it, the step's new
/// focus) while the shown one keeps its words. Filled on the main thread
/// inside the custom layer's `render`, from pixels drawn off it or, when the
/// growth would start without them, on it (`MapFacesScene+TextTile`).
final class MapTextTileTexture: @unchecked Sendable {
    /// The pictures kept: the shown tile's, the next one's, one spare.
    static let capacity = 3

    // Main thread only. The least recently bound first.
    private var pending: [MapTextTilePixels] = []
    private var textures: [(key: String, texture: MTLTexture)] = []

    /// Whether `key`'s picture is on the GPU, or goes up at the next render
    /// — before that render draws: usable in this frame.
    func holds(_ key: String) -> Bool {
        textures.contains { $0.key == key } || pending.contains { $0.key == key }
    }

    /// Whether `key`'s picture is on the GPU.
    func isReady(_ key: String) -> Bool { textures.contains { $0.key == key } }

    /// `pixels` go up at the next render.
    func store(_ pixels: MapTextTilePixels) {
        pending.removeAll { $0.key == pixels.key }
        pending.append(pixels)
    }

    /// The pending pictures uploaded; `key`'s texture, if there is one —
    /// kept as the most recent, the least recent going past `capacity`.
    func bind(_ key: String?, device: MTLDevice?) -> MTLTexture? {
        if let device, !pending.isEmpty {
            for pixels in pending {
                guard let texture = Self.texture(of: pixels, device: device) else { continue }
                textures.removeAll { $0.key == pixels.key }
                textures.append((pixels.key, texture))
            }
            pending = []
        }
        guard let key, let index = textures.lastIndex(where: { $0.key == key }) else {
            trim()
            return nil
        }
        let bound = textures.remove(at: index)
        textures.append(bound)
        trim()
        return bound.texture
    }

    /// The rendering ended: the textures go.
    func drop() {
        textures = []
        pending = []
    }

    private func trim() {
        if textures.count > Self.capacity { textures.removeFirst(textures.count - Self.capacity) }
    }

    private static func texture(of pixels: MapTextTilePixels, device: MTLDevice) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: pixels.width, height: pixels.height, mipmapped: false
        )
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        texture.label = "map-text-tile"
        pixels.bytes.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            texture.replace(
                region: MTLRegionMake2D(0, 0, pixels.width, pixels.height), mipmapLevel: 0, withBytes: base,
                bytesPerRow: pixels.width * 4
            )
        }
        return texture
    }
}
