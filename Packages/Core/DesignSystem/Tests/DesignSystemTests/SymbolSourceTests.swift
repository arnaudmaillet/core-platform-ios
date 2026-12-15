import Testing
import UIKit
@testable import DesignSystem

/// Every custom glyph, as the app draws it, is the drawing its recipe made
/// (#2877, the owner 2026-12-12: "does it match its source file?").
///
/// Each recipe writes, beside the symbolset, a preview of the path it put in
/// the template (`dev/symbols/<folder>/previews/<symbol>.png`; RepoGuards'
/// `SymbolSourceGuardTests` holds every symbolset to one). The glyph is
/// drawn from the compiled catalogue at 64 pt, the preview read from the
/// repository; both are cropped to their ink, fitted into one 64-pixel
/// square, softened by a pixel and compared: their shared ink over the ink
/// of either stays at `bar` or more. A stale export, a glyph swapped for
/// another, or a compiler that drops a piece of the path falls under it.
@MainActor
struct SymbolSourceTests {
    static let side = 64
    /// The overlap a glyph keeps with its preview, tuned on the set of
    /// 2026-12-13: every glyph at 0.85 or more (the thinnest strokes, the
    /// login door and the heart, lowest), another glyph's preview at 0.31 at
    /// most (`anotherGlyphsPreviewFallsUnderTheBar`).
    static let bar: Float = 0.8

