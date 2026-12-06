import DesignSystem
import Metal
import Testing
import UIKit
@testable import Maps

/// The map's face badges wear the shared mark cut into an avatar (#2756):
/// the shader carries `AvatarMarkCut`'s numbers and twins, compiles, and the
/// old corner badge is gone.
@MainActor
struct MapFaceMarkTests {
    /// The faces' Metal source compiles with the mark in it — it compiles at
    /// run time only, so a typo would otherwise first show as a blank map.
    @Test func theShaderCompiles() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let library = try device.makeLibrary(source: MapFacesShaders.source, options: nil)
        #expect(library.makeFunction(name: MapFacesShaders.vertexName) != nil)
        #expect(library.makeFunction(name: MapFacesShaders.fragmentName) != nil)
    }

    /// The badge sits in the mark at the bottom centre: the corner badge's
    /// constants and its white ring are gone, the mark's numbers are in.
    @Test func theCornerBadgeIsGone() {
        let source = MapFacesShaders.source
        #expect(!source.contains("kBadgeCentre") && !source.contains("kBadgeRadius"))
        #expect(source.contains("\(AvatarMarkCut.unit.markCentreY)"))
        #expect(source.contains("markCut(") && source.contains("markTip("))
    }

    /// The face's outline the contract walks is the shader's own, on a
    /// circle and on the tile and every corner between.
    @Test func theOutlinesAgree() {
        for corner in [1.0, 0.9, MapFaceShape.squareCorner] {
            let exponent = MapFaceShape.exponent(corner: corner)
            for (x, y) in [(0.3, 0.9), (-0.7, 0.7), (0.0, 1.0), (0.95, -0.2), (0.1, 0.1)] {
                let map = MapFaceShape.outlineDistance(x: x, y: y, corner: corner)
                let contract = AvatarMarkCut.faceOutline(x: x, y: y, exponent: exponent)
                #expect(abs(map - contract) < 1e-9, "corner \(corner) at (\(x), \(y)): \(map) vs \(contract)")
            }
        }
    }

    /// A tile face's mark sits on its bottom edge and its tips round off
    /// against the tile: the arc's centre lies inside both the tile and the
    /// space beside the mark.
    @Test func aTileFacesTipsRoundOffAgainstTheTile() {
        let exponent = MapFaceShape.exponent(corner: MapFaceShape.squareCorner)
        let tip = AvatarMarkCut.tip(exponent: exponent, radius: AvatarMarkCut.unit.tip)
        let outline = AvatarMarkCut.faceOutline(x: tip.centreX, y: tip.centreY, exponent: exponent)
        #expect(abs(outline + tip.radius) < 0.02, "the arc does not touch the tile: \(outline)")
        let beside = AvatarMarkCut.markDistance(x: tip.centreX, y: tip.centreY) - AvatarMarkCut.unit.gap
        #expect(abs(beside - tip.radius) < 0.01, "the arc does not touch the cut: \(beside)")
        #expect(AvatarMarkCut.markDistance(x: 0, y: 1) < 1e-9, "the mark is off the tile's bottom")
    }

    /// The atlas's badge cells are drawn on the mark's ground.
    @Test func theBadgeCellIsTheMarksGround() throws {
        let picture = try #require(MapFaceBadge.voice.picture(side: 64))
        let data = try #require(picture.dataProvider?.data as Data?)
        let bytesPerPixel = picture.bitsPerPixel / 8
        // A corner of the cell, clear of the glyph.
        let red = Double(data[0]) / 255, green = Double(data[1]) / 255, blue = Double(data[2]) / 255
        #expect(bytesPerPixel >= 3)
        #expect(abs(red - MapFaceBadge.ground.red) < 0.02 && abs(green - MapFaceBadge.ground.green) < 0.02
                && abs(blue - MapFaceBadge.ground.blue) < 0.02, "the cell is not #48484A: \(red) \(green) \(blue)")
    }
}
