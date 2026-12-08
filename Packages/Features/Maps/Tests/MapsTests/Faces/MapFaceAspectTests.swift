import CoreGraphics
import DesignSystem
import Metal
import Testing
@testable import Maps

// The top three at their media's shape (#2785): 4:5 for a vertical media,
// 5:4 for a horizontal one, square otherwise, at the area of their rank's
// square — the rule, the outline, the model's springs, the placement, the
// halo and the pictures.

/// The shape table and the equal area.
struct MapFaceAspectRuleTests {
    @Test func aVerticalMediaIsFourByFiveAHorizontalOneFiveByFourAndTheRestSquare() {
        #expect(MapFaceAspect.of(width: 1_080, height: 1_920) == .portrait)
        #expect(MapFaceAspect.of(width: 1_920, height: 1_080) == .landscape)
        #expect(MapFaceAspect.of(width: 1_000, height: 1_000) == .square)
        #expect(MapFaceAspect.portrait.ratio == 0.8 && MapFaceAspect.landscape.ratio == 1.25)
        // The edges, 0.9 and 1.1, are near square; just past them is not.
        #expect(MapFaceAspect.of(width: 900, height: 1_000) == .square)
        #expect(MapFaceAspect.of(width: 1_100, height: 1_000) == .square)
        #expect(MapFaceAspect.of(width: 899, height: 1_000) == .portrait)
        #expect(MapFaceAspect.of(width: 1_101, height: 1_000) == .landscape)
        // No size, and a text post (no picture), are square.
        #expect(MapFaceAspect.of(width: 0, height: 10) == .square)
        #expect(MapFaceAspect.of(nil) == .square)
    }

    @Test func eachRanksRectangleHasItsSquaresArea() {
        for side in PlacementTopThree.diameters {
            for aspect in MapFaceAspect.allCases {
                let halves = aspect.halves(radius: side / 2)
                let area = halves.width * 2 * halves.height * 2
                #expect(abs(area - side * side) / (side * side) < 0.01, "\(side) \(aspect)")
                #expect(abs(halves.width / halves.height - aspect.ratio) < 1e-9)
            }
        }
        // Rank 1: about 79 × 98 pt upright, 98 × 79 pt lying.
        let first = MapFaceAspect.portrait.halves(radius: 44)
        #expect(abs(first.width * 2 - 78.7) < 0.1 && abs(first.height * 2 - 98.4) < 0.1)
    }

    @Test func aPictureFillsItsFaceCroppedOnItsLongSide() {
        #expect(MapFaceAspect.fill(face: 1, content: 1) == SIMD2(1, 1))
        // A square face showing a 4:5 cell: its centre square.
        #expect(MapFaceAspect.fill(face: 1, content: 0.8) == SIMD2(1, 0.8))
        #expect(MapFaceAspect.fill(face: 0.8, content: 0.8) == SIMD2(1, 1))
        #expect(MapFaceAspect.fill(face: 1, content: 1.25) == SIMD2(0.8, 1))
        // The heard clip, 9:16, in a 4:5 face.
        let live = MapFaceAspect.fill(face: 0.8, content: 0.5625)
        #expect(live.x == 1 && abs(live.y - 0.5625 / 0.8) < 1e-12)
        #expect(MapFacesLive.aspect(width: 1_080, height: 1_920) == 0.5625)
        #expect(MapFacesLive.aspect(width: 0, height: 10) == 1)
    }
}

/// The rounded rectangle: the tile of its short side, run straight along its
/// long one — the Swift twin, the contract and the shader agree, and it has
/// no point.
struct MapFaceRectangleOutlineTests {
    static let halves = [(1.0, 1.0), (0.8944, 1.118), (1.118, 0.8944)]
    static let points = [(0.3, 0.9), (-0.7, 0.7), (0.0, 1.1), (0.95, -0.2), (0.1, 0.1), (0.6, -1.0), (1.2, 0.0)]

    @Test func theMapsOutlineIsTheContracts() {
        for corner in [1.0, 0.9, MapFaceShape.squareCorner] {
            let exponent = MapFaceShape.exponent(corner: corner)
            for (width, height) in Self.halves {
                for (x, y) in Self.points {
                    let map = MapFaceShape.outlineDistance(
                        x: x, y: y, corner: corner, halfWidth: width, halfHeight: height
                    )
                    let contract = AvatarMarkCut.faceOutline(
                        x: x, y: y, exponent: exponent, halfWidth: width, halfHeight: height
                    )
                    #expect(abs(map - contract) < 1e-9, "\(width)×\(height) at (\(x), \(y))")
                }
            }
        }
    }

