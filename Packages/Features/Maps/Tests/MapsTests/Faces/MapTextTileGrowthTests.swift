import CoreGraphics
import Metal
import Testing
@testable import Maps

// The heard text tile grows with no jump (#2952, the owner's device check
// 2026-12-15): the bubble grew as an empty card held at 2:1 and, at the end
// of its springs, jumped to its ~3:1 tile with its words in one frame. Its
// size is the tile's from the growth's first frame, its words come in on the
// way, nothing changes size at its end — and the same way back.

struct MapTextTileGrowthTests {
    /// 120 frames a second, as the device draws.
    static let frame = 1.0 / 120

    /// A long post's tile on a 402 pt screen: 241 × 85.6, ~2.8:1.
    static func tile() throws -> MapTextTile {
        let words = Array(repeating: "lorem ipsum dolor", count: 8).joined(separator: " ")
        return try #require(MapTextTile.of(words, screenWidth: 402, measure: FixedTileType()))
    }

    /// A bubble that carries `tile`, standing at `tier` and settled there.
    static func model(_ tile: MapTextTile, tier: PlacementTier) -> MapFacesModel {
        var model = MapFacesModel(placement: .map)
        model.upsert(
            id: "t", coordinate: .init(latitude: 48.85, longitude: 2.35), priority: .init(rank: .rest, score: 1),
            isLocked: false, shape: .circle
        )
        model.setPicture(cell: 1, for: "t", at: 0)
        model.setTile(tile.placement, for: "t", at: 0)
        model.apply(layout(tier), at: 0)
        model.step(at: 5)
        return model
    }

    static func layout(_ tier: PlacementTier) -> PlacementLayout {
        PlacementLayout(entries: [PlacementEntry(id: "t", tier: tier, offset: .zero)],
                        region: MapRect(x: 0, y: 0, width: 1, height: 1), considered: 1)
    }

    /// What the face draws, in points: its width and height.
    static func size(_ model: MapFacesModel) throws -> (width: Double, height: Double, aspect: Double) {
        let now = try #require(model.records["t"]?.drawn)
        let side = now.scale * model.largestDiameter
        return (side * now.aspect.squareRoot(), side / now.aspect.squareRoot(), now.aspect)
    }

    /// The frames from `start` until the springs rest: what the face draws
    /// at each.
    static func frames(
        _ model: inout MapFacesModel, from start: Double
    ) throws -> [(width: Double, height: Double, aspect: Double)] {
        var drawn: [(width: Double, height: Double, aspect: Double)] = []
        for index in 1...240 {
            model.step(at: start + Double(index) * frame)
            drawn.append(try size(model))
        }
        return drawn
    }

