import CoreGraphics
import DesignSystem
import EmoteKit
import MediaCore
import Metal
import Testing
import UIKit
@testable import Maps

/// An emoji, or the grey bubble glyph, makes room for its face's badge
/// (#3071): the deeper cut would bite it.
@MainActor
struct MapFaceIconRoomTests {
    /// Every face that wears a badge, in points: small, medium, large, and up
    /// to the heard one with its speaker.
    static let faces: [(side: Double, cut: Double)] =
        [24, 28, 32, 40, 48, 64, 96].map { ($0, MapFaceMark.diameter(faceDiameter: $0)) }
            + [(60, MapFaceMark.seatDiameter(faceDiameter: 60)), (134, MapFaceMark.seatCap)]

    /// The lowest drawn row of the atlas cell of `icon`, from its centre, over
    /// half the cell: where its ink ends.
    private static func inkBottom(of icon: CGImage) throws -> Double {
        let side = MapFacesAtlas.cell
        let cell = try #require(MapFacePicture(content: .icon(icon)).draw(side: side))
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(cell, in: CGRect(x: 0, y: 0, width: side, height: side))
        let bytes = try #require(context.data).bindMemory(to: UInt8.self, capacity: side * side * 4)
        let last = (0..<side).last { row in (0..<side).contains { bytes[(row * side + $0) * 4 + 3] > 40 } }
        return Double(try #require(last) + 1) / Double(side) * 2 - 1
    }

    private static func room(_ face: (side: Double, cut: Double)) -> (cutTop: Double, scale: Double, bottom: Double) {
        let half = face.side / 2
        let cutTop = MapFaceIconRoom.cutTop(diameter: face.cut, half: half, halfHeight: half)
        let scale = MapFaceIconRoom.scale(cutTop: cutTop)
        return (cutTop, scale, MapFaceIconRoom.bottom * scale + MapFaceIconRoom.shift(scale: scale))
    }

    /// A 48 pt face with its 18 pt badge: the issue asks for about 14 %
    /// smaller and 2.6 pt higher; the lowest emoji of the app takes 17 % and
    /// 3.1 pt to stay whole.
    @Test func onTheReferenceFaceItMakesRoomAndNoMore() {
        let (_, scale, _) = Self.room((48, 18))
        #expect(scale > 0.82 && scale < 0.88, "\(scale)")
        let up = -MapFaceIconRoom.shift(scale: scale) * 24
        #expect(up > 2 && up < 3.2, "\(up) pt up")
    }

    @Test func atEveryFaceSizeItStopsShortOfTheBadge() {
        for face in Self.faces {
            let room = Self.room(face)
            #expect(room.bottom <= room.cutTop + 1e-9, "\(face): the icon ends at \(room.bottom), the cut at \(room.cutTop)")
            #expect(room.scale > MapFaceIconRoom.least, "\(face): shrunk to its floor")
        }
    }

    /// The lowest point the rule counts on holds for the app's emoji and for
    /// the grey bubble: none has ink below it.
    @Test func noEmojiReachesBelowTheRoomsLowestPoint() async throws {
        let icons = EmoteMapIcons(catalogue: AnimatedIconCatalog(manifest: "absent-in-tests"))
        var bottoms = ["bubble": try Self.inkBottom(of: try #require(MapFacePicture.wordsGlyph))]
        for id in EmoteMapIcons.defaultFaceIDs {
            guard let image = try? await icons.art(for: id).firstFrame()?.cgImage else { continue }
            bottoms[id] = try Self.inkBottom(of: image)
        }
        print("[3071] ink bottoms \(bottoms)")
        #expect(bottoms.count > 4, "too few emoji measured: \(bottoms.keys)")
        for (id, bottom) in bottoms {
            #expect(bottom <= MapFaceIconRoom.bottom, "\(id) reaches \(bottom)")
        }
    }

    /// The twin of a text post's face draws its icon in the face's own room
    /// (#3229): whole with no badge, smaller and higher over one — or the
    /// emote jumped as the face took over from the flight.
    @Test func aFacesTwinDrawsItsIconInTheSameRoom() throws {
        func face(badged: Bool) throws -> (model: MapFacesModel, record: MapFaceRecord) {
            var model = MapFacesModel(placement: .map)
            model.upsert(id: "a", coordinate: PlacementFixtures.paris.coordinate, priority: .init(rank: .friend),
                         isLocked: false, shape: .circle)
            model.setPicture(cell: 1, aspect: .square, for: "a", at: 0)
            model.setBubble(true, for: "a")
            if badged {
                model.setBadge(7, for: "a")
                model.setBadged(true, for: "a")
            }
            let entry = PlacementEntry(id: "a", tier: .large, offset: .zero)
            model.apply(PlacementLayout(entries: [entry], region: .world, considered: 1), at: 0)
            model.step(at: 5)
            model.stepMarks(at: 5)
            model.stepMarks(at: 6)
            return (model, try #require(model.records["a"]))
        }
        let plain = try face(badged: false)
        #expect(plain.model.iconRoom(of: plain.record) == CGRect(x: 0, y: 0, width: 1, height: 1))

        let badged = try face(badged: true)
        let cut = badged.model.markDiameter(of: badged.record)
        try #require(cut > 0, "the face wears no badge: the test proves nothing")
        let half = badged.record.drawn.scale * badged.model.largestDiameter / 2
        let scale = MapFaceIconRoom.scale(cutTop: MapFaceIconRoom.cutTop(diameter: cut, half: half, halfHeight: half))
        let room = badged.model.iconRoom(of: badged.record)
        #expect(scale < 1 && abs(room.width - scale) < 1e-9 && abs(room.height - scale) < 1e-9)
        #expect(abs(room.midX - 0.5) < 1e-9)
        // The room's own shift is over half the face.
        #expect(abs((room.midY - 0.5) * 2 - MapFaceIconRoom.shift(scale: scale)) < 1e-9 && room.midY < 0.5)
    }

    /// No badge: whole, where it was. A badge closing gives the room back
    /// little by little, never at once.
    @Test func itFollowsTheCutWithoutAJump() {
        #expect(MapFaceIconRoom.scale(cutTop: 1) == 1 && MapFaceIconRoom.shift(scale: 1) == 0)
        var last = Self.room((48, 18)).scale
        for step in 1...180 {
            let scale = Self.room((48, 18 * (1 - Double(step) / 180))).scale
            #expect(scale >= last && scale - last < 0.01, "a jump at step \(step)")
            last = scale
        }
        #expect(last == 1)
    }

    /// The shader draws this room, on a square face and on a bubble growing
    /// into its tile, and reads the picture where it was with no badge.
    @Test func theShadersRoomIsTheContracts() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return }
        let kernel = """

        kernel void iconRoomTwin(constant float4 &params [[buffer(0)]], device const float2 *points [[buffer(1)]],
                                 device float2 *output [[buffer(2)]], uint id [[thread_position_in_grid]]) {
            float d = params.y; float2 box = float2(params.x, 1.0 / params.x);
            output[id] = iconRoom(points[id], box, box.y + kRoundOutward * d, 0.5 * d, kRoundGap * d);
        }
        """
        let library = try device.makeLibrary(source: MapFacesShaders.source + kernel, options: nil)
        let pipeline = try device.makeComputePipelineState(
            function: try #require(library.makeFunction(name: "iconRoomTwin"))
        )
        let points: [SIMD2<Float>] = [[0, 0], [0.3, 0.5], [-0.6, -0.4], [0.1, 0.9]]
        for halfWidth in [1.0, 1.3, 1.6] {
            for diameter in [0.0, 0.1, 0.75, 1.0] {
                let output = try #require(device.makeBuffer(length: MemoryLayout<SIMD2<Float>>.stride * points.count))
                let buffer = try #require(queue.makeCommandBuffer())
                let encoder = try #require(buffer.makeComputeCommandEncoder())
                encoder.setComputePipelineState(pipeline)
                var params = SIMD4<Float>(Float(halfWidth), Float(diameter), 0, 0)
                encoder.setBytes(&params, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                encoder.setBytes(points, length: MemoryLayout<SIMD2<Float>>.stride * points.count, index: 1)
                encoder.setBuffer(output, offset: 0, index: 2)
                encoder.dispatchThreads(
                    MTLSize(width: points.count, height: 1, depth: 1),
                    threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1)
                )
                encoder.endEncoding()
                buffer.commit()
                buffer.waitUntilCompleted()
                let read = output.contents().bindMemory(to: SIMD2<Float>.self, capacity: points.count)
                let half = min(halfWidth, 1 / halfWidth)
                let scale = diameter == 0 ? 1 : MapFaceIconRoom.scale(
                    cutTop: MapFaceIconRoom.cutTop(diameter: diameter, half: half, halfHeight: 1 / halfWidth)
                )
                for (index, point) in points.enumerated() {
                    let x = Double(point.x) / scale
                    let y = (Double(point.y) - MapFaceIconRoom.shift(scale: scale) * half) / scale
                    #expect(abs(Double(read[index].x) - x) < 1e-4 && abs(Double(read[index].y) - y) < 1e-4,
                            "\(halfWidth), badge \(diameter): \(read[index]) for \(x), \(y)")
                }
            }
        }
    }

    /// A widening bubble draws no line down the sides of its icon's cell
    /// (filmed 2026-12-26), and its icon keeps the resting face's size. The
    /// atlas here is clear at its fine levels, white at its coarse ones: a
    /// broken gradient reads white.
    @Test func aGrowingBubblesIconHasNoLineAtItsSides() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return }
        let stages = """

        struct GrowingOut { float4 position [[position]]; float2 p; };
        vertex GrowingOut growingVertex(uint id [[vertex_id]]) {
            float2 corner = float2(float((id << 1) & 2), float(id & 2)) * 2.0 - 1.0;
            return { float4(corner, 0.0, 1.0), corner * float2(1.6, 1.2) };
        }
        fragment float4 growingFragment(GrowingOut in [[stage_in]], texture2d_array<float> atlas [[texture(0)]],
                                        sampler s [[sampler(0)]]) {
            return growingIcon(in.p, float2(0.25), 0, 0.5, atlas, s);
        }
        """
        let library = try device.makeLibrary(source: MapFacesShaders.source + stages, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "growingVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "growingFragment")
        descriptor.colorAttachments[0].pixelFormat = .rgba8Unorm
        let pipeline = try device.makeRenderPipelineState(descriptor: descriptor)

        let cell = MapFacesAtlas.cell, side = cell * 2, levels = 5
        let atlasShape = MTLTextureDescriptor()
        atlasShape.textureType = .type2DArray
        atlasShape.pixelFormat = .rgba8Unorm
        (atlasShape.width, atlasShape.height, atlasShape.mipmapLevelCount) = (side, side, levels)
        let atlas = try #require(device.makeTexture(descriptor: atlasShape))
        for level in 0..<levels {
            let width = side >> level
            let bytes = [UInt8](repeating: level < 2 ? 0 : 255, count: width * width * 4)
            atlas.replace(region: MTLRegionMake2D(0, 0, width, width), mipmapLevel: level, slice: 0,
                          withBytes: bytes, bytesPerRow: width * 4, bytesPerImage: bytes.count)
        }
        let filter = MTLSamplerDescriptor()
        (filter.minFilter, filter.magFilter, filter.mipFilter) = (.linear, .linear, .linear)
        let sampler = try #require(device.makeSamplerState(descriptor: filter))

        // One texel a pixel, the cell's sides inside the picture and off the
        // pixels' pairs.
        let size = (width: Int(Double(cell) * 1.6) + 1, height: Int(Double(cell) * 1.2) + 1)
        let drawnShape = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: size.width, height: size.height, mipmapped: false
        )
        drawnShape.usage = [.renderTarget, .shaderRead]
        let drawn = try #require(device.makeTexture(descriptor: drawnShape))
        let row = (size.width * 4 + 255) / 256 * 256
        let read = try #require(device.makeBuffer(length: row * size.height))
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawn
        pass.colorAttachments[0].loadAction = .clear
        let buffer = try #require(queue.makeCommandBuffer())
        let encoder = try #require(buffer.makeRenderCommandEncoder(descriptor: pass))
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(atlas, index: 0)
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        let blit = try #require(buffer.makeBlitCommandEncoder())
        blit.copy(from: drawn, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(),
                  sourceSize: MTLSize(width: size.width, height: size.height, depth: 1), to: read,
                  destinationOffset: 0, destinationBytesPerRow: row, destinationBytesPerImage: row * size.height)
        blit.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        let bytes = read.contents().bindMemory(to: UInt8.self, capacity: row * size.height)
        let lit = (0..<size.height).reduce(0) { count, y in
            count + (0..<size.width).count { bytes[y * row + $0 * 4 + 3] > 8 }
        }
        #expect(lit == 0, "\(lit) pixels read a coarse level")
    }

    /// The words of a tile that wears the speaker stop above its cut, those
    /// of a silent one keep their place (#3071).
    @Test func aTilesWordsStopAboveTheSpeakersCut() throws {
        let rules = MapTextTile.Rules.shipped
        let cut = AvatarMarkCut.roundMark(diameter: MapFaceMark.seatCap, halfHeight: 0)
        let reach = -(cut.centreY - cut.radiusY - cut.gap)
        #expect(rules.endInset + rules.speakerRoom >= reach, "the cut reaches \(reach) pt")
        let type = FixedTileType()
        let words = "A few words that run over two lines of the tile at least"
        let silent = try #require(MapTextTile.of(words, screenWidth: 402, measure: type))
        let heard = try #require(MapTextTile.of(words, hasSpeaker: true, screenWidth: 402, measure: type))
        #expect(heard.lines == silent.lines && abs(heard.height - silent.height - rules.speakerRoom) < 1e-9)
    }
}
