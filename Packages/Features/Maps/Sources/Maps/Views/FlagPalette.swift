import CacheKit
import Synchronization
import UIKit

/// A country's flag as the map wears it: the ROUND flag as a picture (the
/// empty country's disc, the shop's rows).
///
/// The picture comes from `Resources/Flags/Flags.xcassets` — circle-flags
/// (MIT, `Resources/Flags/LICENSE`), pre-rendered to PNG at the disc's size by
/// `Scripts/import-circle-flags.py`, so no SVG is ever rasterised at run time.
/// Every `CountryAtlas` country has one. A code the catalog lacks (a post's
/// country outside the atlas) falls back to its EMOJI, drawn and trimmed;
/// `Entry.isRound` tells a view which of the two it holds. (It also read the
/// flag's colours off the picture, for the flag-gradient border a place marker
/// wore; that border went with the place dress, #2699.)
///
/// Loaded once per country and kept in the device cache's UI assets class
/// (#971, `UIAssetCaches`): through memory warnings and the background, and
/// rendered again only after a CRITICAL warning.
///
/// ⚠️ **WARMED OFF THE MAIN THREAD.** One flag is a few hundred microseconds,
/// but the world zoom realises a disc for every country without posts at
/// once, and two hundred loads in one turn is a hitch the viewer sees.
/// `MapboxCountryFlags` warms every country on a background queue as soon as the
/// atlas is decoded (`warm`), so the map only ever reads the cache. Thread-safe
/// for that reason: `UIImage(named:in:compatibleWith:)`, UIKit's image renderer
/// and string drawing are, and so is the cache.
enum FlagPalette {
    /// The flag picture.
    struct Entry: @unchecked Sendable {
        /// The round flag, or the emoji drawn and trimmed to its glyph (nil
        /// when neither exists — never for a real ISO code).
        let image: UIImage?
        /// Whether `image` is the ROUND flag — a disc edge to edge, laid out to
        /// fill a circle — rather than the rectangular emoji, which sits inside
        /// one.
        let isRound: Bool

        /// What the entry keeps resident: its decoded picture.
        var byteCost: Int {
            guard let cgImage = image?.cgImage else { return 256 }
            return cgImage.bytesPerRow * cgImage.height
        }
    }

    /// The rendered flags, and how many renders it took — the cache's own
    /// probe.
    private final class Cache: Sendable {
        /// 24 MB: every atlas flag at 3x is about 14 MB (120 px square), with
        /// room for the emoji fallbacks.
        static let budget = MemoryBudget.fixed(bytes: 24 * CacheBytes.mebibyte)

        let entries: MemoryCache<String, Entry> = UIAssetCaches.memoryCache("UIAssets.flags", budget: Cache.budget)
        private let renders = Mutex(0)

        init() {
            UIAssetCaches.shared.adopt(entries)
        }

        func entry(for key: String, render: (String) -> Entry) -> Entry {
            if let cached = entries.value(for: key) { return cached }
            // Rendered OUTSIDE any lock: a warm-up on a background queue must
            // never hold the main thread's read. Two racing renders of one
            // flag are identical; the first stored wins.
            let rendered = render(key)
            renders.withLock { $0 += 1 }
            if let raced = entries.peek(key) { return raced }
            entries.insert(rendered, for: key, cost: rendered.byteCost)
            return rendered
        }

        var renderCount: Int { renders.withLock { $0 } }
    }

    private static let cache = Cache()

    /// The palette's cache, for the tests that check its class.
    static var managedCache: MemoryCache<String, Entry> { cache.entries }

    #if DEBUG
    /// How many flags were actually rendered.
    static var renderCount: Int { cache.renderCount }
    #endif

    /// The palette for `code` (ISO 3166-1 alpha-2), loaded on first ask.
    static func entry(for code: String) -> Entry {
        cache.entry(for: code.uppercased(), render: render)
    }

    /// Loads every flag in `codes` that is not cached yet. Call it off the
    /// main thread.
    static func warm(_ codes: [String]) {
        for code in codes { _ = entry(for: code) }
    }

    static func image(for code: String) -> UIImage? { entry(for: code).image }

    /// The round flag of `code` in the asset catalog, or nil. Thread-safe;
    /// nil traits pick the main screen's scale.
    static func roundFlag(for code: String) -> UIImage? {
        UIImage(named: code.uppercased(), in: .module, compatibleWith: nil)
    }

    /// The round flag of `code` drawn LARGE (96pt, the unlock offer's
    /// header), or nil. A separate image set, so the map — which holds every
    /// country's flag decoded at world zoom — never decodes this one; read it
    /// for one flag on screen, not for a layer of them.
    static func largeRoundFlag(for code: String) -> UIImage? {
        UIImage(named: code.uppercased() + "-large", in: .module, compatibleWith: nil)
    }

    /// The regional-indicator flag ("🇫🇷").
    static func emoji(for code: String) -> String {
        code.uppercased().unicodeScalars.compactMap { UnicodeScalar(127_397 + $0.value) }
            .map(String.init).joined()
    }

    // MARK: - Rendering

    private static func render(_ code: String) -> Entry {
        guard let flag = roundFlag(for: code) else { return renderEmoji(code) }
        // Decoded HERE, on the warm-up's queue, so the main thread never
        // decodes a flag when it draws a disc (see the type's note).
        return Entry(image: flag.preparingForDisplay() ?? flag, isRound: true)
    }

    /// The emoji fallback's raster size. Big enough that the picture stays
    /// sharp at 3x, small enough to cost nothing.
    private static let glyphPointSize: CGFloat = 48
    private static let scale: CGFloat = 2

    /// The emoji flag, drawn and trimmed to its glyph — for a code the catalog
    /// has no round flag for.
    private static func renderEmoji(_ code: String) -> Entry {
        let text = emoji(for: code) as NSString
        let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: glyphPointSize)]
        let size = text.size(withAttributes: attributes)
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let raster = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            text.draw(at: .zero, withAttributes: attributes)
        }
        guard let cgImage = raster.cgImage, let glyph = Pixels(cgImage)?.opaqueBounds() else {
            return Entry(image: nil, isRound: false)
        }
        let image = cgImage.cropping(to: glyph).map {
            UIImage(cgImage: $0, scale: scale, orientation: .up)
        }
        return Entry(image: image, isRound: false)
    }
}

/// An RGBA8 copy of a raster, read for its alpha.
private struct Pixels {
    let width: Int
    let height: Int
    private let bytes: [UInt8]

    init?(_ image: CGImage) {
        let (w, h) = (image.width, image.height)
        width = w
        height = h
        var raster = [UInt8](repeating: 0, count: w * h * 4)
        // ⚠️ R G B A, BYTE ORDER EXPLICIT: `opaqueBounds` reads the alpha as
        // the fourth byte, and another layout would hand it a colour channel
        // rather than an error.
        let drawn = raster.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8,
                bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        bytes = raster
    }

    /// The rectangle holding every pixel that is more than faintly drawn — the
    /// glyph, without the text box's empty margins.
    func opaqueBounds() -> CGRect? {
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            for x in 0..<width where bytes[(y * width + x) * 4 + 3] > 40 {
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }
}
