import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// The face's ONE badge across the heard look's changes (#3046): as a face
/// grows into the heard look its badge's picture fades out and the speaker's
/// seat fades in, in the same cut — read from what the face draws, never a
/// flag (#2952's lesson: "the avatar badge blinks at the end of the
/// annotation's resize animation") — and back as it shrinks. The cut never
/// jumps. Under Reduce Motion, where the size jumps, a plain cross-fade.
struct MapBadgeCrossFadeTests {
    enum Kind: String, CaseIterable, CustomTestStringConvertible {
        case media, text
        var testDescription: String { rawValue }
    }

    /// A frame at 60 Hz.
    static let frame = 1.0 / 60
    /// The most the share or the cut (over its badge's size) may change in one frame.
    static let largestStep = 0.15
    /// A 2.8:1 text tile, its square's side 140 pt (`MapTextTile.side`).
    static let tile = PlacementShape.Tile(aspect: 2.8, side: 140, corner: MapFaceShape.squareCorner)

    /// A known author's face `a` at `tier` on a 402-pt screen, its badge on
    /// the GPU, its post with a sound (`seats`): a 4:5 media or a text post's
    /// bubble with its tile.
    func model(_ kind: Kind, tier: PlacementTier, reduceMotion: Bool = false, seats: Bool = true) -> MapFacesModel {
        var config = PlacementConfig()
        config.topMediaDiameters = PlacementTopThree.mediaDiameters(screenWidth: 402)
        var model = MapFacesModel(placement: config, reduceMotion: reduceMotion)
        model.upsert(id: "a", coordinate: PlacementFixtures.paris.coordinate, priority: .init(rank: .friend),
                     isLocked: false, shape: kind == .media ? .square : .circle)
        model.setPicture(cell: 1, aspect: kind == .media ? .portrait : .square, for: "a", at: 0)
        if kind == .text {
            model.setBubble(true, for: "a")
            _ = model.setTile(Self.tile, for: "a", at: 0)
        }
        model.setBadge(7, for: "a")
        model.setBadged(true, for: "a")
        if seats { model.setSeat("a") }
        model.apply(layout(tier), at: 0)
        model.step(at: 5)
        model.stepMarks(at: 5)
        model.stepMarks(at: 6)
        return model
    }

    func layout(_ tier: PlacementTier) -> PlacementLayout {
        PlacementLayout(entries: [PlacementEntry(id: "a", tier: tier, offset: .zero)], region: .world, considered: 1)
    }

    /// The face's instance as the GPU gets it.
    func face(_ model: MapFacesModel) -> MapFaceInstance? {
        model.instances().first { $0.cell == 1 }
    }

    /// `a` changes from `from` to `to` on its springs, frame by frame: its
    /// badge's share and its cut's diameter (points) each frame.
    func samples(
        _ kind: Kind, from: PlacementTier, to: PlacementTier, reduceMotion: Bool = false
    ) -> [(share: Double, cut: Double)] {
        var model = model(kind, tier: from, reduceMotion: reduceMotion)
        func sample() -> (share: Double, cut: Double) {
            let instance = face(model)
            return (Double(instance?.markShare ?? -1), Double(instance?.mark ?? -1))
        }
        var samples = [sample()]
        var now = 6.0
        model.apply(layout(to), at: now)
        for _ in 0..<90 {
            now += Self.frame
            model.step(at: now)
            model.stepMarks(at: now)
            samples.append(sample())
        }
        return samples
    }

    func largestStep(_ values: [Double]) -> Double {
        zip(values, values.dropFirst()).map { abs($1 - $0) }.max() ?? 0
    }

