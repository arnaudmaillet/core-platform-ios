import DesignSystem
import Testing
import UIKit
@testable import Settings

/// ⚠️ EVERY SETTINGS GLYPH CARRIES ONE VISUAL WEIGHT (#2894, the owner on the
/// device, 2026-12-13: "Family and Teens" and "Playback and Sound" read
/// larger than Account, the key, the wallet, the target; "le poids visuel
/// doit être identique sur toutes les icônes").
///
/// The rows drew every glyph the same way (`UIListContentConfiguration`,
/// the body's 17 pt, no per-row scale): the difference was in the glyphs,
/// each sized as tall as the system glyph its row drew, so the wide ones
/// (two people, play and waves) carried far more than the square ones. The
/// family's recipe now sizes them by one optical size,
/// ⁴√(ink width · ink height · convex hull area)
/// (`dev/symbols/family/README.md`, OwnerTrace's `opticalSize`), equal to
/// the lock's, the bell's and the emote's mean.
///
/// Each root row's glyph, and Save Battery's, is drawn as the row draws it
/// and measured against the anchors' mean (the recipe's `opticalSize.anchors`):
/// every glyph sized by the rule stands within `band` of it, the anchors
/// themselves, drawn before the rule, within `anchorBand`. Before the fix
/// (each as tall as the system glyph its row drew), the two people stood
/// 28 % over it, the play and waves 17 %, the account 15 %, the scales 11 %;
/// the wallet 12 % under it, the key 9 %, the drive 8 %.
@MainActor
struct SettingsGlyphWeightTests {
    /// The family's anchors (`dev/symbols/family/manifest.json`,
    /// `opticalSize.anchors`): Privacy's lock, the bell, the emote.
    static let anchors: Set<AppSymbol> = [.lock, .bell, .emote]
    /// How far a glyph sized by the rule may stand from the anchors' mean:
    /// the recipe puts each on it; UIKit's raster and rounding move it by
    /// under 1 %.
    static let band: CGFloat = 0.02
    /// How far an anchor may: the bell stands 5.3 % under the mean, the
    /// emote 6 % over (validated by the owner before the rule, #2693, #2777).
    static let anchorBand: CGFloat = 0.08
    /// A glyph's share of the target (`opticalTrim` in the manifest): the
    /// key, a sparse diagonal, read larger than the others at the full size
    /// on the owner's device (2026-12-13: "réduis un peu la taille de la
    /// clé"), so it stands 10 % under it.
    static let trims: [AppSymbol: CGFloat] = [.key: 0.9]

    @Test func everyRowGlyphCarriesTheSameOpticalSize() throws {
        // The page's rows: the root sections' glyphs and Save Battery's.
        let glyphs: [AppSymbol] = SettingsSection.allCases.map(\.symbol) + [.battery]
        // As the list cell lays its image: the body's text style at the
        // default text size (17 pt).
        let body = UIImage.SymbolConfiguration(textStyle: .body)
            .withTraitCollection(UITraitCollection(preferredContentSizeCategory: .large))
        var sizes: [(AppSymbol, CGFloat)] = []
        for glyph in glyphs {
            let drawn = try #require(glyph.image(body), "\(glyph.rawValue) does not resolve")
            sizes.append((glyph, try #require(OpticalInk(drawn), "\(glyph.rawValue) paints nothing").size))
        }
        let anchored = sizes.filter { Self.anchors.contains($0.0) }.map(\.1)
        #expect(anchored.count == Self.anchors.count, "an anchor left the page")
        let mean = anchored.reduce(0, +) / CGFloat(max(anchored.count, 1))
        for (glyph, size) in sizes {
            let off = size / (mean * (Self.trims[glyph] ?? 1)) - 1
            let band = Self.anchors.contains(glyph) ? Self.anchorBand : Self.band
            print(String(format: "[settings-glyph] %@ optical %.2f pt (%+.1f%%)", glyph.rawValue, Double(size), Double(off * 100)))
            #expect(abs(off) <= band, "\(glyph.rawValue) stands \(String(format: "%+.1f", Double(off * 100))) % off the anchors' optical size (\(size) pt vs \(mean))")
        }
    }
}

/// A glyph's optical size, measured on its bitmap at 4×: ⁴√(w · h · hull),
/// the ink box's sides (alpha ≥ 0.5) and the area of the ink's convex hull,
/// in points.
struct OpticalInk {
    let size: CGFloat

    init?(_ image: UIImage) {
        let scale: CGFloat = 4, pad: CGFloat = 2
        let width = Int(ceil((image.size.width + 2 * pad) * scale))
        let height = Int(ceil((image.size.height + 2 * pad) * scale))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        UIGraphicsPushContext(context)
        image.withTintColor(.black, renderingMode: .alwaysOriginal).draw(at: CGPoint(x: pad, y: pad))
        UIGraphicsPopContext()
        guard let data = context.data else { return nil }
        let bytes = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        // Each row's first and last solid pixel: the hull's candidates.
        var points: [CGPoint] = []
        var minX = Int.max, maxX = -1, minY = Int.max, maxY = -1
        for y in 0..<height {
            var first = -1, last = -1
            for x in 0..<width where bytes[(y * width + x) * 4 + 3] >= 128 {
                if first < 0 { first = x }
                last = x
            }
            guard first >= 0 else { continue }
            minX = min(minX, first); maxX = max(maxX, last); minY = min(minY, y); maxY = max(maxY, y)
            for corner in [(first, y), (last + 1, y), (first, y + 1), (last + 1, y + 1)] {
                points.append(CGPoint(x: CGFloat(corner.0), y: CGFloat(corner.1)))
            }
        }
        guard maxX >= 0 else { return nil }
        let boxWidth = CGFloat(maxX - minX + 1) / scale, boxHeight = CGFloat(maxY - minY + 1) / scale
        let hull = Self.hullArea(points) / (scale * scale)
        size = CGFloat(pow(Double(boxWidth * boxHeight * hull), 0.25))
    }

    /// The area of the points' convex hull (a monotone chain).
    static func hullArea(_ unsorted: [CGPoint]) -> CGFloat {
        let points = unsorted.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        func cross(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
            (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
        }
        var hull: [CGPoint] = []
        for point in points {
            while hull.count >= 2 && cross(hull[hull.count - 2], hull[hull.count - 1], point) <= 0 { hull.removeLast() }
            hull.append(point)
        }
        let lower = hull.count + 1
        for point in points.reversed() {
            while hull.count >= lower && cross(hull[hull.count - 2], hull[hull.count - 1], point) <= 0 { hull.removeLast() }
            hull.append(point)
        }
        hull.removeLast()
        guard hull.count > 2 else { return 0 }
        var twice: CGFloat = 0
        for index in hull.indices {
            let a = hull[index], b = hull[(index + 1) % hull.count]
            twice += a.x * b.y - b.x * a.y
        }
        return abs(twice) / 2
    }
}