    /// Along its straight sides the distance is plain: a portrait face's
    /// side is `halfWidth` out, all the way between its corners.
    @Test func aRectanglesLongSidesAreStraight() {
        let corner = MapFaceShape.squareCorner
        for y in stride(from: -0.2, through: 0.2, by: 0.05) {
            let distance = MapFaceShape.outlineDistance(x: 1, y: y, corner: corner, halfWidth: 0.8944, halfHeight: 1.118)
            #expect(abs(distance - (1 - 0.8944)) < 1e-9)
        }
        #expect(MapFaceShape.outlineDistance(x: 0, y: 1.118, corner: corner, halfWidth: 0.8944, halfHeight: 1.118)
            .magnitude < 1e-9, "the bottom edge is off")
    }

    /// No point anywhere (#2756's rule): walking the outline, its normal
    /// turns smoothly — never more than a few degrees between neighbours,
    /// where a corner would turn by up to 90°. In radii, so at any size.
    @Test func theRectangleHasNoPoint() {
        let corner = MapFaceShape.squareCorner
        for (width, height) in Self.halves {
            var previous: Double?
            var worst = 0.0
            let steps = 720
            for step in 0...steps {
                let angle = Double(step) / Double(steps) * 2 * .pi
                // March out along the ray to the outline, then read its normal.
                var low = 0.0, high = 2.0
                for _ in 0..<50 {
                    let middle = (low + high) / 2
                    let inside = MapFaceShape.outlineDistance(
                        x: cos(angle) * middle, y: sin(angle) * middle, corner: corner,
                        halfWidth: width, halfHeight: height
                    ) < 0
                    if inside { low = middle } else { high = middle }
                }
                let x = cos(angle) * low, y = sin(angle) * low, h = 1e-5
                func d(_ px: Double, _ py: Double) -> Double {
                    MapFaceShape.outlineDistance(x: px, y: py, corner: corner, halfWidth: width, halfHeight: height)
                }
                let normal = atan2(d(x, y + h) - d(x, y - h), d(x + h, y) - d(x - h, y))
                if let previous {
                    var turn = abs(normal - previous)
                    if turn > .pi { turn = 2 * .pi - turn }
                    worst = max(worst, turn)
                }
                previous = normal
            }
            #expect(worst < 3 * .pi / 180, "\(width)×\(height): the normal jumps \(worst * 180 / .pi)°")
        }
    }

    /// The mark sits on a rectangle's bottom edge, and its tips round off
    /// against the rectangle and the cut, as on the tile.
    @Test func aRectanglesMarkRestsOnItsBottomAndItsTipsTouchBoth() {
        let exponent = MapFaceShape.exponent(corner: MapFaceShape.squareCorner)
        for (width, height) in Self.halves {
            #expect(AvatarMarkCut.markDistance(x: 0, y: height, halfHeight: height).magnitude < 1e-9)
            let tip = AvatarMarkCut.tip(
                exponent: exponent, radius: AvatarMarkCut.unit.tip, halfWidth: width, halfHeight: height
            )
            let outline = AvatarMarkCut.faceOutline(
                x: tip.centreX, y: tip.centreY, exponent: exponent, halfWidth: width, halfHeight: height
            )
            #expect(abs(outline + tip.radius) < 0.02, "\(width)×\(height): the arc misses the outline (\(outline))")
            let beside = AvatarMarkCut.markDistance(x: tip.centreX, y: tip.centreY, halfHeight: height)
                - AvatarMarkCut.unit.gap
            #expect(abs(beside - tip.radius) < 0.01, "\(width)×\(height): the arc misses the cut (\(beside))")
        }
    }

    /// The shader's `outlineBox`, `faceHalf` and `fillScale`, run on the GPU,
    /// agree with their Swift twins.
    @Test func theShaderAgreesWithItsSwiftTwin() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return }
        let kernel = """

        kernel void aspectTwin(device const float4 *input [[buffer(0)]], device float4 *output [[buffer(1)]],
                               uint id [[thread_position_in_grid]]) {
            float4 v = input[id];
            float2 fill = fillScale(v.w, 1.0 / v.w);
            output[id] = float4(outlineBox(v.xy, v.z, faceHalf(v.w)), fill, 0.0);
        }
        """
        let library = try device.makeLibrary(source: MapFacesShaders.source + kernel, options: nil)
        let function = try #require(library.makeFunction(name: "aspectTwin"))
        let pipeline = try device.makeComputePipelineState(function: function)
        var inputs: [SIMD4<Float>] = []
        for corner in [1.0, MapFaceShape.squareCorner] {
            for aspect in [1.0, 0.8, 1.25] {
                for (x, y) in Self.points { inputs.append(SIMD4(Float(x), Float(y), Float(corner), Float(aspect))) }
            }
        }
        let size = MemoryLayout<SIMD4<Float>>.stride * inputs.count
        let input = try #require(device.makeBuffer(bytes: inputs, length: size))
        let output = try #require(device.makeBuffer(length: size))
        let buffer = try #require(queue.makeCommandBuffer())
        let encoder = try #require(buffer.makeComputeCommandEncoder())
        encoder.setComputePipelineState(pipeline)
        encoder.setBuffer(input, offset: 0, index: 0)
        encoder.setBuffer(output, offset: 0, index: 1)
        encoder.dispatchThreads(
            MTLSize(width: inputs.count, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1)
        )
        encoder.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        let results = output.contents().bindMemory(to: SIMD4<Float>.self, capacity: inputs.count)
        for (index, value) in inputs.enumerated() {
            let aspect = Double(value.w)
            let halves = MapFaceAspect.halves(radius: 1, ratio: aspect)
            let swift = MapFaceShape.outlineDistance(
                x: Double(value.x), y: Double(value.y), corner: Double(value.z),
                halfWidth: halves.width, halfHeight: halves.height
            )
            let fill = MapFaceAspect.fill(face: aspect, content: 1 / aspect)
            #expect(abs(Double(results[index].x) - swift) < 1e-3, "\(value): GPU \(results[index].x), Swift \(swift)")
            #expect(abs(Double(results[index].y) - fill.x) < 1e-5 && abs(Double(results[index].z) - fill.y) < 1e-5)
        }
    }
}

