import Testing
import UIKit
@testable import DesignSystem

/// THE FIRST AND THE LAST IMAGE ARE TODAY'S SYMBOL (#3179): no jump in size,
/// weight or place as an animation starts or ends, at the sizes the sites
/// draw. `TEST_RUNNER_BOARD_DIR=<dir> xcodebuild test …` writes the overlays.
@MainActor
struct AnimatedIconFitTests {
    struct Case: CustomTestStringConvertible, Sendable {
        let symbol: AnimatedIcon.Symbol
        let motion: String
        let role: SymbolRole
        let points: CGFloat
        let start: AppSymbol
        let end: AppSymbol
        var outline = false
        var scale = UIImage.SymbolScale.medium
        var testDescription: String { "\(symbol.rawValue) \(motion) at \(points)" }

        /// A profile's tab, one of its faces, at its row's size.
        static func tab(_ symbol: AnimatedIcon.Symbol, _ still: AppSymbol) -> [Case] {
            [false, true].map { outline in
                let face = outline ? still : still.filled
                return Case(
                    symbol: symbol, motion: outline ? "tapOutline" : "tap", role: .control, points: 15,
                    start: face, end: face, outline: outline, scale: .large
                )
            }
        }
    }

    /// The sizes are the sites': a card's glyphs, the reader's, a bar's, a tab's.
    nonisolated static let cases: [Case] = [
        Case(symbol: .heart, motion: "fill", role: .control, points: 19, start: .like, end: .like.filled),
        Case(symbol: .heart, motion: "empty", role: .control, points: 19, start: .like.filled, end: .like),
        Case(symbol: .heart, motion: "fill", role: .control, points: 15, start: .like, end: .like.filled),
        Case(symbol: .heart, motion: "fill", role: .overMedia, points: 22, start: .like.filled, end: .like.filled),
        Case(symbol: .star, motion: "fill", role: .control, points: 22, start: .save, end: .save.filled),
        Case(symbol: .star, motion: "empty", role: .control, points: 22, start: .save.filled, end: .save),
        Case(symbol: .heart, motion: "empty", role: .overMedia, points: 19, start: .like.filled, end: .like.filled),
        Case(symbol: .star, motion: "fill", role: .overMedia, points: 19, start: .save.filled, end: .save.filled),
        Case(symbol: .star, motion: "empty", role: .overMedia, points: 19, start: .save.filled, end: .save.filled),
        Case(symbol: .bell, motion: "fill", role: .control, points: 22, start: .bell, end: .bell.filled),
        Case(symbol: .bell, motion: "empty", role: .control, points: 22, start: .bell.filled, end: .bell),
        Case(symbol: .comment, motion: "tap", role: .control, points: 15, start: .comment, end: .comment),
        Case(symbol: .home, motion: "tap", role: .control, points: 22, start: .home.filled, end: .home.filled),
        Case(symbol: .messages, motion: "tap", role: .control, points: 22, start: .tabMessage.filled, end: .tabMessage.filled),
        Case(symbol: .settings, motion: "tap", role: .control, points: 22, start: .settings.filled, end: .settings.filled),
        Case(symbol: .location, motion: "tap", role: .control, points: 17, start: .location, end: .location, scale: .large),
        Case(symbol: .openComments, motion: "tap", role: .control, points: 17, start: .commentOpen, end: .commentOpen),
        Case(symbol: .heart, motion: "fill", role: .control, points: 12, start: .like, end: .like.filled, scale: .large),
        Case(symbol: .qrcode, motion: "tap", role: .control, points: 17, start: .qrcode, end: .qrcode),
        Case(symbol: .link, motion: "tap", role: .control, points: 22, start: .link, end: .link, scale: .large),
        Case(symbol: .cameraFlip, motion: "tap", role: .overMedia, points: 17, start: .cameraFlip.filled, end: .cameraFlip.filled),
        Case(symbol: .pin, motion: "fill", role: .control, points: 17, start: .bookmark, end: .bookmark.filled),
        Case(symbol: .pin, motion: "empty", role: .control, points: 17, start: .bookmark.filled, end: .bookmark),
    ] + Case.tab(.posts, .postsGrid) + Case.tab(.liked, .like) + Case.tab(.saved, .save) + Case.tab(.reposts, .repost)
        + Case.tab(.tagged, .tag) + Case.tab(.activity, .activity) + Case.tab(.channels, .megaphone)