    private static var symbolsFolder: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // DesignSystemTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // DesignSystem
            .deletingLastPathComponent() // Core
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent() // repository root
            .appendingPathComponent("dev/symbols")
    }

    /// Every preview of `dev/symbols`, by its symbol's name.
    static let previews: [String: URL] = {
        var found: [String: URL] = [:]
        let enumerator = FileManager.default.enumerator(at: symbolsFolder, includingPropertiesForKeys: nil)
        while let url = enumerator?.nextObject() as? URL {
            let name = url.lastPathComponent
            guard url.deletingLastPathComponent().lastPathComponent == "previews",
                  name.hasPrefix("core."), name.hasSuffix(".png") else { continue }
            found[String(name.dropLast(".png".count))] = url
        }
        return found
    }()

    /// A coverage map: 0 for none, 1 for full ink.
    struct Coverage {
        let width: Int
        let height: Int
        var values: [Float]

        /// From a bitmap: its alpha (`onWhite` false: a glyph drawn on
        /// clear), or its darkness (`onWhite` true: the previews are opaque,
        /// ink on white, a badge in red). Darkness is how far the darkest
        /// channel falls from white; the blue guide lines some previews
        /// carry read as no ink.
        init(_ image: CGImage, onWhite: Bool) {
            width = image.width
            height = image.height
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            if let context = CGContext(
                data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) {
                context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            }
            values = stride(from: 0, to: pixels.count, by: 4).map { index in
                guard onWhite else { return Float(pixels[index + 3]) / 255 }
                let red = pixels[index], green = pixels[index + 1], blue = pixels[index + 2]
                // A guide line (cyan, blue) is no ink; a badge (red) is.
                if Int(blue) > Int(red) + 60 { return 0 }
                return 1 - Float(min(red, green, blue)) / 255
            }
        }

        init(width: Int, height: Int, values: [Float]) {
            self.width = width; self.height = height; self.values = values
        }

        /// The box of the ink at half coverage or more, in pixels.
        var inkBox: (minX: Int, minY: Int, maxX: Int, maxY: Int)? {
            var minX = Int.max, minY = Int.max, maxX = -1, maxY = -1
            for y in 0..<height {
                for x in 0..<width where values[y * width + x] >= 0.5 {
                    minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                }
            }
            return maxX < 0 ? nil : (minX, minY, maxX, maxY)
        }

        /// The ink cropped to its box and fitted, by its longer side, into a
        /// `side`-pixel square, centred: each target pixel averages the
        /// source pixels it covers, each weighted by the area it covers.
        /// By area, so an ink box smaller than the square (a preview drawn
        /// at one pixel per unit, the map pin's 56) is enlarged without
        /// holes: a source pixel spans more than one target pixel, and
        /// sending it to the one under its centre alone left every eighth
        /// row and column of the pin empty (#2954).
        func fitted(side: Int) -> Coverage? {
            guard let box = inkBox else { return nil }
            let boxWidth = box.maxX - box.minX + 1, boxHeight = box.maxY - box.minY + 1
            let scale = Float(side) / Float(max(boxWidth, boxHeight))
            let offsetX = (Float(side) - Float(boxWidth) * scale) / 2
            let offsetY = (Float(side) - Float(boxHeight) * scale) / 2
            var sums = [Float](repeating: 0, count: side * side)
            var weights = [Float](repeating: 0, count: side * side)
            let columns = (box.minX...box.maxX).map { x in
                Self.spans(from: offsetX + Float(x - box.minX) * scale, length: scale, side: side)
            }
            for y in box.minY...box.maxY {
                let top = offsetY + Float(y - box.minY) * scale
                for (ty, coverY) in Self.spans(from: top, length: scale, side: side) {
                    for x in box.minX...box.maxX {
                        for (tx, coverX) in columns[x - box.minX] {
                            let weight = coverX * coverY
                            sums[ty * side + tx] += values[y * width + x] * weight
                            weights[ty * side + tx] += weight
                        }
                    }
                }
            }
            return Coverage(width: side, height: side, values: zip(sums, weights).map { $1 > 0 ? $0 / $1 : 0 })
        }

        /// The target pixels a source pixel spans along one axis, from
        /// `start` for `length` target pixels, each with the length it covers.
        static func spans(from start: Float, length: Float, side: Int) -> [(Int, Float)] {
            let end = start + length
            let first = max(0, Int(start.rounded(.down)))
            let last = min(side - 1, Int(end.rounded(.up)) - 1)
            guard first <= last else { return [] }
            return (first...last).compactMap { index in
                let covered = min(end, Float(index + 1)) - max(start, Float(index))
                return covered > 0 ? (index, covered) : nil
            }
        }

        /// Softened by a 3 × 3 box, so half a pixel of crop or rounding
        /// between the two drawings costs little on a thin stroke.
        var softened: Coverage {
            var out = values
            for y in 0..<height {
                for x in 0..<width {
                    var sum: Float = 0, count: Float = 0
                    for dy in -1...1 {
                        for dx in -1...1 {
                            let nx = x + dx, ny = y + dy
                            guard nx >= 0, nx < width, ny >= 0, ny < height else { continue }
                            sum += values[ny * width + nx]
                            count += 1
                        }
                    }
                    out[y * width + x] = sum / count
                }
            }
            return Coverage(width: width, height: height, values: out)
        }

        /// The shared ink over the ink of either, pixel by pixel:
        /// Σ min / Σ max of the two coverages. 1 for the same drawing; soft,
        /// so a stroke's anti-aliased edge half a pixel off costs little.
        func overlap(with other: Coverage) -> Float {
            var shared: Float = 0, either: Float = 0
            for (mine, theirs) in zip(values, other.values) {
                shared += min(mine, theirs)
                either += max(mine, theirs)
            }
            return either == 0 ? 0 : shared / either
        }
    }

    /// The glyph as the app draws it, black on clear, at 64 pt and 2×: its
    /// ink box is larger than the fitted square. A preview's may be smaller
    /// (the map pin's): the fit enlarges it by area (`fitted(side:)`).
    static func rendered(_ symbol: AppSymbol) -> CGImage? {
        guard let image = symbol.image(AppSymbol.fixed(64)) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let pad: CGFloat = 4
        let size = CGSize(width: image.size.width + 2 * pad, height: image.size.height + 2 * pad)
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.withTintColor(.black, renderingMode: .alwaysOriginal).draw(at: CGPoint(x: pad, y: pad))
        }.cgImage
    }

    @Test(arguments: AppSymbol.allCases)
    func everyGlyphIsTheDrawingItsRecipeMade(_ symbol: AppSymbol) throws {
        let url = try #require(Self.previews[symbol.rawValue], "\(symbol.rawValue) has no preview in dev/symbols")
        let preview = try #require(UIImage(contentsOfFile: url.path)?.cgImage, "\(url.lastPathComponent) does not decode")
        let source = try #require(Coverage(preview, onWhite: true).fitted(side: Self.side), "\(url.lastPathComponent) is blank")
        let drawn = try #require(Self.rendered(symbol).flatMap { Coverage($0, onWhite: false).fitted(side: Self.side) }, "\(symbol.rawValue) draws nothing")
        let overlap = drawn.softened.overlap(with: source.softened)
        print("[symbol-source] \(symbol.rawValue) \(overlap)")
        #expect(overlap >= Self.bar, "\(symbol.rawValue) as drawn overlaps its preview \(overlap) (≥ \(Self.bar)): re-export it from its recipe")
    }

    /// The comparison can fail: a glyph against another's preview falls
    /// well under the bar.
    @Test(arguments: [(AppSymbol.link, "core.copy"), (.like, "core.star"), (.bell, "core.trash"), (.search, "core.settings")])
    func anotherGlyphsPreviewFallsUnderTheBar(_ pair: (AppSymbol, String)) throws {
        let url = try #require(Self.previews[pair.1])
        let preview = try #require(UIImage(contentsOfFile: url.path)?.cgImage)
        let source = try #require(Coverage(preview, onWhite: true).fitted(side: Self.side))
        let drawn = try #require(Self.rendered(pair.0).flatMap { Coverage($0, onWhite: false).fitted(side: Self.side) })
        let overlap = drawn.softened.overlap(with: source.softened)
        print("[symbol-source] \(pair.0.rawValue) against \(pair.1): \(overlap)")
        #expect(overlap < Self.bar - 0.1, "\(pair.0.rawValue) passes as \(pair.1): \(overlap)")
    }
}
