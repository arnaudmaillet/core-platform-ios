import Testing
import UIKit
@testable import DesignSystem

/// Every glyph alone in a container is centred for the eye (#3165): the one
/// table (`OpticalCentre`) against the glyphs as drawn, and what the native
/// containers make of it.
@MainActor
struct OpticalCentreTests {
    /// The family: each glyph once, by its outline.
    static let outlines = AppSymbol.allCases.filter { $0 == $0.outline }

    // MARK: - The measure

    /// Where a glyph's visual centre stands off its image's, per point of
    /// size, right (+x) and down (+y): the mean of the ink's centre of mass
    /// and of its overall shape's (its convex hull's).
    static func visualCentre(_ symbol: AppSymbol) throws -> UIOffset {
        let size: CGFloat = 100, scale: CGFloat = 1, pad: CGFloat = 4
        let image = try #require(symbol.image(AppSymbol.fixed(size)), "\(symbol.rawValue)")
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let canvas = CGSize(width: image.size.width + 2 * pad, height: image.size.height + 2 * pad)
        let drawn = try #require(UIGraphicsImageRenderer(size: canvas, format: format).image { _ in
            image.withTintColor(.black, renderingMode: .alwaysOriginal).draw(at: CGPoint(x: pad, y: pad))
        }.cgImage)
        let ink = SymbolSourceTests.Coverage(drawn, onWhite: false)
        var mass = CGPoint.zero, total: CGFloat = 0
        var edge: [CGPoint] = []
        for y in 0..<ink.height {
            var first: Int?, last = 0
            for x in 0..<ink.width {
                let value = CGFloat(ink.values[y * ink.width + x])
                guard value > 0 else { continue }
                mass.x += (CGFloat(x) + 0.5) * value
                mass.y += (CGFloat(y) + 0.5) * value
                total += value
                if value >= 0.5 { first = first ?? x; last = x }
            }
            guard let first else { continue }
            for line in [y, y + 1] {
                edge.append(CGPoint(x: first, y: line))
                edge.append(CGPoint(x: last + 1, y: line))
            }
        }
        try #require(total > 0 && edge.count > 2, "\(symbol.rawValue) draws no ink")
        let hull = Self.hullCentre(edge)
        let unit = size * scale
        return UIOffset(
            horizontal: ((mass.x / total + hull.x) / 2 - CGFloat(ink.width) / 2) / unit,
            vertical: ((mass.y / total + hull.y) / 2 - CGFloat(ink.height) / 2) / unit
        )
    }

    /// The centre of the convex hull of `points`, by area.
    private static func hullCentre(_ points: [CGPoint]) -> CGPoint {
        let sorted = points.sorted { $0.x != $1.x ? $0.x < $1.x : $0.y < $1.y }
        func half(_ points: [CGPoint]) -> [CGPoint] {
            var line: [CGPoint] = []
            for point in points {
                while line.count > 1 {
                    let a = line[line.count - 2], b = line[line.count - 1]
                    if (b.x - a.x) * (point.y - a.y) - (b.y - a.y) * (point.x - a.x) > 0 { break }
                    line.removeLast()
                }
                line.append(point)
            }
            return Array(line.dropLast())
        }
        let hull = half(sorted) + half(sorted.reversed())
        var area: CGFloat = 0, centre = CGPoint.zero
        for (index, p) in hull.enumerated() {
            let q = hull[(index + 1) % hull.count]
            let cross = p.x * q.y - q.x * p.y
            area += cross
            centre.x += (p.x + q.x) * cross
            centre.y += (p.y + q.y) * cross
        }
        return CGPoint(x: centre.x / (3 * area), y: centre.y / (3 * area))
    }

    /// The measure of a glyph's two faces: its outline's and its fill's mean.
    static func measured(_ outline: AppSymbol) throws -> UIOffset {
        if let known = measures[outline] { return known }
        let a = try visualCentre(outline), b = try visualCentre(outline.filled)
        let mean = UIOffset(horizontal: (a.horizontal + b.horizontal) / 2, vertical: (a.vertical + b.vertical) / 2)
        measures[outline] = mean
        return mean
    }
    private static var measures: [AppSymbol: UIOffset] = [:]

    // MARK: - The table

    /// ⚠️ A NEW GLYPH THAT LEANS FAILS HERE until someone looks at it in a
    /// bubble: give it a line in `OpticalCentre.leans` (about half the
    /// measure; all of it for a pointed one), or in `settled` with the reason
    /// it stays put.
    @Test func aGlyphThatLeansIsInTheTableOrListedAsFine() throws {
        var unlisted: [String] = [], stale: [String] = []
        for symbol in Self.outlines {
            let lean = try Self.measured(symbol)
            let off = hypot(lean.horizontal, lean.vertical)
            let listed = OpticalCentre.leans[symbol] != nil || OpticalCentre.settled[symbol] != nil
            let text = "\(symbol.rawValue) \(String(format: "(%.3f, %.3f)", lean.horizontal, lean.vertical))"
            if off > OpticalCentre.limit, !listed { unlisted.append(text) }
            if off > OpticalCentre.limit * 0.85, !listed { print("[optical] close to the limit: \(text)") }
            if off < OpticalCentre.limit * 0.6, OpticalCentre.settled[symbol] != nil { stale.append(text) }
        }
        #expect(unlisted.isEmpty, "these lean past \(OpticalCentre.limit) per point and nobody has looked at them: \(unlisted)")
        #expect(stale.isEmpty, "these are listed as leaning and no longer do: \(stale)")
    }

    /// Each move brings its glyph's visual centre nearer the middle, and
    /// never past it: a glyph drawn again keeps no move of its old drawing.
    @Test func everyMoveBringsItsGlyphNearerTheMiddle() throws {
        var wrong: [String] = []
        for (symbol, lean) in OpticalCentre.leans {
            #expect(symbol == symbol.outline, "\(symbol.rawValue) is keyed by its fill")
            #expect(OpticalCentre.settled[symbol] == nil, "\(symbol.rawValue) is both moved and listed as fine")
            let measure = try Self.measured(symbol)
            let before = hypot(measure.horizontal, measure.vertical)
            let after = hypot(measure.horizontal - lean.horizontal, measure.vertical - lean.vertical)
            // A move is the measure, or part of it: 0.012 per point is 0.2 pt in a bar.
            let slack: CGFloat = 0.012
            func within(_ move: CGFloat, _ measure: CGFloat) -> Bool {
                move == 0 || (move * measure > 0 && abs(move) <= abs(measure) + slack)
            }
            if after >= before || !within(lean.horizontal, measure.horizontal) || !within(lean.vertical, measure.vertical) {
                wrong.append("\(symbol.rawValue): moved for \(lean), measured \(measure)")
            }
        }
        #expect(wrong.isEmpty, "\(wrong)")
    }

    /// Turning on never makes a glyph jump, nor does a badge or a slash that
    /// takes its place in the same bubble.
    @Test func twoFacesOfOneControlTakeOneMove() {
        for symbol in AppSymbol.allCases {
            #expect(OpticalCentre.lean(of: symbol) == OpticalCentre.lean(of: symbol.outline), "\(symbol.rawValue)")
        }
        let inOnePlace: [[AppSymbol]] = [
            [.bell, .bellBadge, .bellSlash], [.home, .homeBadge], [.tabMessage, .tabMessageBadge], [.lock, .lockOpen],
            [.mappin, .mappinSlash], [.musicNote, .musicNoteSlash], [.bookmark, .bookmarkSlash], [.play, .pause], [.wifi, .wifiSlash, .wifiAlert],
            [.alignLeft, .alignCenter, .alignRight],
        ]
        for group in inOnePlace {
            #expect(Set(group.map { NSCoder.string(for: OpticalCentre.lean(of: $0)) }).count == 1, "\(group.map(\.rawValue)) do not move together")
        }
    }

    // MARK: - The image

    /// Its alignment rectangle keeps its size and is centred on the glyph's
    /// visual centre, at any size, and asking twice changes nothing.
    @Test(arguments: [AppSymbol.chevronLeft, .send, .lock, .search])
    func theAlignmentRectangleIsCentredOnTheVisualCentre(_ symbol: AppSymbol) throws {
        for size in [CGFloat(12), 17, 34] {
            let plain = try #require(symbol.image(AppSymbol.fixed(size)))
            for alone in [plain.standingAlone(), plain.standingAlone().standingAlone()] {
                let insets = alone.alignmentRectInsets, before = plain.alignmentRectInsets
                #expect(abs((insets.top + insets.bottom) - (before.top + before.bottom)) < 0.01)
                #expect(abs((insets.left + insets.right) - (before.left + before.right)) < 0.01)
                let lean = OpticalCentre.lean(of: symbol)
                #expect(abs((insets.left - insets.right) / 2 - lean.horizontal * size) < 0.05, "\(symbol.rawValue) \(size): \(insets)")
                #expect(abs((insets.top - insets.bottom) / 2 - lean.vertical * size) < 0.05, "\(symbol.rawValue) \(size): \(insets)")
                #expect(alone.isSymbolImage && alone.size == plain.size)
            }
        }
    }

    /// A glyph beside a word or at a row's end keeps its edge: nothing moves
    /// unless a container asks.
    @Test func aGlyphNobodyAsksToCentreIsLeftAsItIs() throws {
        let plain = try #require(AppSymbol.chevronRight.image(AppSymbol.fixed(17)))
        _ = plain.standingAlone()
        #expect(try #require(AppSymbol.chevronRight.image(AppSymbol.fixed(17))).alignmentRectInsets == plain.alignmentRectInsets)
        let system = try #require(UIImage(systemName: "gear"))
        #expect(system.standingAlone() === system, "a system symbol is not ours to move")
    }

    // MARK: - In the native containers

    /// A bar and a round button lay the glyph's visual centre on the middle
    /// of their bubble, within half a point (the bar and
    /// the button round the image's frame to a pixel), up to the app's text
    /// size ceiling.
    @Test(arguments: [UIContentSizeCategory.large, TextSizeCeiling.maximum])
    func aBarAndARoundButtonCentreTheVisualCentre(_ category: UIContentSizeCategory) throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.traitOverrides.preferredContentSizeCategory = category
        let nav = UINavigationController(rootViewController: UIViewController())
        window.rootViewController = nav
        window.isHidden = false
        defer { window.isHidden = true }
        let top = try #require(nav.topViewController)
        func all(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(all) }
        func check(_ symbol: AppSymbol, in name: String, _ root: UIView, bubble: (UIView) -> Bool) throws {
            let view = try #require(all(root).compactMap { $0 as? UIImageView }.last { $0.image?.isSymbolImage == true }, "\(name): no glyph")
            var up: UIView = view
            while !bubble(up), let next = up.superview { up = next }
            let glyph = view.convert(view.bounds, to: nil), circle = up.convert(up.bounds, to: nil)
            // As drawn: the glyph's height over its height at 100 pt.
            let points = glyph.height / (try #require(symbol.image(AppSymbol.fixed(100)))).size.height * 100
            let lean = OpticalCentre.lean(of: symbol)
            let off = CGPoint(x: glyph.midX + lean.horizontal * points - circle.midX, y: glyph.midY + lean.vertical * points - circle.midY)
            print("[optical] \(category == .large ? "large" : "ceiling") \(name) \(symbol.rawValue) at \(String(format: "%.1f", points)) pt: off \(String(format: "%.2f %.2f", off.x, off.y)) in \(circle.size)")
            #expect(abs(off.x) <= 0.5 && abs(off.y) <= 0.5, "\(name) \(symbol.rawValue): its visual centre stands \(off) off the bubble's")
        }
        for symbol in [AppSymbol.chevronLeft, .chevronRight, .chevronUp, .send, .lock, .search, .bell, .refreshArrow] {
            top.navigationItem.rightBarButtonItem = BarItems.icon(id: "t", image: symbol.image(), label: "t") {}
            nav.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            try check(symbol, in: "bar", nav.navigationBar) { String(describing: type(of: $0)).contains("UIButtonBarButton") }
            // Made at the app's text size, as the scene has it.
            let bubble = TextSizeCeiling.$testing.withValue(category) {
                AppIconButton(style: .bubble(.quiet), content: .symbol(symbol.rawValue))
            }
            var glass = UIButton.Configuration.glass()
            glass.setGlyphAlone(symbol.image(AppSymbol.fixed(15, weight: .semibold)))
            for (name, button) in [("AppIconButton", bubble as UIControl), ("glass button", UIButton(configuration: glass))] {
                button.frame = CGRect(x: 100, y: 300, width: 44, height: 44)
                TextSizeCeiling.$testing.withValue(category) {
                    top.view.addSubview(button)
                    window.updateTraitsIfNeeded()
                    button.layoutIfNeeded()
                }
                try check(symbol, in: name, button) { $0 === button }
                button.removeFromSuperview()
            }
        }
    }

    /// The saved star, tinted, moves as the star at rest: the gold swaps in
    /// without a jump.
    @Test func theSavedStarStandsWhereTheStarAtRestDoes() throws {
        let rest = try #require(SaveStar.image(saved: false)).standingAlone().alignmentRectInsets
        let saved = try #require(SaveStar.image(saved: true)).standingAlone().alignmentRectInsets
        #expect(abs((rest.top - rest.bottom) - (saved.top - saved.bottom)) < 0.05, "\(rest) → \(saved)")
        #expect(rest != (try #require(SaveStar.image(saved: false)).alignmentRectInsets), "the star is not moved")
    }
}
