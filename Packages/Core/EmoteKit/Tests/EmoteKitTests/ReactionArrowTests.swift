import DesignSystem
import Testing
import UIKit
@testable import EmoteKit

/// The arrow of the rail and of the library (#3215): one bubble of glass, the
/// app's own chevron in it, whose point comes down through a flat line to the
/// other side; its glass materialises on the window at its moment.
@MainActor
@Suite(.serialized, .sharesMainThread)
struct ReactionArrowTests {
    /// `view`'s ink, one byte a pixel at 3×, black on clear.
    private func ink(_ size: CGSize, _ draw: (UIGraphicsImageRendererContext) -> Void) throws -> [Double] {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: size, format: format).image(actions: draw)
        let source = try #require(image.cgImage)
        let width = source.width, height = source.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = try #require(CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        return stride(from: 3, to: bytes.count, by: 4).map { Double(bytes[$0]) / 255 }
    }

    /// The line drawn is the app's chevron, up and down: the same ink as the
    /// two symbols, but for the edges' smoothing.
    @Test(arguments: [CGFloat(1), -1]) func theLineIsTheAppsOwnChevron(_ apex: CGFloat) throws {
        let up = try #require(ReactionArrowGlyph.symbol)
        let size = CGSize(width: 34, height: 34)
        let glyph = ReactionArrowGlyph(frame: CGRect(origin: .zero, size: size))
        glyph.apex = apex
        glyph.layoutIfNeeded()
        let drawn = try ink(size) { glyph.layer.render(in: $0.cgContext) }
        let lift = OpticalCentre.offset(for: up).vertical * apex
        let expected = try ink(size) { context in
            context.cgContext.translateBy(x: size.width / 2, y: size.height / 2 + lift)
            if apex < 0 { context.cgContext.scaleBy(x: 1, y: -1) }
            up.withTintColor(.black, renderingMode: .alwaysOriginal)
                .draw(at: CGPoint(x: -up.size.width / 2, y: -up.size.height / 2))
        }
        let total = expected.reduce(0, +)
        #expect(total > 50, "guard: the symbol draws")
        let apart = zip(drawn, expected).reduce(0) { $0 + abs($1.0 - $1.1) }
        #expect(apart < total * 0.2, "the line is not the symbol: \(apart) of \(total)")
    }

    /// Folded flat it is a level line, never a chevron on its side.
    @Test func halfwayItIsAFlatLine() throws {
        let glyph = ReactionArrowGlyph(frame: CGRect(x: 0, y: 0, width: 34, height: 34))
        glyph.apex = 0
        glyph.layoutIfNeeded()
        let path = try #require((glyph.layer as? CAShapeLayer)?.path?.boundingBoxOfPath)
        #expect(path.height < 0.001 && path.width > 8)
        #expect(CATransform3DIsIdentity(glyph.layer.transform))
    }

    /// The glyph is the glass's own content, with the button that hears the
    /// touch; the glass waits for its moment, on the window only.
    @Test func itsGlassMaterialisesAtItsMomentOnTheWindow() throws {
        let arrow = ReactionArrowView(frame: CGRect(x: 100, y: 100, width: 34, height: 34))
        #expect(arrow.debugGlyph.isDescendant(of: arrow.glass.contentView))
        #expect(arrow.button.isDescendant(of: arrow.glass.contentView))
        arrow.materialise(after: 0)
        #expect(!arrow.wearsGlass, "glass built off the window")
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 400))
        window.addSubview(arrow)
        #expect(!arrow.wearsGlass && arrow.glass.effect == nil)
        arrow.materialise(after: 0.15)
        #expect(!arrow.wearsGlass, "the glass came before its moment")
        let moment = try #require(arrow.pendingGlassChange, "no materialising at its moment")
        moment.perform()
        moment.cancel()
        #expect(arrow.wearsGlass && arrow.glass.effect is UIGlassEffect && arrow.debugGlyph.alpha == 1)
        arrow.materialise(after: 0.15)
        arrow.removeFromSuperview()
        #expect(!arrow.wearsGlass && arrow.glass.effect == nil, "the glass stayed off the window")
        #expect(arrow.pendingGlassChange == nil, "a materialising outlived it")
    }

    /// Its reach is what it is told, all of it the button's.
    @Test func itsReachIsItsButtons() {
        let arrow = ReactionArrowView(frame: CGRect(x: 0, y: 0, width: 34, height: 34))
        arrow.touchOutsets = UIEdgeInsets(top: 10, left: 20, bottom: 0, right: 0)
        arrow.layoutIfNeeded()
        #expect(arrow.hitTest(CGPoint(x: -19, y: -9), with: nil) === arrow.button)
        #expect(arrow.hitTest(CGPoint(x: -21, y: 10), with: nil) == nil)
        #expect(arrow.hitTest(CGPoint(x: 17, y: 35), with: nil) == nil)
    }
}