    /// The growth: from the bubble to the tile's own frame, every frame a
    /// small step — no hold at 2:1, no last-frame jump to the tile.
    @Test func theBubbleGrowsIntoItsTileWithNoJumpAtTheEnd() throws {
        let tile = try Self.tile()
        #expect(tile.ratio > 2.5, "wider than the 2:1 the springs were held at")
        var model = Self.model(tile, tier: .large)
        model.apply(Self.layout(.topFirst), at: 5)
        let frames = try Self.frames(&model, from: 5)
        var previous = try #require(frames.first)
        for (index, now) in frames.enumerated().dropFirst() {
            #expect(abs(now.aspect - previous.aspect) < 0.2, "frame \(index): \(previous.aspect) → \(now.aspect)")
            #expect(abs(now.width - previous.width) < 15 && abs(now.height - previous.height) < 15,
                    "frame \(index): \(previous) → \(now)")
            previous = now
        }
        let last = try #require(frames.last)
        #expect(abs(last.width - tile.width) < 0.5 && abs(last.height - tile.height) < 0.5, "\(last)")
        // The words come in on the way, past 60 % of the growth: some
        // frames show part of them before the springs rest.
        let shares = frames.map {
            MapTextTileFade.text(growth: MapTextTileFade.growth(aspect: $0.aspect, ratio: tile.ratio))
        }
        #expect(shares.contains { $0 > 0.25 && $0 < 0.95 }, "the words fade in as it grows, never all in one frame")
        #expect(abs((shares.last ?? 0) - 1) < 0.01)
    }

    /// The way back: the tile shrinks to its bubble from its own frame,
    /// never cut to 2:1 in its first frame, its words out first.
    @Test func theTileShrinksBackToItsBubbleWithNoJump() throws {
        let tile = try Self.tile()
        var model = Self.model(tile, tier: .topFirst)
        let rest = try Self.size(model)
        #expect(abs(rest.width - tile.width) < 0.5 && abs(rest.height - tile.height) < 0.5)
        model.apply(Self.layout(.large), at: 5)
        let frames = try Self.frames(&model, from: 5)
        var previous = rest
        for (index, now) in frames.enumerated() {
            #expect(abs(now.aspect - previous.aspect) < 0.2, "frame \(index): \(previous.aspect) → \(now.aspect)")
            #expect(abs(now.width - previous.width) < 15, "frame \(index): \(previous) → \(now)")
            previous = now
        }
        #expect(abs((frames.last?.aspect ?? 0) - 1) < 0.005)
    }

    /// The scrub's morph committed (#2931): the springs go on from what the
    /// face draws — a tile at 2.5:1 stays 2.5:1, never cut to 2:1.
    @Test func aCommittedScrubGoesOnFromTheShapeItDrew() throws {
        let tile = try Self.tile()
        var model = Self.model(tile, tier: .large)
        model.setVisualShape(MapFaceVisualShape(aspect: 2.5, corner: 0.5), of: "t")
        let drawn = try Self.size(model)
        model.bakeVisual(of: "t", at: 5)
        let baked = try Self.size(model)
        model.apply(Self.layout(.topFirst), at: 5)
        #expect(abs(baked.aspect - drawn.aspect) < 1e-6, "\(drawn.aspect) → \(baked.aspect)")
        let frames = try Self.frames(&model, from: 5)
        var previous = baked
        for (index, now) in frames.enumerated() {
            #expect(abs(now.aspect - previous.aspect) < 0.2, "frame \(index): \(previous.aspect) → \(now.aspect)")
            previous = now
        }
        #expect(abs(previous.aspect - tile.ratio) < 0.005)
    }

    /// An aspect never swings past either end of its way (#2785's guard,
    /// kept), whatever the way: to a 3.2:1 tile and back to a 4:5 face.
    @Test func anAspectNeverSwingsPastEitherEndOfItsWay() {
        var motion = MapFaceMotion(offset: .zero, scale: 1, opacity: 1, dot: 0, aspect: 1, config: .default)
        motion.retarget(MapFaceMotion.Sample(dx: 0, dy: 0, scale: 1, opacity: 1, dot: 0, aspect: 3.2), at: 0)
        var previous = 1.0
        for index in 1...240 {
            let aspect = motion.sample(at: Double(index) * Self.frame).aspect
            #expect(aspect >= 1 && aspect <= 3.2, "frame \(index): \(aspect)")
            // Its spring's last ripple under the target, never a way back.
            #expect(aspect >= previous - 0.01, "frame \(index): \(previous) → \(aspect)")
            previous = aspect
        }
        #expect(abs(previous - 3.2) < 0.005)
        motion.retarget(MapFaceMotion.Sample(dx: 0, dy: 0, scale: 1, opacity: 1, dot: 0, aspect: 0.8), at: 2)
        for index in 1...240 {
            let aspect = motion.sample(at: 2 + Double(index) * Self.frame).aspect
            #expect(aspect >= 0.8 && aspect <= 3.2, "frame \(index): \(aspect)")
        }
    }
}

/// The words' picture is there when the growth starts (#2952): the scene
/// draws the next heard tile's ahead, beside the one shown, and a picture
/// handed over is used in the very frame — the render binds it before it
/// draws.
struct MapTextTileTextureTests {
    static func pixels(_ key: String, side: Int = 4) -> MapTextTilePixels {
        MapTextTilePixels(key: key, width: side, height: side, bytes: Data(repeating: 255, count: side * side * 4))
    }

    @Test func aPictureHandedOverIsUsableInTheSameFrame() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let texture = MapTextTileTexture()
        texture.store(Self.pixels("a"))
        #expect(texture.holds("a"))
        #expect(texture.bind("a", device: device) != nil, "bound in the frame it was handed over")
        #expect(texture.isReady("a"))
    }

    @Test func theNextTilesPictureIsDrawnAheadBesideTheShownOne() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let texture = MapTextTileTexture()
        texture.store(Self.pixels("shown"))
        #expect(texture.bind("shown", device: device) != nil)
        // The next heard tile's picture, drawn ahead (a scrub aims at it):
        // the shown tile keeps its words meanwhile.
        texture.store(Self.pixels("next", side: 8))
        #expect(texture.bind("shown", device: device) != nil, "the shown tile keeps its words")
        #expect(texture.holds("next"))
        #expect(texture.bind("next", device: device)?.width == 8, "and the next one's are ready when it grows")
        #expect(texture.bind("shown", device: device) != nil)
    }
}