/// The model: a top face springs to its picture's shape, never shows square
/// then turns, and every reader takes its rectangle.
struct MapFaceAspectModelTests {
    /// One media face `a` showing a picture of `aspect`, at `tier`.
    func model(aspect: MapFaceAspect = .portrait, tier: PlacementTier = .topFirst) -> MapFacesModel {
        var model = MapFacesModel()
        model.upsert(id: "a", coordinate: PlacementFixtures.paris.coordinate, priority: .init(rank: .rest),
                     isLocked: false, shape: .square)
        model.setPicture(cell: 1, aspect: aspect, for: "a", at: 0)
        model.apply(layout(tier), at: 0)
        return model
    }

    func layout(_ tier: PlacementTier) -> PlacementLayout {
        PlacementLayout(entries: [PlacementEntry(id: "a", tier: tier, offset: .zero)], region: .world, considered: 1)
    }

    func slot(_ model: MapFacesModel) -> MapFaceSlot? {
        model.slot(of: "a") { _ in MapFacePlaced(point: CGPoint(x: 200, y: 400), scale: 1) }
    }

    @Test func aTopFaceTakesItsPicturesShapeAtItsSquaresArea() throws {
        var model = model()
        model.step(at: 5)
        let record = try #require(model.records["a"])
        #expect(abs(record.current.aspect - 0.8) < 1e-9)
        let instance = MapFacesModel.instance(of: record, size: Float(model.largestDiameter))
        #expect(instance.aspect == 0.8 && instance.content == 0.8)
        let placed = try #require(slot(model))
        #expect(abs(placed.frame.width - 78.7) < 0.1 && abs(placed.frame.height - 98.4) < 0.1)
        // Its corner is its short side's tile's.
        #expect(abs(placed.corner - placed.frame.width / 2 * MapFaceShape.squareCorner) < 1e-6)
    }

    @Test func aFaceBelowTheThreeStaysSquareItsPictureStill45() throws {
        var model = model(tier: .large)
        model.step(at: 5)
        let record = try #require(model.records["a"])
        #expect(record.current.aspect == 1)
        let instance = MapFacesModel.instance(of: record, size: Float(model.largestDiameter))
        #expect(instance.aspect == 1 && instance.content == 0.8, "the cell's shape is the picture's")
        let frame = try #require(slot(model)?.frame)
        #expect(abs(frame.width - frame.height) < 1e-9)
    }

