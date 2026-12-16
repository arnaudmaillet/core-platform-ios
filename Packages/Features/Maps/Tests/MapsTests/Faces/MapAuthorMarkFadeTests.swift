import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// The author mark across the heard look's changes (#2952, the owner's
/// device check 2026-12-15: "the avatar badge blinks at the end of the
/// annotation's resize animation"): the mark's opacity follows what its
/// face draws, frame by frame — out as a face grows into the heard look,
/// back as it shrinks out of it — whatever drives the change (the finger,
/// the springs) and whenever the halo's flag moves (the step's release, the
/// drop's landing). Never a frame where it pops.
struct MapAuthorMarkFadeTests {
    enum Kind: String, CaseIterable, CustomTestStringConvertible {
        case media, text
        var testDescription: String { rawValue }
    }

    enum Driver: String, CaseIterable, CustomTestStringConvertible {
        case swipe, springs
        var testDescription: String { rawValue }
    }

    /// A frame at 60 Hz.
    static let frame = 1.0 / 60
    /// The most the mark's opacity may change in one frame.
    static let largestStep = 0.15
    /// A 2.8:1 text tile, its square's side 140 pt (`MapTextTile.side`).
    static let tile = PlacementShape.Tile(aspect: 2.8, side: 140, corner: MapFaceShape.squareCorner)

    /// A friend's face `a` at `tier` on a 402-pt screen, its author's avatar
    /// on the GPU: a 4:5 media or a text post's bubble with its tile.
    func model(_ kind: Kind, tier: PlacementTier) -> MapFacesModel {
        var config = PlacementConfig()
        config.topMediaDiameters = PlacementTopThree.mediaDiameters(screenWidth: 402)
        var model = MapFacesModel(placement: config)
        model.upsert(id: "a", coordinate: PlacementFixtures.paris.coordinate, priority: .init(rank: .friend),
                     isLocked: false, shape: kind == .media ? .square : .circle)
        model.setPicture(cell: 1, aspect: kind == .media ? .portrait : .square, for: "a", at: 0)
        if kind == .text {
            model.setBubble(true, for: "a")
            _ = model.setTile(Self.tile, for: "a", at: 0)
        }
        model.apply(layout(tier), at: 0)
        model.step(at: 5)
        model.setAuthor(7, for: "a")
        return model
    }

    func layout(_ tier: PlacementTier) -> PlacementLayout {
        PlacementLayout(entries: [PlacementEntry(id: "a", tier: tier, offset: .zero)], region: .world, considered: 1)
    }

    /// The mark's opacity over its face's, as the GPU gets it: 0, none.
    func markOpacity(_ model: MapFacesModel) -> Double {
        let instances = model.instances()
        guard let face = instances.first(where: { $0.cell == 1 }), face.alpha > 0,
              let mark = instances.first(where: { $0.cell == 7 }) else { return 0 }
        return Double(mark.alpha / face.alpha)
    }

    /// `a` changes from `from` to `to` as the scene drives it, the halo's
    /// flag moving where the scene moves it; the mark's opacity each frame.
    /// - swipe: the finger morphs it toward its size and shape after the
    ///   step (the scrub's visual layers), the halo staying on the heard face
    ///   till the release; released, the springs go on from what it draws.
    /// - springs: the step at once (a tap, a flick, the rotor), the halo's
    ///   drop landing on the face it heads for a while later.
    func samples(_ kind: Kind, from: PlacementTier, to: PlacementTier, by driver: Driver) throws -> [Double] {
        var model = model(kind, tier: from)
        let heardAtFirst = from == .topFirst
        if heardAtFirst { model.setHalo("a") }
        var samples = [markOpacity(model)]
        var now = 5.0
        if driver == .swipe {
            let record = try #require(model.records["a"])
            let base = record.current.scale * model.largestDiameter
            let final = model.diameter(of: record, at: to)
            let own = MapFaceVisualShape(aspect: record.current.aspect, corner: record.current.corner)
            var after = record
            after.tier = to
            let goal = model.goal(of: after)
            let finalShape = MapFaceVisualShape(aspect: goal.aspect, corner: goal.corner)
            for index in 1...30 {
                let weight = Double(index) / 30
                model.setVisualScale((base + (final - base) * weight) / base, of: "a")
                model.setVisualShape(MapFaceVisualShape.mix(own, finalShape, weight: weight), of: "a")
                samples.append(markOpacity(model))
            }
            now += 0.5
            model.bakeVisual(of: "a", at: now)
        }
        // The step: the halo leaves the face it was on at once; the face it
        // heads for wears it once the drop lands (`MapFacesScene.setHaloFace`).
        if heardAtFirst { model.setHalo(nil) }
        model.apply(layout(to), at: now)
        let landing = now + 0.35
        for _ in 0..<90 {
            now += Self.frame
            model.step(at: now)
            if !heardAtFirst, now >= landing { model.setHalo("a") }
            samples.append(markOpacity(model))
        }
        return samples
    }

    /// The largest change from one frame to the next.
    func largestStep(_ samples: [Double]) -> Double {
        zip(samples, samples.dropFirst()).map { abs($1 - $0) }.max() ?? 0
    }

    /// The recording (#2952): the heard text tile the swipe shrinks back to
    /// its bubble kept no mark till the release, then wore it whole in one
    /// frame. Leaving the heard look, the mark comes back with the shrink:
    /// none at first, whole at the end, never down, never a jump.
    @Test(arguments: Kind.allCases, Driver.allCases)
    func aFaceLeavingTheHeardLookGetsItsMarkBackWithItsShrink(kind: Kind, driver: Driver) throws {
        let samples = try samples(kind, from: .topFirst, to: .topSecond, by: driver)
        #expect((samples.first ?? 1) < 0.01, "heard, it wears none")
        #expect(abs((samples.last ?? 0) - 1) < 0.01, "back to the second's size, whole")
        #expect(largestStep(samples) <= Self.largestStep, "\(samples)")
        #expect(zip(samples, samples.dropFirst()).allSatisfy { $1 >= $0 - 1e-6 }, "never down: \(samples)")
    }

    /// Growing into the heard look, the mark goes with the growth — never
    /// whole till the drop lands and gone in one frame then, never back for a
    /// frame as the swipe hands the face to its springs.
    @Test(arguments: Kind.allCases, Driver.allCases)
    func aFaceGrowingIntoTheHeardLookLosesItsMarkWithItsGrowth(kind: Kind, driver: Driver) throws {
        let samples = try samples(kind, from: .topSecond, to: .topFirst, by: driver)
        #expect(abs((samples.first ?? 0) - 1) < 0.01, "the second of the three wears it whole")
        #expect((samples.last ?? 1) < 0.01, "heard, none")
        #expect(largestStep(samples) <= Self.largestStep, "\(samples)")
        #expect(zip(samples, samples.dropFirst()).allSatisfy { $1 <= $0 + 1e-6 }, "never up: \(samples)")
    }
}
