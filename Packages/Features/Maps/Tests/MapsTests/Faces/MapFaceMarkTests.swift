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

    /// The badge is the round mark (#3046): the corner badge's constants
    /// and the oval's are gone, the round mark's numbers are in.
    @Test func theShaderDrawsTheRoundMark() {
        let source = MapFacesShaders.source
        #expect(!source.contains("kBadgeCentre") && !source.contains("kBadgeRadius"))
        #expect(!source.contains("kMarkRadii") && !source.contains("kMarkCentreY"), "the oval is still drawn")
        #expect(source.contains("kRoundOutward = \(Double(AvatarMarkCut.roundOutward))"))
        #expect(source.contains("kRoundGap = \(Double(AvatarMarkCut.roundGapShare))"))
        #expect(source.contains("markCut(") && source.contains("markTip("))
    }

    /// The shader's distance — run on the GPU — agrees with the contract's
    /// (`AvatarMarkCut.cutDistance(…mark:)`, which the UIKit path agrees
    /// with): the round shifted mark on a circle, a tile, a 4:5 face and the
    /// wide text bubbles (#3072: a 2.8:1 and a 4:1 tile, their tips on the
    /// flat bottom), at three sizes.
    @Test func theShadersRoundCutIsTheContracts() throws {
        guard let gpu = MapFacesCutGPU() else { return }
        let root = 0.8.squareRoot(), tile = MapFaceShape.squareCorner, text = 2.8.squareRoot()
        let shapes = [(1.0, 1.0, 1.0), (tile, 1.0, 1.0), (tile, root, 1 / root), (tile, text, 1 / text), (tile, 2, 0.5)]
        for (corner, halfWidth, halfHeight) in shapes {
            let exponent = MapFaceShape.exponent(corner: corner)
            for (side, mark) in [(24.0, 12.0), (48.0, 18.0), (134.0, 29.0)] {
                let radius = side / 2, diameter = mark / radius
                let shape = AvatarMarkCut.roundMark(diameter: diameter, halfHeight: halfHeight)
                let tip = AvatarMarkCut.tip(
                    exponent: exponent, radius: Double(AvatarMarkCut.roundTipShare) * diameter,
                    halfWidth: halfWidth, halfHeight: halfHeight, mark: shape
                )
                var points: [SIMD2<Float>] = []
                for row in 0...24 {
                    for column in 0...24 {
                        points.append(SIMD2(Float(-halfWidth + 2 * halfWidth * Double(column) / 24),
                                            Float(-halfHeight + (2 * halfHeight + diameter) * Double(row) / 24)))
                    }
                }
                let gpuDistances = try gpu.distances(
                    points, corner: Float(corner), box: SIMD2(Float(halfWidth), Float(halfHeight)),
                    diameter: Float(diameter), tipRadius: Float(tip.radius)
                )
                for (point, measured) in zip(points, gpuDistances) {
                    let expected = AvatarMarkCut.cutDistance(
                        x: Double(point.x), y: Double(point.y), exponent: exponent, tip: tip, halfWidth: halfWidth,
                        halfHeight: halfHeight, mark: shape
                    )
                    #expect(abs(Double(measured) - expected) * radius < 0.05,
                            "\(side) pt, n \(exponent), \(halfWidth)×\(halfHeight) at \(point): GPU \(measured), contract \(expected)")
                }
            }
        }
    }

    /// A wide face's cut on the GPU is its badge's only (#3072): along its
    /// bottom edge, a hair inside it, the shader cuts no more than the
    /// badge, its gap and its tips — on the heard 2.8:1 tile with its 29 pt
    /// seat, where the corner-bound tip cut the whole flat run.
    @Test func aWideFacesShaderCutIsItsBadgesOnly() throws {
        guard let gpu = MapFacesCutGPU() else { return }
        let text = 2.8.squareRoot(), radius = 70.0, diameter = 29 / radius
        let rounding = AvatarMarkCut.roundTipRounding(diameter: diameter, radiusPixels: radius * 3)
        let row = (0...800).map { SIMD2(Float(text * (2 * Double($0) / 800 - 1)), Float(1 / text - 0.004)) }
        let distances = try gpu.distances(
            row, corner: Float(MapFaceShape.squareCorner), box: SIMD2(Float(text), Float(1 / text)),
            diameter: Float(diameter), tipRadius: Float(rounding)
        )
        let inside = zip(row, distances).filter { point, _ in
            MapFaceShape.outlineDistance(x: Double(point.x), y: Double(point.y), corner: MapFaceShape.squareCorner,
                                         halfWidth: text, halfHeight: 1 / text) < 0
        }
        let cut = Double(inside.filter { $0.1 > 0 }.count) * 2 * text / 800 * radius
        let most = (diameter / 2 + Double(AvatarMarkCut.roundGapShare) * diameter + 2 * rounding) * 2 * radius
        #expect(cut > 0 && cut < most, "the shader cuts \(cut) pt of the bottom edge, the badge's at most \(most) pt")
    }

    /// A cut of a fraction of a point is none (#3072): a heard face a hair
    /// short of its heard size keeps no residual badge to cut it.
    @Test func aResidualCutIsNone() {
        let residual = MapFaceMark.cutDiameter(faceDiameter: 140, badged: true, seats: false, growth: 0.98, open: 0)
        #expect(residual == 0, "a \(18 * 0.02) pt badge still cuts the face")
        let closing = MapFaceMark.cutDiameter(faceDiameter: 140, badged: true, seats: false, growth: 0.9, open: 0)
        #expect(abs(closing - 1.8) < 1e-9, "a closing badge still shows down to a point")
    }

    /// ⚠️ A CLOSING CUT NEVER BLANKS ITS FACE (PR #3082's captures,
    /// 2026-12-21: a soundless heard text bubble vanished for 2–5 frames as
    /// it grew, its shadow and its halo left). Its badge closing, under ~3 pt
    /// on the heard tile, no longer reaches the picture a rim inside the
    /// outline: the tip's walk (#3072) ran to the axis, the two tips met
    /// there, and the cut's corner, its two directions one, took the whole
    /// face. On the GPU, with the rim's inset, every point clearly inside the
    /// plain cut stays inside — on the text tiles, the tile and the circle.
    @Test func aClosingCutNeverBlanksItsFace() throws {
        guard let gpu = MapFacesCutGPU() else { return }
        let radius = 66.0, inset = Double(MapFaceRim.width) / radius, tile = MapFaceShape.squareCorner
        let shapes: [(corner: Double, halfWidth: Double)] = [(tile, 2.8.squareRoot()), (tile, 2), (tile, 1), (1, 1)]
        for shape in shapes {
            let halfWidth = shape.halfWidth, halfHeight = 1 / shape.halfWidth
            var points: [SIMD2<Float>] = []
            for row in 0...10 {
                for column in 0...40 {
                    let x = halfWidth * (Double(column) / 20 - 1), y = halfHeight * (Double(row) / 5 - 1)
                    points.append(SIMD2(Float(x), Float(y)))
                }
            }
            for cut in stride(from: 1.0, through: 8.0, by: 0.25) {
                let diameter = cut / radius
                let rounding = AvatarMarkCut.roundTipRounding(diameter: diameter, radiusPixels: radius * 3)
                let distances = try gpu.distances(
                    points, corner: Float(shape.corner), box: SIMD2(Float(halfWidth), Float(halfHeight)),
                    diameter: Float(diameter), tipRadius: Float(rounding), inset: Float(inset)
                )
                let markY = halfHeight + Double(AvatarMarkCut.roundOutward) * diameter
                let reach = diameter / 2 + Double(AvatarMarkCut.roundGapShare) * diameter
                var blanked = 0
                for (point, measured) in zip(points, distances) {
                    let x = Double(point.x), y = Double(point.y)
                    let face = MapFaceShape.outlineDistance(
                        x: x, y: y, corner: shape.corner, halfWidth: halfWidth, halfHeight: halfHeight
                    ) + inset
                    let fromMark: Double = (x * x + (y - markY) * (y - markY)).squareRoot()
                    if max(face, reach - fromMark) < -0.01, measured >= 0 { blanked += 1 }
                }
                #expect(blanked == 0, "\(halfWidth)×\(halfHeight), a \(cut) pt cut: \(blanked) points blanked")
            }
        }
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

/// The faces' shader's round cut on the GPU (#3046): `markTip` and `markCut`
/// at points in a face's radii, as `faceVertex` and `faceFragment` run them.
struct MapFacesCutGPU {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let pipeline: MTLComputePipelineState

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        let kernel = """

        kernel void roundCutTwin(constant float4 &params [[buffer(0)]],
                                 device const float2 *points [[buffer(1)]],
                                 device float *output [[buffer(2)]], constant float &inset [[buffer(3)]],
                                 uint id [[thread_position_in_grid]]) {
            float corner = params.x; float d = params.y; float r = params.z;
            float2 box = float2(params.w, 1.0 / params.w);
            float markY = box.y + kRoundOutward * d;
            float2 c; float2 o; float2 k;
            markTip(faceExponent(corner), r, inset, box, markY, 0.5 * d, kRoundGap * d, c, o, k);
            float2 p = points[id];
            output[id] = markCut(p, outlineBox(p, corner, box) + inset, c, o, k, r, markY, 0.5 * d, kRoundGap * d);
        }
        """
        guard let library = try? device.makeLibrary(source: MapFacesShaders.source + kernel, options: nil),
              let function = library.makeFunction(name: "roundCutTwin"),
              let pipeline = try? device.makeComputePipelineState(function: function) else { return nil }
        (self.device, self.queue, self.pipeline) = (device, queue, pipeline)
    }

    /// The distances at `points` on a face of `corner`, `box` radii wide and
    /// tall (its width's half; its height's is its inverse), its round badge
    /// `diameter` radii wide, its tips `tipRadius`, its picture `inset` radii
    /// inside its outline (its rim's, as `faceVertex` passes it).
    func distances(
        _ points: [SIMD2<Float>], corner: Float, box: SIMD2<Float>, diameter: Float, tipRadius: Float,
        inset: Float = 0
    ) throws -> [Float] {
        let count = points.count
        let output = try #require(device.makeBuffer(length: MemoryLayout<Float>.stride * max(count, 1)))
        let buffer = try #require(queue.makeCommandBuffer())
        let encoder = try #require(buffer.makeComputeCommandEncoder())
        encoder.setComputePipelineState(pipeline)
        var params = SIMD4<Float>(corner, diameter, tipRadius, box.x)
        encoder.setBytes(&params, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
        encoder.setBytes(points, length: MemoryLayout<SIMD2<Float>>.stride * max(count, 1), index: 1)
        encoder.setBuffer(output, offset: 0, index: 2)
        var inset = inset
        encoder.setBytes(&inset, length: MemoryLayout<Float>.stride, index: 3)
        encoder.dispatchThreads(
            MTLSize(width: count, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1)
        )
        encoder.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        let bound = output.contents().bindMemory(to: Float.self, capacity: count)
        return (0..<count).map { bound[$0] }
    }
}
