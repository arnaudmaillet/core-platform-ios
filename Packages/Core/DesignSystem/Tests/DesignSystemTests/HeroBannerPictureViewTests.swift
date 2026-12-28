import Testing
import UIKit
@testable import DesignSystem

/// A banner's picture (`HeroBannerPictureView`): it covers its view whatever
/// the page does — pulled down, climbing, held at the screen's top — with one
/// transform, and nothing drawn offscreen.
@MainActor
struct HeroBannerPictureViewTests {
    private static let rest = CGRect(x: 0, y: 0, width: 400, height: 300)

    /// Portrait: the fill is height-limited, the case a new height rescales.
    private func view() -> HeroBannerPictureView {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let view = HeroBannerPictureView(frame: Self.rest)
        view.pictureOutset.top = 80
        view.image = UIGraphicsImageRenderer(size: CGSize(width: 60, height: 90), format: format).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 60, height: 90))
        }
        view.layoutIfNeeded()
        return view
    }

    /// A pull zooms the picture about its foot, just enough to cover the
    /// view's new top; back at rest, nothing is left zoomed.
    @Test func aPullZoomsThePictureOverTheWholeView() {
        let view = view()
        for pull in stride(from: CGFloat(4), through: 200, by: 4) {
            // The view grows upward, as a banner pinned to the viewport's top
            // does under a pull; its foot holds.
            view.frame = CGRect(x: 0, y: -pull, width: 400, height: 300 + pull)
            view.stretch = pull
            view.layoutIfNeeded()
            let cover = view.debugPictureCover
            #expect(cover.minY <= 0.5, "pull \(pull): \(cover)")
            #expect(abs(cover.maxY - view.bounds.height) < 0.5, "pull \(pull): the foot moved, \(cover)")
            #expect(cover.minX <= 0.5 && cover.maxX >= 399.5, "pull \(pull): \(cover)")
        }
        #expect(HeroScrollFrameProbe.Census(of: view.layer).offscreen == 0)
        view.frame = Self.rest
        view.stretch = 0
        view.layoutIfNeeded()
        #expect(view.debugPictureCover == CGRect(x: 0, y: -80, width: 400, height: 380))
    }

    /// A view shortened from its top (a banner held at the screen's top as
    /// the page climbs) shows the same picture at the same place, clipped —
    /// slid down by the parallax alone.
    @Test func aShorterViewClipsThePictureWithoutMovingIt() {
        let view = view()
        for climb in [CGFloat(20), 60, 140] {
            view.frame = CGRect(x: 0, y: climb, width: 400, height: 300 - climb)
            view.stretch = -climb
            view.pictureShift = climb * 0.4
            view.layoutIfNeeded()
            let cover = view.debugPictureCover.offsetBy(dx: 0, dy: climb)
            let expected = CGRect(x: 0, y: -80 + climb * 0.4, width: 400, height: 380)
            #expect(abs(cover.minY - expected.minY) < 0.5 && abs(cover.height - expected.height) < 0.5, "\(climb): \(cover)")
            #expect(cover.minY <= climb, "a bare top at \(climb): \(cover)")
        }
    }
}
