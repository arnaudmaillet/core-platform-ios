import Testing
import UIKit
@testable import DesignSystem

/// The fade of a full-width picture into the page (#3210): its curve lands
/// flat, so nothing glows at the picture's foot; and the page is always there
/// behind the type.
struct PageFadeTests {
    /// The banner at rest on a 440 × 956 pt screen: the name's top and the
    /// picture's foot, 44 pt under the avatar.
    private static let typeTop: CGFloat = 278, foot: CGFloat = 421
    private var rest: PageFade.Span { PageFade.span(typeTop: Self.typeTop, foot: Self.foot) }

    @Test func theCurveClimbsFromThePictureToThePage() {
        #expect(PageFade.opacity(at: -1) == 0)
        #expect(PageFade.opacity(at: 0) == 0)
        #expect(PageFade.opacity(at: 1) == 1)
        #expect(PageFade.opacity(at: 2) == 1)
        var last: CGFloat = 0
        for step in 1...1000 {
            let opacity = PageFade.opacity(at: CGFloat(step) / 1000)
            #expect(opacity > last, "it goes back at \(step)")
            last = opacity
        }
        for opacity in stride(from: CGFloat(0.05), to: 1, by: 0.05) {
            #expect(abs(PageFade.opacity(at: PageFade.progress(atOpacity: opacity)) - opacity) < 0.0001)
        }
    }

    /// ⚠️ NO HALO: never more than 0.6 % of the page a point, and next to
    /// nothing over the last 15: a fade that ends steeply shows a bright line
    /// there.
    @Test func itNeverStepsAndLandsFlat() {
        let fade = rest
        for y in stride(from: fade.start.rounded(.down), to: fade.foot, by: 1) {
            let step = fade.opacity(at: y + 1) - fade.opacity(at: y)
            #expect(step <= 0.006, "\(step) at \(y)")
            if y >= fade.foot - 15 { #expect(step <= 0.0015, "\(step) at \(y), \(fade.foot - y) pt from the foot") }
        }
    }

    /// The owner's figures on that screen: from 130 pt at rest, and from 30
    /// with the page climbed to the notch.
    @Test func itStandsWhereTheOwnerChose() {
        #expect(abs(rest.start - 130) < 2, "starts at \(rest.start)")
        #expect(abs(rest.opacity(at: Self.typeTop) - 0.63) < 0.001)
        let climbed: CGFloat = 134
        let notch = PageFade.span(typeTop: Self.typeTop, foot: Self.foot, climbed: climbed)
        #expect(abs(notch.start - climbed - 30) < 2, "starts at \(notch.start - climbed) on screen")
        #expect(notch.foot == Self.foot)
        // A pull down carries the whole fade: nothing moves in the page's space.
        #expect(PageFade.span(typeTop: Self.typeTop, foot: Self.foot, climbed: -90) == rest)
    }

    /// The rule that matters: at least 54 % of the page behind the type's
    /// top, wherever the type stands and however far the page climbs.
    @Test func thePageIsAlwaysBehindTheType() {
        for typeTop in stride(from: CGFloat(60), through: 320, by: 20) {
            for below in stride(from: CGFloat(100), through: 220, by: 20) {
                for climbed in stride(from: CGFloat(0), through: 600, by: 50) {
                    let fade = PageFade.span(typeTop: typeTop, foot: typeTop + below, climbed: climbed)
                    #expect(fade.opacity(at: typeTop) >= PageFade.leastOpacityAtType - 0.0001,
                            "type \(typeTop) foot +\(below) climbed \(climbed)")
                }
            }
        }
    }

    // MARK: - The view

    @MainActor private func view() -> PageFadeView {
        let view = PageFadeView(frame: CGRect(x: 0, y: 0, width: 440, height: 421))
        view.tone = .white
        view.span = rest
        view.layoutIfNeeded()
        return view
    }

    /// What is drawn is the curve, from the start to just past the foot.
    @MainActor @Test func theViewDrawsTheCurve() {
        let view = view()
        #expect(abs(view.debugFadeFrame.minY - rest.start) < 0.01)
        #expect(view.debugFadeFrame.maxY > Self.foot, "a foot between two pixels shows the picture")
        let drawn = view.debugOpacities
        #expect(drawn.first == 0 && drawn.last == 1)
        // Between two stops the gradient is a straight line.
        for step in 0...2000 {
            let t = CGFloat(step) / 2000, at = t * CGFloat(drawn.count - 1)
            let low = min(Int(at), drawn.count - 2)
            let line = drawn[low] + (drawn[low + 1] - drawn[low]) * (at - CGFloat(low))
            #expect(abs(line - PageFade.opacity(at: t)) < 0.002, "off the curve at \(t)")
        }
    }

    /// A scroll moves one layer and repaints nothing; a stretch carries the
    /// fade down with the picture's resting top.
    @MainActor @Test func aScrollOnlyMovesTheFade() throws {
        let view = view()
        let layer = try #require(view.layer.sublayers?.first as? CAGradientLayer)
        let painted = try #require(layer.colors as NSArray?)
        view.span = PageFade.span(typeTop: Self.typeTop, foot: Self.foot, climbed: 60)
        #expect(abs(view.debugFadeFrame.minY - (rest.start + 15)) < 0.01)
        view.span = rest
        view.stretch = 90
        #expect(abs(view.debugFadeFrame.minY - (rest.start + 90)) < 0.01)
        #expect(layer.colors as NSArray? == painted)
        #expect(view.layer.mask == nil && layer.mask == nil && !layer.shouldRasterize)
        view.span = nil
        #expect(view.debugFadeFrame == .zero)
    }
}