    /// A circle (a text post's face) and a near-square picture stay square
    /// among the three.
    @Test func aTextPostOrANearSquarePictureStaysSquareAmongTheThree() throws {
        var square = model(aspect: .square)
        square.step(at: 5)
        #expect(square.records["a"]?.current.aspect == 1)
        var circle = MapFacesModel()
        circle.upsert(id: "a", coordinate: PlacementFixtures.paris.coordinate, priority: .init(rank: .rest),
                      isLocked: false, shape: .circle)
        circle.setPicture(cell: 1, aspect: .portrait, for: "a", at: 0)
        circle.apply(layout(.topFirst), at: 0)
        circle.step(at: 5)
        #expect(circle.records["a"]?.current.aspect == 1)
    }

    /// No shape jump: a top face enters at its shape — never square, then
    /// turning — and one that joins the three springs to it, never jumping
    /// between two frames.
    @Test func aFaceNeverShowsSquareThenTurns() throws {
        var entering = model()
        for frame in 0...240 {
            entering.step(at: Double(frame) / 120)
            let record = try #require(entering.records["a"])
            guard record.current.scale > 0.001 else { continue }
            #expect(abs(record.current.aspect - 0.8) < 1e-9, "frame \(frame): \(record.current.aspect)")
        }
        var joining = model(tier: .large)
        joining.step(at: 5)
        joining.apply(layout(.topFirst), at: 5)
        var previous = 1.0
        for frame in 1...240 {
            joining.step(at: 5 + Double(frame) / 120)
            let aspect = try #require(joining.records["a"]?.current.aspect)
            #expect(abs(aspect - previous) < 0.02, "frame \(frame): \(previous) → \(aspect)")
            #expect(aspect >= 0.8 - 0.02 && aspect <= 1 + 1e-9, "it overshoots: \(aspect)")
            previous = aspect
        }
        #expect(abs(previous - 0.8) < 0.005)
    }

    /// A new shape for a face is a new footprint: `setPicture` says so.
    @Test func aNewShapeAsksForANewFootprint() {
        var model = model(aspect: .square)
        let reshaped = model.setPicture(cell: 1, aspect: .landscape, for: "a", at: 1)
        let again = model.setPicture(cell: 2, aspect: .landscape, for: "a", at: 1)
        #expect(reshaped && !again)
    }

    /// The tap, VoiceOver's frame and the overlap read the rectangle: a tap
    /// above a portrait face's square but inside its rectangle hits it; one
    /// beside it, inside the square, does not.
    @Test func theTapAndTheOverlapFollowTheRectangle() {
        let portrait = MapFaceSlot(
            id: "p", centre: CGPoint(x: 200, y: 400), radius: 44, isDot: false, tier: .topFirst,
            corner: 39.35 * MapFaceShape.squareCorner, aspect: 0.8
        )
        #expect(portrait.contains(CGPoint(x: 200, y: 400 - 47)), "above the square, inside the rectangle")
        #expect(!portrait.contains(CGPoint(x: 200 + 42, y: 400)), "beside the rectangle, inside the square")
        #expect(MapFacesModel.hitTest(CGPoint(x: 200, y: 352), in: [portrait]) == "p")
        let below = MapFaceSlot(
            id: "b", centre: CGPoint(x: 200, y: 400 + 49.2 + 24 + 1), radius: 24, isDot: false, tier: .large,
            corner: 24 * MapFaceShape.squareCorner
        )
        #expect(portrait.overlap(with: below) < 0, "they stand a point apart")
        #expect(MapFacesQA.overlaps([portrait, below]) == 0)
        #expect(abs(portrait.frame.height - 98.4) < 0.1 && abs(portrait.frame.width - 78.7) < 0.1)
    }
}

/// The placement: the top three are rounded rectangles in the grid, and
/// nothing overlaps them in portrait and landscape mixes.
struct MapFaceAspectPlacementTests {
    let camera = PlacementTestCamera(centre: PlacementFixtures.paris, zoom: 14)