    /// How far the ink's centre may stand from the symbol's, in points, and
    /// how much of its area may differ: well under a device pixel (0.33 pt).
    static let tolerance: CGFloat = 0.02
    static let area: CGFloat = 0.005

    @Test(arguments: cases)
    func theAnimationStartsAndEndsOnTheSymbol(_ one: Case) throws {
        let traits = UITraitCollection { $0.displayScale = 3; $0.userInterfaceStyle = .light }
        let configuration = UIImage.SymbolConfiguration(pointSize: one.points, weight: .semibold, scale: one.scale)
        let icon = AnimatedIcon(one.symbol, role: one.role, clock: AnimatedIconTests.HandClock())
        icon.reducesMotion = { false }
        icon.show(isOn: one.motion == "empty")
        icon.tapped()
        if !one.motion.hasPrefix("tap") { icon.show(isOn: one.motion == "fill") }
        let first = try #require(icon.image(configuration, inks: .init(), traits: traits, outline: one.outline))
        let fit = try #require(IconFit.of(one.symbol, outline: one.outline, configuration, traits: traits))
        let drawing = try #require(IconMotion.of(one.symbol))
        let name = one.motion.hasPrefix("tap") ? one.motion : one.motion + (one.role == .overMedia ? "OverMedia" : "")
        let motion = try #require(drawing.motions[name])
        let air = (first.size.width - fit.size.width) / 2
        let format = UIGraphicsImageRendererFormat(for: traits)
        format.opaque = false
        let last = UIGraphicsImageRenderer(size: first.size, format: format).image { renderer in
            renderer.cgContext.translateBy(x: air, y: air)
            renderer.cgContext.concatenate(fit.place)
            let ink = UIColor.black.cgColor
            drawing.draw(motion, image: motion.frames, rest: ink, on: ink, in: renderer.cgContext)
        }
        for (moment, image, symbol) in [("first", first, one.start), ("last", last, one.end)] {
            let still = try #require(symbol.image(configuration))
            #expect(still.size == fit.size, "\(one) \(moment): the symbol's box is not the fit's")
            let ours = SymbolInk(image), theirs = SymbolInk(still)
            let off = CGPoint(x: ours.mass.x - air - theirs.mass.x, y: ours.mass.y - air - theirs.mass.y)
            #expect(abs(off.x) < Self.tolerance && abs(off.y) < Self.tolerance, "\(one) \(moment): off by \(off)")
            #expect(abs(ours.area / theirs.area - 1) < Self.area, "\(one) \(moment): \(ours.area) of \(theirs.area) pt²")
            let apart = Self.farthest(image, still.padded(by: air))
            #expect(apart < 0.12, "\(one) \(moment): an edge pixel changes by \(apart)")
        }
        try board(one, first: first, last: last, air: air, configuration: configuration)
    }

    /// The host's tint carries the ink's alpha: the images carry none, or the
    /// comments' grey turned paler as it moved (filmed 2026-12-27).
    @Test func aPaleInkIsDrawnOnce() throws {
        let icon = AnimatedIcon(.comment, role: .control, clock: AnimatedIconTests.HandClock())
        icon.reducesMotion = { false }
        icon.tapped()
        let image = try #require(icon.image(.init(pointSize: 15), inks: .init(rest: .secondaryLabel), traits: .current))
        #expect(image.renderingMode == .alwaysTemplate && image.alphas()?.max() == 255)
    }

