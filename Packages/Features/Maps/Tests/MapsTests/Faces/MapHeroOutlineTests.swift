import Testing
import Transitions
import UIKit
@testable import Maps

/// The map's hero lands on its face's outline (#2949): the card the map's
/// source flies states the face's tile — its exponent at the corner its size
/// draws — and wears the flight's outline whole, its ring along it; a row
/// face's card (#2934's stories) states none and lands on its disc.
@MainActor
struct MapHeroOutlineTests {
    @Test func aFacesCardStatesItsTileAndARowFacesNone() {
        let card = PinCardView(frame: CGRect(x: 0, y: 0, width: 134, height: 168))
        card.setFace(.media)
        #expect(card.zoomRestingOutline == nil, "a row face, a reveal's card: the corner alone")
        let exponent = CGFloat(MapFaceShape.exponent(corner: MapFaceCornerRule.shipped.corner(0.8, side: 134)))
        card.outlineExponent = exponent
        #expect(card.zoomRestingOutline == ZoomRestingOutline(exponent: exponent))
        #expect(exponent > 2.6 && exponent < 3.5)
    }

    /// The whole card takes the outline, and its ring follows it rather
    /// than a circular corner; nil takes both off.
    @Test func theCardWearsTheOutlineAndItsRingFollowsIt() throws {
        let size = CGSize(width: 134, height: 168)
        let card = PinCardView(frame: CGRect(origin: .zero, size: size))
        card.setFace(.media)
        card.wearRing(color: .white, width: 1.5)
        let path = ZoomRestingOutline.path(size: size, radius: 67, exponent: 3.4)
        card.applyZoomOutline(path, size: size)
        let mask = try #require(card.layer.mask as? CAShapeLayer)
        #expect(mask.path == path)
        let stroke = try #require(card.ringView.layer.sublayers?.compactMap { $0 as? CAShapeLayer }.first)
        #expect(stroke.path == path && stroke.lineWidth == 3)
        card.applyZoomOutline(nil, size: .zero)
        #expect(card.layer.mask == nil)
        #expect(card.ringView.layer.sublayers?.contains { $0 is CAShapeLayer } != true)
    }

    /// The face's own outline is what the card states: the exponent of the
    /// corner its size draws, on its short side.
    @Test func theStatedExponentIsTheDrawnFacesOne() {
        let rule = MapFaceCornerRule.shipped
        for side in [48.0, 75, 90, 134] {
            let corner = rule.corner(MapFaceShape.squareCorner, side: side)
            let exponent = MapFaceShape.exponent(corner: corner)
            #expect(side > 48 ? exponent > MapFaceShape.tileExponent : exponent == MapFaceShape.tileExponent)
        }
    }
}
