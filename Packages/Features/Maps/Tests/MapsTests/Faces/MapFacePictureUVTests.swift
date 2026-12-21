import CoreVideo
import Metal
import Testing
@testable import Maps

/// A face draws its picture's WHOLE aspect-fill, the crop the hero card
/// draws on the same rect (`ZoomFlight.poseAtSource`), so nothing moves at a
/// hand-off (the owner's device, 2026-12-18, v11-map-land-0802: card to
/// face, the picture scaled by 1.04 about the face's centre at both
/// landings). The shader read every picture across its middle 96 %
/// (`0.5 ± 0.48`): a face drew it 1/0.96 = 1.042 times larger than the card.
struct MapFacePictureUVTests {
    /// A square frame, green but for its last two columns, red: only a face
    /// that reaches its picture's right edge draws red there.
    @Test func aFaceDrawsItsPictureToTheEdge() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return }
        let live = MapFacesLive()
        live.makeCache(device: device)
        live.setFrame(try Self.redRightEdge(side: 100, columns: 2))
        live.share = 1
        let bound = try #require(live.bind())
        let blue = SIMD3<Float>(0, 0, 1)
        let edge = try MapHeardPictureTests.livePicture(
            over: blue, bound, at: SIMD2(0.995, 0), device: device, queue: queue
        )
        #expect(MapHeardPictureTests.near(edge, SIMD3(1, 0, 0)),
                "the face's edge drew the picture's inside: a 4 % zoom against the hero's card")
        let centre = try MapHeardPictureTests.livePicture(over: blue, bound, device: device, queue: queue)
        #expect(MapHeardPictureTests.near(centre, SIMD3(0, 1, 0)), "the picture's middle is not the face's")
    }

    /// A packed cell (the atlas, a sprite sheet) stops one texel short of its
    /// sides, under the rim, so no neighbour bleeds in; a texture of its own
    /// (the live frame, its still) reads to its edge.
    @Test func aPackedCellStopsOneTexelInsideItsSides() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return }
        let kernel = """

        kernel void pictureUVTwin(device float2 *output [[buffer(0)]]) {
            output[0] = pictureUV(float2(1.0, -1.0), 0.0);
            output[1] = pictureUV(float2(1.0, -1.0), kCellEdge.x);
            output[2] = pictureUV(float2(0.5, -0.5), kCellEdge.x);
        }
        """
        let library = try device.makeLibrary(source: MapFacesShaders.source + kernel, options: nil)
        let function = try #require(library.makeFunction(name: "pictureUVTwin"))
        let pipeline = try device.makeComputePipelineState(function: function)
        let output = try #require(device.makeBuffer(length: MemoryLayout<SIMD2<Float>>.stride * 3))
        let buffer = try #require(queue.makeCommandBuffer())
        let encoder = try #require(buffer.makeComputeCommandEncoder())
        encoder.setComputePipelineState(pipeline)
        encoder.setBuffer(output, offset: 0, index: 0)
        let one = MTLSize(width: 1, height: 1, depth: 1)
        encoder.dispatchThreads(one, threadsPerThreadgroup: one)
        encoder.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        let uv = output.contents().bindMemory(to: SIMD2<Float>.self, capacity: 3)
        let texel = 1 / Float(MapFacesAtlas.cell)
        #expect(Self.near(uv[0], SIMD2(1, 0)), "a whole texture's edge is not its picture's edge")
        #expect(Self.near(uv[1], SIMD2(1 - texel, texel)), "a packed cell reads its neighbour")
        #expect(Self.near(uv[2], SIMD2(0.75, 0.25)), "inside the cell, the fill is not whole")
    }

    // MARK: - Helpers

    static func near(_ lhs: SIMD2<Float>, _ rhs: SIMD2<Float>) -> Bool {
        max(abs(lhs.x - rhs.x), abs(lhs.y - rhs.y)) < 0.0001
    }

    /// A Metal-ready square BGRA frame, green, its last `columns` red.
    static func redRightEdge(side: Int, columns: Int) throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        let attributes = [kCVPixelBufferMetalCompatibilityKey: true, kCVPixelBufferIOSurfacePropertiesKey: [:]]
            as CFDictionary
        CVPixelBufferCreate(nil, side, side, kCVPixelFormatType_32BGRA, attributes, &made)
        let buffer = try #require(made)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let base = try #require(CVPixelBufferGetBaseAddress(buffer)).assumingMemoryBound(to: UInt8.self)
        let row = CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<side {
            for x in 0..<side {
                let red: UInt8 = x >= side - columns ? 255 : 0
                let pixel = base + y * row + x * 4
                (pixel[0], pixel[1], pixel[2], pixel[3]) = (0, 255 - red, red, 255)
            }
        }
        return buffer
    }
}
