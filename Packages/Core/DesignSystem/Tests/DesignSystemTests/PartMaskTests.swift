import Testing
import UIKit
@testable import DesignSystem

/// `showPart(_:opacity:)` (#3215): one part of a view fades, the rest does
/// not, and 1 leaves no mask behind.
@MainActor
struct PartMaskTests {
    /// The view's own alpha at `point`, drawn.
    private func alpha(of view: UIView, at point: CGPoint) -> CGFloat {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: view.bounds.size, format: format).image {
            view.layer.render(in: $0.cgContext)
        }
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        let one = CGRect(origin: point, size: CGSize(width: 1, height: 1))
        guard let cut = image.cgImage?.cropping(to: one) else { return -1 }
        context?.draw(cut, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return CGFloat(pixel[3]) / 255
    }

    @Test func onlyThePartFades() {
        let view = UIView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        view.backgroundColor = .red
        for opacity in [CGFloat(0.5), 0] {
            view.showPart(CGRect(x: 0, y: 40, width: 100, height: 20), opacity: opacity)
            #expect(abs(alpha(of: view, at: CGPoint(x: 50, y: 50)) - opacity) < 0.02)
            #expect(alpha(of: view, at: CGPoint(x: 50, y: 20)) > 0.98)
            #expect(alpha(of: view, at: CGPoint(x: 50, y: 80)) > 0.98)
        }
        view.showPart(.zero, opacity: 1)
        #expect(view.layer.mask == nil && alpha(of: view, at: CGPoint(x: 50, y: 50)) > 0.98)
    }

    /// A mask the view already wears is not the one given back.
    @Test func givenBackItLeavesAnotherMaskAlone() {
        let view = UIView(frame: CGRect(x: 0, y: 0, width: 10, height: 10)), own = CALayer()
        view.layer.mask = own
        view.showPart(.zero, opacity: 1)
        #expect(view.layer.mask === own)
    }
}