    func candidate(_ id: String, at point: CGPoint, score: Double, aspect: MapFaceAspect) -> PlacementCandidate {
        let visible = camera.visible
        let anchor = MapPoint(x: visible.minX + point.x / camera.scale, y: visible.minY + point.y / camera.scale)
        return PlacementCandidate(
            id: id, anchor: anchor, priority: PlacementPriority(rank: .rest, score: score),
            shape: MapFaceShape.square.outline(aspect: aspect)
        )
    }

    /// The faces and dots `layout` places, as the model draws them at rest,
    /// each showing a picture of its candidate's shape.
    func slots(_ candidates: [PlacementCandidate], _ layout: PlacementLayout) -> [MapFaceSlot] {
        var model = MapFacesModel()
        for (number, candidate) in candidates.enumerated() {
            model.upsert(
                id: candidate.id, coordinate: candidate.anchor.coordinate, priority: candidate.priority,
                isLocked: false, shape: candidate.shape.isCircle ? .circle : .square
            )
            let aspect: MapFaceAspect = candidate.shape.aspect < 1 ? .portrait
                : (candidate.shape.aspect > 1 ? .landscape : .square)
            model.setPicture(cell: UInt32(number), aspect: aspect, for: candidate.id, at: 0)
        }
        model.apply(layout, at: 0)
        model.step(at: 5)
        let projection = camera.projection
        return model.slots { anchor in
            projection.screenPoint(MapPoint(
                x: anchor.mercator.x * WebMercator.worldSide, y: anchor.mercator.y * WebMercator.worldSide
            ))
        }
    }

    @Test(arguments: [
        [MapFaceAspect.portrait, .portrait, .portrait],
        [MapFaceAspect.landscape, .portrait, .square],
        [MapFaceAspect.landscape, .landscape, .portrait],
    ])
    func theThreeAtTheirShapesOverlapNothing(_ aspects: [MapFaceAspect]) {
        let tops = [
            candidate("one", at: CGPoint(x: 120, y: 300), score: 900, aspect: aspects[0]),
            candidate("two", at: CGPoint(x: 210, y: 360), score: 800, aspect: aspects[1]),
            candidate("three", at: CGPoint(x: 150, y: 470), score: 700, aspect: aspects[2]),
        ]
        let field = PlacementFixtures.field(count: 600, centre: camera.centre, spread: camera.visible.width * 0.5, seed: 2785)
            .enumerated().map { number, candidate in
                var shaped = candidate
                shaped.shape = number % 2 == 0 ? MapFaceShape.circle.outline
                    : MapFaceShape.square.outline(aspect: number % 3 == 0 ? .portrait : .landscape)
                return shaped
            }
        let candidates = tops + field
        let index = PlacementIndex(candidates)
        let resting = PlacementEngine.layout(camera.snapshot(index))
        let layouts = PlacementEngine.layouts(camera.snapshot(index, previous: resting).with(
            topIDs: ["one", "two", "three"], previous: resting
        ))
        #expect(layouts.shown.entries.prefix(3).map(\.tier) == PlacementTier.tops)
        let slots = slots(candidates, layouts.shown)
        for (rank, id) in ["one", "two", "three"].enumerated() {
            let side = PlacementTopThree.diameters[rank], aspect = aspects[rank]
            let frame = slots.first { $0.id == id }?.frame ?? .zero
            let halves = aspect.halves(radius: side / 2)
            #expect(abs(frame.width - halves.width * 2) < 0.01 && abs(frame.height - halves.height * 2) < 0.01,
                    "\(id) \(frame.size)")
        }
        #expect(MapFacesQA.overlaps(slots.filter { !$0.isDot }) == 0)
        #expect(MapFacesQA.coveredCentres(slots) == 0)
        // Every other face kept its square.
        #expect(slots.filter { !$0.tier.isTop }.allSatisfy { $0.aspect == 1 })
    }

    /// Two rounded rectangles' Minkowski sum is exact: edge to edge, they
    /// touch at 0, a point apart at 1.
    @Test func twoRectanglesDistanceIsExact() {
        let distance = PlacementShape.roundedBoxDistance(
            dx: 0, dy: 49.2 + 30, halfWidth: 39.35 + 30, halfHeight: 49.2 + 30, corner: 31.5 + 24
        )
        #expect(abs(distance) < 1e-9)
        let exit = PlacementShape.exitDistance(
            px: 0, py: 70, ux: 0, uy: 1, halfWidth: 69.35, halfHeight: 79.2, corner: 55.5
        )
        #expect(exit.map { abs($0 - 9.2) < 1e-9 } == true)
    }
}