    /// What the bar lays out is the still face's box, whatever leaves it: a
    /// tab never stands elsewhere as its icon moves.
    @Test(arguments: [(TabGlyph.home, 0), (TabGlyph.messages, 0), (TabGlyph.messages, 150)])
    func aTabKeepsItsBoxAsItMoves(_ glyph: TabGlyph, _ count: Int) throws {
        let clock = AnimatedIconTests.HandClock()
        let icon = AnimatedIcon(glyph == .home ? .home : .messages, role: .control, clock: clock)
        icon.reducesMotion = { false }
        let tab = AnimatedTabIcon(icon: icon, draw: {}, rest: {})
        let box = try #require(glyph.symbol(selected: true, badged: true).image(TabGlyph.symbolConfiguration))
        tab.tapped()
        clock.step(12)
        let moving = try #require(tab.face(inBox: box, traits: .current))
        let face = TabCountBadge.face(moving, count: count, traits: .current)
        let insets = face.alignmentRectInsets
        #expect(insets.top > 0 && insets.bottom > 0 && insets.left > 0 && insets.right >= insets.left)
        #expect(abs(face.size.width - insets.left - insets.right - box.size.width) < 0.01)
        #expect(abs(face.size.height - insets.top - insets.bottom - box.size.height) < 0.01)
        #expect(abs((face.baselineOffsetFromBottom ?? 0) - insets.bottom - (box.baselineOffsetFromBottom ?? 0)) < 0.01)
        // The bar widens every item to its widest image, room included: a count
        // wider than its title would stretch the bar for as long as it moves.
        if count > 0 {
            let font = UIFont.systemFont(ofSize: 10, weight: .medium)
            let title = ("Messages" as NSString).size(withAttributes: [.font: font])
            #expect(face.size.width <= title.width, "\(face.size.width) against \(title.width)")
        }
    }

    /// The greatest change of one device pixel's coverage between the two.
    static func farthest(_ one: UIImage, _ other: UIImage) -> CGFloat {
        guard let a = one.alphas(), let b = other.alphas(), a.count == b.count else { return 1 }
        return zip(a, b).map { abs(CGFloat($0) - CGFloat($1)) / 255 }.max() ?? 1
    }

    /// Each ground, the symbol, the image, and the two overlaid: the symbol in
    /// red under the image in half-clear blue, so a border of either shows.
    private func board(
        _ one: Case, first: UIImage, last: UIImage, air: CGFloat, configuration: UIImage.SymbolConfiguration
    ) throws {
        guard let dir = ProcessInfo.processInfo.environment["BOARD_DIR"] else { return }
        let grounds: [(UIColor, UIColor)] = [(.white, .black), (.black, .white), (UIColor(red: 0.35, green: 0.5, blue: 0.3, alpha: 1), .white)]
        let cell: CGFloat = 40, zoom: CGFloat = 5
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: cell * zoom * 6, height: cell * zoom * 3)
        let sheet = UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            renderer.cgContext.interpolationQuality = .none
            for (row, ground) in grounds.enumerated() {
                for (half, pair) in [(first, one.start), (last, one.end)].enumerated() {
                    guard let still = pair.1.image(configuration)?.padded(by: air) else { continue }
                    for column in 0 ..< 3 {
                        let box = CGRect(x: CGFloat(half * 3 + column) * cell * zoom, y: CGFloat(row) * cell * zoom, width: cell * zoom, height: cell * zoom)
                        ground.0.setFill()
                        UIRectFill(box)
                        let place = CGRect(
                            x: box.midX - still.size.width * zoom / 2, y: box.midY - still.size.height * zoom / 2,
                            width: still.size.width * zoom, height: still.size.height * zoom
                        )
                        if column == 0 { still.withTintColor(ground.1, renderingMode: .alwaysOriginal).draw(in: place) }
                        if column == 1 { pair.0.withTintColor(ground.1, renderingMode: .alwaysOriginal).draw(in: place) }
                        if column == 2 {
                            still.withTintColor(.red, renderingMode: .alwaysOriginal).draw(in: place)
                            pair.0.withTintColor(.cyan, renderingMode: .alwaysOriginal).draw(in: place, blendMode: .normal, alpha: 0.5)
                        }
                    }
                }
            }
        }
        let file = "\(dir)/fit-\(one.symbol.rawValue)-\(one.motion)-\(one.role)-\(Int(one.points)).png"
        try sheet.pngData()?.write(to: URL(fileURLWithPath: file))
    }
}

private extension UIImage {
    /// This drawing as a bitmap at 3×, `air` clear on every side.
    func padded(by air: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false
        let size = CGSize(width: size.width + 2 * air, height: size.height + 2 * air)
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            withTintColor(.black, renderingMode: .alwaysOriginal).draw(at: CGPoint(x: air, y: air))
        }
    }

    func alphas() -> [UInt8]? {
        let width = Int((size.width * 3).rounded()), height = Int((size.height * 3).rounded())
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let image = cgImage, let data = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        return (0 ..< width * height).map { bytes[$0 * 4 + 3] }
    }
}
