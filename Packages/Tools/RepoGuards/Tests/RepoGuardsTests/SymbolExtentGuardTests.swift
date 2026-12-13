import Foundation
import RepoGuards
import Testing

/// No custom glyph reaches far past the family in its template (#2877): above
/// the cap line, below the baseline, into its side margins.
///
/// Each glyph is placed by its recipe with its box's middle 2.2 units below
/// the cap height's middle and a 4-unit side margin (#1566), and stands as
/// tall as the system glyph it replaces. Its reach past the cap line and the
/// baseline is read from its symbolset's Regular-S master (the paths' points:
/// the recipes split curves at their extremes, so the points bound the ink).
///
/// - **The side margins** are at least 3.9 units on both sides, the tracers'
///   rounding of the 4 (#1566: a glyph on its margin guide lost its edge).
/// - **The reach below the baseline** (and so above the cap line, the box
///   being centred) stays within the family's upper fence: the third
///   quartile plus 1.5 times the spread between the quartiles, over every
///   symbolset. A glyph past it is listed below with its reason.
///
/// Whether each glyph is drawn whole in its image, at every size the app asks
/// for, is DesignSystem's `SymbolMarginTests`; this guard keeps the set's
/// drawings in one band, so a glyph far taller than the rest is a decision.
/// A repository guard (`RepoGuards`, #2371): every pull request runs it.
struct SymbolExtentGuardTests {
    private static var root: URL { RepoRoot.url }

    /// The template's cap height above the baseline (`template-head.svg`).
    static let capHeight = 70.459

    /// Glyphs past the family's fence, and why.
    static let tallGlyphs: [String: String] = [
        "core.copy": "as tall as the system's doc.on.doc, which it replaces (AppSymbolSizeTests)",
        "core.copy.fill": "core.copy's box",
        "core.paste": "as tall as core.copy, beside it in the code fields",
        "core.paste.fill": "core.paste's box",
    ]

    struct Extent {
        let name: String
        /// Units above the cap line and below the baseline (negative: short of it).
        let aboveCap: Double
        let belowBaseline: Double
        let leftMargin: Double
        let rightMargin: Double
    }

    static func number(_ attribute: String, in line: Substring) -> Double? {
        guard let start = line.range(of: "\(attribute)=\"") else { return nil }
        let rest = line[start.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        return Double(rest[..<end])
    }

    static func extents() throws -> [Extent] {
        let catalog = root.appendingPathComponent("Packages/Core/DesignSystem/Sources/DesignSystem/Resources/Symbols.xcassets")
        var extents: [Extent] = []
        for folder in try FileManager.default.contentsOfDirectory(atPath: catalog.path).sorted() where folder.hasSuffix(".symbolset") {
            let name = String(folder.dropLast(".symbolset".count))
            let svg = try String(contentsOf: catalog.appendingPathComponent("\(folder)/\(name).svg"), encoding: .utf8)
            let lines = svg.split(separator: "\n")
            let left = try #require(lines.first { $0.contains("id=\"left-margin-Regular-S\"") }.flatMap { number("x1", in: $0) }, "\(name)")
            let right = try #require(lines.first { $0.contains("id=\"right-margin-Regular-S\"") }.flatMap { number("x1", in: $0) }, "\(name)")
            let open = try #require(svg.range(of: "<g id=\"Regular-S\" transform=\"matrix(1 0 0 1 "), "\(name) has no Regular-S master")
            let matrix = svg[open.upperBound...].prefix { $0 != ")" }.split(separator: " ").compactMap { Double($0) }
            let originX = try #require(matrix.first)
            let body = String(svg[open.upperBound...]).components(separatedBy: "</g>")[0]
            var xs: [Double] = [], ys: [Double] = []
            for data in body.components(separatedBy: " d=\"").dropFirst() {
                // M, L, C and Z, absolute: every number pair is a point.
                let numbers = data.prefix { $0 != "\"" }
                    .split { $0.isLetter || $0 == " " || $0 == "," }
                    .compactMap { Double($0) }
                for index in stride(from: 0, to: numbers.count - 1, by: 2) {
                    xs.append(numbers[index] + originX)
                    ys.append(numbers[index + 1])
                }
            }
            guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else {
                Issue.record("\(name) has no path in its Regular-S master")
                continue
            }
            extents.append(Extent(name: name, aboveCap: -minY - capHeight, belowBaseline: maxY, leftMargin: minX - left, rightMargin: right - maxX))
        }
        return extents
    }

    @Test func everyGlyphKeepsItsSideMargins() throws {
        let tight = try Self.extents().filter { min($0.leftMargin, $0.rightMargin) < 3.9 }
        #expect(tight.isEmpty, """
            a glyph keeps 4 units between its ink and its margin guides (#1566), or its edge is lost at small sizes: \
            \(tight.map { "\($0.name) \($0.leftMargin) | \($0.rightMargin)" })
            """)
    }

    @Test func noGlyphReachesFarPastTheFamily() throws {
        let extents = try Self.extents()
        let below = extents.map(\.belowBaseline).sorted()
        func quartile(_ fraction: Double) -> Double { below[Int((Double(below.count - 1) * fraction).rounded())] }
        let fence = quartile(0.75) + 1.5 * (quartile(0.75) - quartile(0.25))
        let far = extents.filter { max($0.belowBaseline, $0.aboveCap) > fence && Self.tallGlyphs[$0.name] == nil }
        print("[symbol-extents] fence \(fence) units below the baseline; tallest: \(extents.sorted { $0.belowBaseline > $1.belowBaseline }.prefix(6).map { "\($0.name) \($0.belowBaseline)" })")
        #expect(far.isEmpty, """
            these glyphs reach past the family's fence (\(fence) units below the baseline or above the cap line): \
            bring them into the band, or list them in tallGlyphs with the reason: \
            \(far.map { "\($0.name) ↑\($0.aboveCap) ↓\($0.belowBaseline)" })
            """)
        let stale = Self.tallGlyphs.keys.filter { name in !extents.contains { $0.name == name && $0.belowBaseline > fence } }
        #expect(stale.isEmpty, "these glyphs are back in the band: drop them from tallGlyphs \(stale.sorted())")
    }
}
