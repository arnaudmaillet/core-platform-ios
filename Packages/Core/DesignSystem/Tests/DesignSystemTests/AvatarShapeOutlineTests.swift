import Testing
import UIKit
@testable import DesignSystem

/// A picture cut to an avatar's shape, its thin line on the same path
/// (#3151): the map's rounded tile has no corner radius a border could follow.
@MainActor
struct AvatarShapeOutlineTests {
    @Test(arguments: [AvatarShape.roundedTile, .circle])
    func theCutAndTheLineAreOnePath(_ shape: AvatarShape) throws {
        let view = UIView(frame: CGRect(x: 10, y: 10, width: 36, height: 36))
        let outline = AvatarShapeOutline(color: .white, width: 0.7)
        outline.apply(shape, to: view)
        let path = shape.path(in: view.bounds).cgPath
        #expect((view.layer.mask as? CAShapeLayer)?.path == path)
        let line = outline.debugLine
        #expect(line.path == path && line.superlayer === view.layer && line.frame == view.bounds)
        // The mask hides the outer half: the width asked for is what is seen.
        #expect(line.lineWidth == 1.4 && line.fillColor == nil)

        // Applied again at another size: the same line, redrawn.
        view.bounds.size = CGSize(width: 48, height: 48)
        outline.apply(shape, to: view)
        #expect(line.path == shape.path(in: view.bounds).cgPath)
        #expect(view.layer.sublayers?.count == 1, "a second line")

        outline.apply(nil, to: view)
        #expect(view.layer.mask == nil && line.superlayer == nil)
    }
}