    /// Growing into the heard look: the badge's picture whole at the second's
    /// size, gone at the heard one — the speaker's seat in its place — and
    /// never a pop, the cut moving from the badge's size to the seat's
    /// without a jump.
    @Test(arguments: Kind.allCases)
    func aFaceGrowingIntoTheHeardLookCrossFadesItsBadgeToTheSpeaker(kind: Kind) {
        let samples = samples(kind, from: .topSecond, to: .topFirst)
        #expect(abs((samples.first?.share ?? 0) - 1) < 0.01, "the badge whole at first: \(samples.map(\.share))")
        #expect((samples.last?.share ?? 1) < 0.01, "the badge still shows on the heard face: \(samples.map(\.share))")
        #expect(largestStep(samples.map(\.share)) <= Self.largestStep, "\(samples.map(\.share))")
        let cuts = samples.map(\.cut)
        #expect(cuts.allSatisfy { $0 > 0 }, "the cut closed on the way: \(cuts)")
        #expect(largestStep(cuts.map { $0 / MapFaceMark.seatCap }) <= Self.largestStep, "the cut jumped: \(cuts)")
        #expect(abs((cuts.last ?? 0) - MapFaceMark.seatCap) < 0.5, "the seat isn't capped: \(cuts)")
    }

    /// Shrinking back out of it: the reverse, as smoothly.
    @Test(arguments: Kind.allCases)
    func aFaceLeavingTheHeardLookCrossFadesBack(kind: Kind) {
        let samples = samples(kind, from: .topFirst, to: .topSecond)
        #expect((samples.first?.share ?? 1) < 0.01 && abs((samples.last?.share ?? 0) - 1) < 0.01,
                "\(samples.map(\.share))")
        #expect(largestStep(samples.map(\.share)) <= Self.largestStep, "\(samples.map(\.share))")
        #expect(largestStep(samples.map { $0.cut / MapFaceMark.seatCap }) <= Self.largestStep)
    }

    /// Under Reduce Motion the face's size jumps: the share fades by time
    /// instead, over `MapFaceMarkEase.fadeDuration` — a plain cross-fade.
    @Test(arguments: Kind.allCases)
    func underReduceMotionItIsAPlainCrossFade(kind: Kind) {
        let samples = samples(kind, from: .topSecond, to: .topFirst, reduceMotion: true).map(\.share)
        #expect(abs((samples.first ?? 0) - 1) < 0.01 && (samples.last ?? 1) < 0.01, "\(samples)")
        #expect(largestStep(samples) <= Self.largestStep, "it popped: \(samples)")
        // About 0.25 s: 15 frames at 60 Hz.
        let fading = samples.filter { $0 > 0.01 && $0 < 0.99 }.count
        #expect(fading >= 10 && fading <= 20, "\(fading) frames: \(samples)")
        let back = self.samples(kind, from: .topFirst, to: .topSecond, reduceMotion: true).map(\.share)
        #expect((back.first ?? 1) < 0.01 && abs((back.last ?? 0) - 1) < 0.01, "\(back)")
        #expect(largestStep(back) <= Self.largestStep, "it popped back: \(back)")
    }

    /// A soundless face has no seat: grown into the heard look, its cut
    /// closes with its badge — no speaker, no cut.
    @Test func aSoundlessHeardFaceHasNoCut() throws {
        let heard = model(.text, tier: .topFirst, seats: false)
        let instance = try #require(face(heard))
        #expect(instance.mark == 0, "a soundless heard face kept a cut: \(instance.mark)")
    }

    /// The seat opens over `MapFaceMarkEase.seatDuration` once the post is
    /// known to sound, the face already at its heard size: no jump.
    @Test func theSeatOpensWithoutAJump() throws {
        var heard = model(.media, tier: .topFirst, seats: false)
        heard.setSeat("a")
        var cuts: [Double] = []
        var now = 6.0
        for _ in 0..<30 {
            now += Self.frame
            heard.stepMarks(at: now)
            cuts.append(Double(try #require(face(heard)).mark))
        }
        #expect(abs((cuts.last ?? 0) - MapFaceMark.seatCap) < 0.5, "\(cuts)")
        #expect(largestStep([0] + cuts.map { $0 / MapFaceMark.seatCap }) <= Self.largestStep, "\(cuts)")
    }
}
