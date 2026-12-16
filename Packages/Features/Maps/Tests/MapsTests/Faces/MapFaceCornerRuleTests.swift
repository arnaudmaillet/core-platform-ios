import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// A media face's corner grows slower than its size (#2949): the classic
/// face unchanged, a bigger face a little less round — the tile's curve, never
/// a straight run — continuously with every resize, and everything that
/// reads the outline (the instances, the slots, the placement) at that size.
struct MapFaceCornerRuleTests {
    let rule = MapFaceCornerRule.shipped
    let tile = MapFaceShape.squareCorner

    @Test func theClassicFaceAndEverySmallerOneKeepTheTile() {
        for side in [8.0, 24, 32, 48] {
            #expect(rule.corner(tile, side: side) == tile, "\(side)")
        }
        #expect(abs(rule.cornerPoints(tile, shortHalf: 24) - 19.2) < 0.05, "19.2 pt on the 48 pt face, as today")
        #expect(MapFaceShape.exponent(corner: rule.corner(tile, side: 48)) == MapFaceShape.tileExponent)
    }

    /// The heard preview's 134 pt short side: ~36 pt (0.27 of its side), not
    /// the proportional 54 — about what the owner tuned for #2811 (37 pt).
    @Test func theHeardPreviewWearsAboutThirtySixPoints() {
        let corner = rule.cornerPoints(tile, shortHalf: 67)
        #expect(abs(corner - 35.5) < 1, "\(corner)")
        #expect(corner < 67 * tile - 15)
        let exponent = MapFaceShape.exponent(corner: rule.corner(tile, side: 134))
        #expect(exponent > MapFaceShape.tileExponent && exponent < 3.5, "the tile's curve, tighter: \(exponent)")
    }

    @Test func theCornerGrowsWithTheSideButSlowerThanIt() {
        var lastPoints = 0.0
        var lastShare = 1.0
        for side in stride(from: 40.0, through: 240, by: 2) {
            let points = rule.cornerPoints(tile, shortHalf: side / 2)
            let share = points / side
            #expect(points > lastPoints, "the corner grows: \(side)")
            #expect(share <= lastShare + 1e-12, "its share shrinks: \(side)")
            lastPoints = points
            lastShare = share
        }
        #expect(rule.corner(tile, side: 10_000) == MapFaceShape.squarestCorner, "never past n = 3.5")
    }

    @Test func itIsContinuousEverywhere() {
        for side in [47.9, 48.0, 48.1, 90, 134, 181, 182] {
            let here = rule.cornerPoints(tile, shortHalf: side / 2)
            let next = rule.cornerPoints(tile, shortHalf: (side + 0.01) / 2)
            #expect(abs(next - here) < 0.01, "\(side)")
        }
        // Between the tile and the circle (a face turning into a dot) too:
        // the circle stays the circle at every size.
        #expect(rule.corner(1, side: 134) == 1)
        let half = rule.corner(0.9, side: 134)
        #expect(half > rule.corner(tile, side: 134) && half < 1)
    }

    @Test func kOfOneIsTheProportionalShape() {
        let proportional = MapFaceCornerRule.proportional
        for side in [48.0, 90, 134, 300] {
            #expect(proportional.corner(tile, side: side) == tile)
        }
        let rounder = MapFaceCornerRule(growth: 0.8).corner(tile, side: 134)
        let tighter = MapFaceCornerRule(growth: 0.5).corner(tile, side: 134)
        #expect(tighter < rule.corner(tile, side: 134) && rule.corner(tile, side: 134) < rounder)
    }

    // MARK: - On the faces

    func model(diameters: [Double]? = PlacementTopThree.mediaDiameters(screenWidth: 402)) -> MapFacesModel {
        var config = PlacementConfig.map
        config.topMediaDiameters = diameters
        var model = MapFacesModel(placement: config)
        model.upsert(id: "a", coordinate: PlacementFixtures.paris.coordinate, priority: .init(rank: .rest),
                     isLocked: false, shape: .square)
        model.setPicture(cell: 1, aspect: .portrait, for: "a", at: 0)
        model.apply(
            PlacementLayout(entries: [PlacementEntry(id: "a", tier: .topFirst, offset: .zero)], region: .world,
                            considered: 1),
            at: 0
        )
        model.step(at: 5)
        return model
    }

    func slot(_ model: MapFacesModel) throws -> MapFaceSlot {
        try #require(model.slot(of: "a") { _ in MapFacePlaced(point: CGPoint(x: 200, y: 400), scale: 1) })
    }

    /// The shaders, the author mark and the halo read the corner the slot
    /// reads: one corner for the face, drawn and hit.
    @Test func theInstanceAndTheSlotCarryTheSameSizedCorner() throws {
        let model = model()
        let slot = try slot(model)
        let short = min(slot.halves.width, slot.halves.height)
        #expect(abs(short - 67) < 0.01)
        #expect(abs(slot.corner - 35.5) < 1, "\(slot.corner)")
        let instance = try #require(model.layeredInstances().instances.first)
        let flagged = Double(MapFaceInstance.Flags.corner(of: instance.flags))
        #expect(abs(flagged - slot.corner / short) < 1e-4)
        #expect(MapHaloShape(slot).corner == min(max(slot.corner / short, 0), 1), "the halo stays concentric")
    }

    /// A scrub grows the face (#2931): its corner follows the drawn size,
    /// a little at a time — never a jump at the end of the resize.
    @Test func aScrubbedFaceTakesItsCornerWithItsSize() throws {
        var model = model()
        var last = try slot(model)
        for step in 1...40 {
            model.setVisualScale(1 - Double(step) * 0.015, of: "a")
            let now = try slot(model)
            #expect(now.corner < last.corner, "it shrinks with the face")
            #expect(last.corner - now.corner < 1, "in small steps: \(last.corner) → \(now.corner)")
            last = now
        }
    }

    /// The hit area is the drawn tile's: a point in the corner the old,
    /// rounder box left out is the face's now.
    @Test func theHitAreaFollowsTheCorner() throws {
        let slot = try slot(model())
        let half = slot.halves
        let corner = CGPoint(x: slot.centre.x + half.width - 13, y: slot.centre.y + half.height - 13)
        #expect(slot.contains(corner))
        let rounder = MapFaceSlot(
            id: "a", centre: slot.centre, radius: slot.radius, isDot: false, tier: slot.tier,
            corner: min(half.width, half.height) * tile, aspect: slot.aspect
        )
        #expect(!rounder.contains(corner), "the proportional corner left it out")
    }

    /// The placement reserves the box at the corner its size draws.
    @Test func thePlacementBoxTakesTheSameCorner() throws {
        var config = PlacementConfig.map
        config.topMediaDiameters = PlacementTopThree.mediaDiameters(screenWidth: 402)
        let outline = PlacementLens.outline(
            tier: .topFirst, diameter: nil, shape: MapFaceShape.square.outline(aspect: .portrait), config: config,
            scale: 1
        )
        let slot = try slot(model())
        #expect(abs(outline.corner - slot.corner) < 1e-6)
        let large = PlacementLens.outline(
            tier: .large, diameter: nil, shape: MapFaceShape.square.outline, config: config, scale: 1
        )
        #expect(abs(large.corner - 19.2) < 0.05, "the classic face's box unchanged")
    }
}
