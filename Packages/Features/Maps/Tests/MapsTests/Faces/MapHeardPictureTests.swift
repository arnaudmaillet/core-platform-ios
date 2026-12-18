import CoreGraphics
import CoreVideo
import Metal
import Testing
@testable import Maps

/// The heard face's picture across a step (#2950): a BGRA frame drawn in
/// its own colours, the leaving face frozen on the frame it showed and
/// keeping it, the arriving one keeping its still until its frame is ready
/// and cross-fading into it — never a cut.
struct MapHeardPictureTests {
    // MARK: - The colours

    /// ⚠️ A BGRA FRAME DRAWS ITS OWN COLOURS (the owner's device, 2026-12-15:
    /// a composed clip's live picture turned its blue sky orange beside its
    /// cover). The live path's red frame is red, its sharp cover's too, and
    /// the cross-fade runs from the picture under it to the frame.
    @Test func aBGRAFrameAndTheSharpCoverDrawTheirOwnColours() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return }
        let live = MapFacesLive()
        live.makeCache(device: device)
        live.setFrame(try Self.bgra(red: 255, green: 0, blue: 0))
        live.setStill(try Self.bgra(red: 0, green: 0, blue: 255))
        let green = SIMD3<Float>(0, 1, 0)
        func drawn(share: Float, still: Bool) throws -> SIMD3<Float> {
            live.share = share
            live.drawsStill = still
            let bound = try #require(live.bind())
            return try Self.livePicture(over: green, bound, device: device, queue: queue)
        }
        let red = SIMD3<Float>(1, 0, 0), blue = SIMD3<Float>(0, 0, 1)
        #expect(Self.near(try drawn(share: 1, still: false), red), "the frame's red and blue are swapped")
        #expect(Self.near(try drawn(share: 0, still: false), green), "the frame cuts in before its fade")
        #expect(Self.near(try drawn(share: 0, still: true), blue), "the sharp cover's red and blue are swapped")
        #expect(Self.near(try drawn(share: 0.5, still: true), (red + blue) / 2), "no cross-fade")
        // The frame alone, before any: the cover's colours, unblended.
        live.setFrame(nil)
        #expect(Self.near(try drawn(share: 1, still: true), blue))
    }

    // MARK: - The arriving face

    /// Until its clip's first frame is ready the arriving face shows what it
    /// showed — its sharp cover, or its frozen still (never the sharp cover
    /// over it) — then the frame cross-fades in over `crossFade`, eased,
    /// with no jump from one display frame to the next.
    @Test func theArrivingFaceKeepsItsStillTillItsFrameIsReadyThenCrossFades() {
        var picture = MapHeardPicture()
        picture.heardChanged()
        #expect(picture.share(at: 10) == 0 && !picture.isFading(at: 10))
        let none: (String) -> Bool = { _ in false }
        // No frame yet: the live path draws its sharp cover, if any.
        #expect(MapHeardPicture.liveFace(heard: "b", hasFrame: false, still: "b", isFrozen: none) == ("b", true))
        #expect(MapHeardPicture.liveFace(heard: "b", hasFrame: false, still: nil, isFrozen: none) == (nil, false))
        // A face frozen before keeps its still, under the frame too.
        let frozen: (String) -> Bool = { $0 == "b" }
        #expect(MapHeardPicture.liveFace(heard: "b", hasFrame: false, still: "b", isFrozen: frozen) == (nil, false))
        #expect(MapHeardPicture.liveFace(heard: "b", hasFrame: true, still: "b", isFrozen: frozen) == ("b", false))
        #expect(MapHeardPicture.liveFace(heard: "b", hasFrame: true, still: "b", isFrozen: none) == ("b", true))
        // The frame is ready: it cross-fades in.
        picture.frameShown(at: 10, instant: false)
        #expect(picture.share(at: 10) == 0 && picture.isFading(at: 10))
        let half = picture.share(at: 10 + MapHeardPicture.crossFade / 2)
        #expect(half > 0.4 && half < 0.6)
        #expect(picture.share(at: 10 + MapHeardPicture.crossFade) == 1)
        #expect(!picture.isFading(at: 10 + MapHeardPicture.crossFade))
        #expect(MapHeardPicture.crossFade >= 0.15 && MapHeardPicture.crossFade <= 0.2)
        var last: Float = 0
        for step in 1...30 {
            let share = picture.share(at: 10 + Double(step) / 120)
            #expect(share >= last && share - last < 0.2, "a cut at \(step)")
            last = share
        }
        // Frames that follow start no second fade.
        picture.frameShown(at: 10.1, instant: false)
        #expect(picture.share(at: 10 + MapHeardPicture.crossFade) == 1)
        // Another face heard: its frame has not shown yet.
        picture.heardChanged()
        #expect(picture.share(at: 20) == 0)
    }

    /// A hero's card held over the face as it lands (#3003, the owner's
    /// device, 2026-12-18): the face was revealed under the card before its
    /// clip was heard again, so its first frame began the cross-fade from
    /// the still it froze on at the open, and the fade showed once the card
    /// left. Asked by the hold, a frame shown is taken whole at once; a face
    /// with no frame yet is not called live.
    @Test func aFaceAskedByTheLandingHoldTakesItsShownFrameWhole() {
        var picture = MapHeardPicture()
        picture.heardChanged()
        picture.showWhole()
        #expect(picture.share(at: 10) == 0, "a face with no frame was called whole")

        picture.frameShown(at: 10, instant: false)
        #expect(picture.share(at: 10) < 1)
        picture.showWhole()
        #expect(picture.share(at: 10) == 1, "the face's fade ran on after the card left")
        #expect(!picture.isFading(at: 10))
    }

    /// Under the hero's card, which flies the live picture home (#2805),
    /// the face takes its frame whole at once.
    @Test func aFaceUnderTheHerosCardTakesItsFrameAtOnce() {
        var picture = MapHeardPicture()
        picture.frameShown(at: 10, instant: true)
        #expect(picture.share(at: 10) == 1 && !picture.isFading(at: 10))
    }

    // MARK: - The leaving face

    /// The leaving face freezes on a still of the frame the live path draws
    /// at that moment — its colours and shape, small — and keeps it: a new
    /// dress of its own post keeps it, one of another post drops it, an old
    /// still's eviction leaves a newer one alone, leaving the map drops it.
    @Test func theLeavingFaceFreezesOnTheFrameItShowedAndKeepsIt() throws {
        let live = MapFacesLive()
        #expect(live.snapshot() == nil)
        live.setFrame(try Self.bgra(red: 255, green: 0, blue: 0, width: 720, height: 1_280))
        let still = try #require(live.snapshot())
        #expect(min(still.width, still.height) == MapFacesLive.snapshotSide && still.height > still.width)
        let pixel = try #require(Self.centre(of: still))
        #expect(pixel.red > 240 && pixel.green < 15 && pixel.blue < 15, "the still is not the frame: \(pixel)")
        // Drawn at the face's shape, whatever the frame's.
        let drawn = MapFacePicture(content: .still(still, aspect: .landscape))
        #expect(drawn.aspect == .landscape && drawn.rimKind == .cover)
        #expect(drawn.draw().map { ($0.width, $0.height) } ?? (0, 0) == (MapFacesAtlas.cell, MapFacesAtlas.cell))

        var picture = MapHeardPicture()
        _ = picture.dress("a", post: "p1")
        let first = picture.freeze("a", on: still)
        #expect(picture.isFrozen("a") && picture.frozen["a"]?.post == "p1")
        #expect(!picture.dress("a", post: "p1") && picture.isFrozen("a"), "a new dress of its post")
        let second = picture.freeze("a", on: still)
        #expect(second != first, "each still has its own cell")
        picture.forget("a", key: first)
        #expect(picture.isFrozen("a"), "an old still's eviction")
        #expect(picture.dress("a", post: "p2") && !picture.isFrozen("a"), "another post")
        _ = picture.freeze("a", on: still)
        picture.remove("a")
        #expect(!picture.isFrozen("a"))
    }

    /// The still is first in the atlas's line: the next frame uploads it
    /// before any picture already waiting, and draws the face with it.
    @Test func aFrozenStillIsFirstInTheAtlassLine() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let atlas = MapFacesAtlas()
        atlas.makeTexture(device: device)
        let image = try #require(MapFacePicture.square(side: 8) { context, rect in
            context.setFillColor(CGColor(gray: 0.5, alpha: 1))
            context.fill(rect)
        })
        let waiting = try #require(MapFacesAtlas.levels(of: image))
        let cells = (0..<6).compactMap { atlas.place("cover:\($0)", levels: waiting, frame: 1) }
        let still = try #require(atlas.place("still:a#1", levels: waiting, frame: 1))
        #expect(atlas.upload(perFrame: 1) == [still])
        #expect(atlas.ready.contains(still) && cells.allSatisfy { !atlas.ready.contains($0) })
    }

    // MARK: - Helpers

    /// A Metal-ready BGRA frame of one colour.
    static func bgra(red: UInt8, green: UInt8, blue: UInt8, width: Int = 64, height: Int = 32) throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        let attributes = [kCVPixelBufferMetalCompatibilityKey: true, kCVPixelBufferIOSurfacePropertiesKey: [:]]
            as CFDictionary
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, attributes, &made)
        let buffer = try #require(made)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let base = try #require(CVPixelBufferGetBaseAddress(buffer)).assumingMemoryBound(to: UInt8.self)
        let row = CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<height {
            for x in 0..<width {
                let pixel = base + y * row + x * 4
                (pixel[0], pixel[1], pixel[2], pixel[3]) = (blue, green, red, 255)
            }
        }
        return buffer
    }

    static func near(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Bool {
        let delta = a - b
        return max(abs(delta.x), abs(delta.y), abs(delta.z)) < 0.02
    }

    /// The centre pixel of `image`, in sRGB bytes.
    static func centre(of image: CGImage) -> (red: UInt8, green: UInt8, blue: UInt8)? {
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: -image.width / 2, y: -image.height / 2, width: image.width, height: image.height))
        return (pixel[0], pixel[1], pixel[2])
    }

    /// The faces' shader's `livePicture` at `local` on a square face (-1…1
    /// across it; its centre by default) over `before`, with `bound`'s
    /// textures and numbers, run on the GPU.
    static func livePicture(
        over before: SIMD3<Float>, _ bound: MapFacesLive.Bound, at local: SIMD2<Float> = .zero,
        device: MTLDevice, queue: MTLCommandQueue
    ) throws -> SIMD3<Float> {
        let kernel = """

        kernel void livePictureTwin(constant FaceUniforms &u [[buffer(0)]], constant float3 &before [[buffer(1)]],
                                    device float4 *output [[buffer(2)]], texture2d<float> luma [[texture(0)]],
                                    texture2d<float> chroma [[texture(1)]], texture2d<float> still [[texture(2)]]) {
            constexpr sampler s(filter::linear, address::clamp_to_edge);
            float2 local = float2(\(local.x), \(local.y));
            output[0] = float4(livePicture(before, local, 1.0, luma, chroma, still, s, u), 1.0);
        }
        """
        let library = try device.makeLibrary(source: MapFacesShaders.source + kernel, options: nil)
        let function = try #require(library.makeFunction(name: "livePictureTwin"))
        let pipeline = try device.makeComputePipelineState(function: function)
        let output = try #require(device.makeBuffer(length: MemoryLayout<SIMD4<Float>>.stride))
        let buffer = try #require(queue.makeCommandBuffer())
        let encoder = try #require(buffer.makeComputeCommandEncoder())
        encoder.setComputePipelineState(pipeline)
        var uniforms = MapFaceUniforms()
        uniforms.live = bound.uniforms
        uniforms.picture = bound.picture
        var colour = before
        encoder.setBytes(&uniforms, length: MemoryLayout<MapFaceUniforms>.stride, index: 0)
        encoder.setBytes(&colour, length: MemoryLayout<SIMD3<Float>>.stride, index: 1)
        encoder.setBuffer(output, offset: 0, index: 2)
        let stand = try #require(bound.luma ?? bound.still)
        encoder.setTexture(bound.luma ?? stand, index: 0)
        encoder.setTexture(bound.chroma ?? stand, index: 1)
        encoder.setTexture(bound.still ?? stand, index: 2)
        encoder.dispatchThreads(
            MTLSize(width: 1, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1)
        )
        encoder.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        let value = output.contents().load(as: SIMD4<Float>.self)
        return SIMD3(value.x, value.y, value.z)
    }
}
