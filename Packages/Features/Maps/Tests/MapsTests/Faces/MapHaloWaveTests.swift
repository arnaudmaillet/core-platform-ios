import CoreGraphics
import Testing
@testable import Maps

/// The halo's wave follows the face's shape (#2952, the owner's device check
/// 2026-12-15: round a wide, low text tile the wave stood too high and too
/// narrow). On a wide face the landed drop's head stretches along the long
/// side and melts by the short side: a lower wave, spread along; a square,
/// a circle and a vertical face keep today's.
struct MapHaloWaveTests {
    static let screen = CGSize(width: 400, height: 800)
    static let centre = CGPoint(x: 200, y: 400)

    /// A face of `aspect` and `radius` at the screen's middle.
    static func slot(aspect: Double, radius: Double = 72) -> MapFaceSlot {
        MapFaceSlot(
            id: "t", centre: centre, radius: radius, isDot: false, tier: .topFirst,
            corner: radius * MapFaceAspect.shortShare(of: aspect) * MapFaceShape.squareCorner, aspect: aspect
        )
    }

    /// The wave as it stood before: a disc head, melted by the whole radius.
    static func todays(_ shape: MapHaloShape) -> MapHaloHandoffUniforms {
        var uniforms = MapHaloHandoffUniforms.resting(on: shape, level: 1, brightness: 1, viewSize: screen)
        uniforms.wave.x = 1
        uniforms.head.w = Float(MapHaloHandoff.melt * shape.outlineRadius)
        return uniforms
    }

    @Test func aSquareACircleAndAVerticalFaceKeepTodaysWave() {
        for aspect in [1.0, 0.8] {
            let shape = MapHaloShape(Self.slot(aspect: aspect))
            #expect(shape.waveStretch == 1 && shape.meltRadius == shape.outlineRadius)
            let rest = MapHaloHandoffUniforms.resting(on: shape, level: 1, brightness: 1, viewSize: Self.screen)
            #expect(rest == Self.todays(shape), "aspect \(aspect)")
        }
    }

    /// A text tile ~2.8:1: the head the ellipse it holds, the melt its short
    /// side's — a third lower, as wide as the tile.
    @Test func aWideTileStretchesTheHeadAndMeltsByItsShortSide() {
        let shape = MapHaloShape(Self.slot(aspect: 2.8))
        #expect(shape.waveStretch == 2.8)
        #expect(abs(shape.meltRadius - 72 / 2.8.squareRoot()) < 1e-9)
        let rest = MapHaloHandoffUniforms.resting(on: shape, level: 1, brightness: 1, viewSize: Self.screen)
        #expect(rest.wave.x == 2.8)
        #expect(abs(Double(rest.head.w) - MapHaloHandoff.melt * 72 / 2.8.squareRoot()) < 1e-3)
        #expect(Double(rest.head.w) < Double(Self.todays(shape).head.w) * 0.65, "a lower wave")
        // A landscape media (5:4) changes only a little.
        let landscape = MapHaloShape(Self.slot(aspect: 1.25))
        #expect(landscape.waveStretch == 1.25 && landscape.meltRadius > 0.89 * landscape.outlineRadius)
    }

    /// The drop lands on exactly the resting halo: its stretch and melt
    /// converge on the tile's, from a disc in flight.
    @Test func theDropLandsOnTheTilesWave() throws {
        let tile = Self.slot(aspect: 2.8)
        let from = MapFaceSlot(id: "a", centre: CGPoint(x: 100, y: 200), radius: 30, isDot: false, tier: .topFirst)
        var handoff = try #require(MapHaloHandoff.begin(
            from: ("a", from), to: ("t", tile), level: 0, reduceMotion: false, viewSize: Self.screen, now: 10
        ))
        var stretches: [Float] = []
        var last: MapHaloHandoffUniforms?
        var now = 10.0
        while now < 13 {
            now += 1.0 / 120
            let outcome = handoff.step(at: now, leavingSlot: from, targetSlot: tile, viewSize: Self.screen)
            guard case .draw(let uniforms) = outcome else { break }
            stretches.append(uniforms.wave.x)
            last = uniforms
        }
        let rest = MapHaloHandoffUniforms.resting(on: MapHaloShape(tile), level: 0, brightness: 1, viewSize: Self.screen)
        let landing = try #require(last)
        #expect(abs(landing.wave.x - rest.wave.x) < 0.05 && abs(landing.head.w - rest.head.w) < 0.1)
        #expect(stretches.first.map { abs($0 - 1) < 0.01 } == true, "a disc as it leaves a round face")
    }

    /// On the GPU: over the middle of the tile's long side the glow is lower
    /// than today's, and along the side it is spread more evenly.
    @Test func theWaveOverAWideTileIsLowerAndSpreadAlong() throws {
        guard let gpu = HaloGPU() else { return }
        let slot = Self.slot(aspect: 2.8)
        let shape = MapHaloShape(slot)
        let halves = MapFaceAspect.halves(radius: slot.radius, ratio: 2.8)
        let centreX = Double(Self.centre.x), centreY = Double(Self.centre.y)
        let above = Float(centreY - halves.height - 7)
        let points: [SIMD2<Float>] = [
            SIMD2(Float(centreX), above), SIMD2(Float(centreX + halves.width * 0.7), above)
        ]
        let now = MapHaloHandoffUniforms.resting(on: shape, level: 1, brightness: 1, viewSize: Self.screen)
        let new = try gpu.colours(now, at: points).map(\.w)
        let old = try gpu.colours(Self.todays(shape), at: points).map(\.w)
        print("MAPHALO wave: today middle \(old[0]) side \(old[1]); now middle \(new[0]) side \(new[1])")
        #expect(new[0] < old[0], "lower over the middle")
        #expect(new[1] / max(new[0], 1e-4) > old[1] / max(old[0], 1e-4), "spread along the side")
    }
}