/// The halo hugs the rectangle and lands on its resting self.
struct MapFaceAspectHaloTests {
    static let screen = CGSize(width: 400, height: 800)

    @Test func theHaloRestsOnTheRectangleAndTheDropLandsOnIt() throws {
        let portrait = MapFaceSlot(
            id: "b", centre: CGPoint(x: 250, y: 420), radius: 44, isDot: false, tier: .topFirst,
            corner: 39.35 * MapFaceShape.squareCorner, aspect: 0.8
        )
        let shape = MapHaloShape(portrait)
        #expect(shape.aspect == 0.8 && abs(shape.corner - MapFaceShape.squareCorner) < 1e-3)
        let rest = MapHaloHandoffUniforms.resting(on: shape, level: 0, brightness: 1, viewSize: Self.screen)
        #expect(rest.aspects.y == 0.8)
        // The drop's head at rest is the largest disc the face holds: never
        // past its narrow sides.
        #expect(abs(Double(rest.head.z) - 44 * 0.8.squareRoot()) < 0.01)
        let from = MapFaceSlot(id: "a", centre: CGPoint(x: 100, y: 300), radius: 30, isDot: false, tier: .topFirst)
        var handoff = try #require(MapHaloHandoff.begin(
            from: ("a", from), to: ("b", portrait), level: 0, reduceMotion: false, viewSize: Self.screen, now: 10
        ))
        var last: MapHaloHandoffUniforms?
        var now = 10.0
        while now < 13 {
            now += 1.0 / 120
            let outcome = handoff.step(
                at: now, leavingSlot: from, targetSlot: portrait, viewSize: Self.screen
            )
            if case .draw(let uniforms) = outcome { last = uniforms; continue }
            #expect(outcome == .landed("b"))
            break
        }
        let landing = try #require(last)
        #expect(abs(landing.head.z - rest.head.z) < 0.6, "the head changes size as it lands")
        #expect(landing.aspects.y == 0.8 && abs(landing.to.z - rest.to.z) < 0.05 && landing.to.w == rest.to.w)
    }
}

/// The pictures: a cover's shape read from it, its cell cropped to that
/// shape, a sheet's frames too.
@MainActor
struct MapFaceAspectPictureTests {
    func image(width: Int, height: Int) throws -> CGImage {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        return try #require(context.makeImage())
    }

    @Test func aCoversShapeIsReadFromItAndItsCellIsCroppedToIt() throws {
        let tall = MapFacePicture(content: .cover(try image(width: 90, height: 160), preview: nil))
        #expect(tall.aspect == .portrait)
        let cell = try #require(tall.draw(side: 144))
        #expect(cell.width == 144 && cell.height == 144)
        // A near-square cover keeps its own image: the atlas fills it as before.
        let square = MapFacePicture(content: .cover(try image(width: 100, height: 105), preview: nil))
        #expect(square.aspect == .square && square.draw()?.width == 100)
        #expect(MapFacePicture(content: .name("Paris")).aspect == .square)
    }

    @Test func theCropIsTheLargestCentredRectOfTheShape() throws {
        let tall = MapFacePicture.centre(of: CGSize(width: 90, height: 160), ratio: 0.8)
        #expect(tall == CGRect(x: 0, y: 23.75, width: 90, height: 112.5))
        let wide = MapFacePicture.centre(of: CGSize(width: 160, height: 90), ratio: 1.25)
        #expect(wide == CGRect(x: 23.75, y: 0, width: 112.5, height: 90))
        // A sheet's frame, at its face's shape.
        let image = try image(width: 200, height: 100)
        let frame = MapFacesSheets.crop(in: CGRect(x: 0.5, y: 0, width: 0.5, height: 1), of: image, ratio: 0.8)
        #expect(frame == CGRect(x: 110, y: 0, width: 80, height: 100))
        #expect(MapFacesSheets.square(in: CGRect(x: 0, y: 0, width: 1, height: 1), of: image)
            == CGRect(x: 50, y: 0, width: 100, height: 100))
        #expect(MapFacesScene.sheetKey("s1") == "sheet:s1" && MapFacesScene.sheetKey("s1", aspect: .portrait) == "sheet:s1@p")
    }
}
