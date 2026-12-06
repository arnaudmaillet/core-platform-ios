import Metal
import Testing
@testable import Maps

/// An icon's disc shows the map behind it, blurred (#2756, the owner on the
/// device, 2026-12-06), and the faces wear no rim: the map shows round them
/// and in the mark's cut.
@MainActor
struct MapFacesBackdropTests {
    private static func texture(
        _ device: MTLDevice, width: Int = 1320, height: Int = 2868, usage: MTLTextureUsage
    ) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false
        )
        descriptor.usage = usage
        descriptor.storageMode = .private
        return device.makeTexture(descriptor: descriptor)
    }

    /// The blur works on a quarter of the drawable per side, never empty.
    @Test func theBlurWorksOnAQuarter() {
        #expect(MapFacesBackdrop.size(width: 1320, height: 2868) == (330, 717))
        #expect(MapFacesBackdrop.size(width: 3, height: 2) == (1, 1))
    }

    /// A readable drawable is blurred into a quarter-size texture; one a
    /// shader can't read gives no backdrop, and the disc its opaque fallback.
    @Test func onlyAReadableDrawableIsBlurred() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return }
        let backdrop = MapFacesBackdrop()
        let readable = try #require(Self.texture(device, usage: [.renderTarget, .shaderRead]))
        let unreadable = try #require(Self.texture(device, usage: [.renderTarget]))
        #expect(MapFacesBackdrop.canRead(readable) && !MapFacesBackdrop.canRead(unreadable))
        let buffer = try #require(queue.makeCommandBuffer())
        #expect(!backdrop.encode(from: unreadable, commandBuffer: buffer, device: device))
        #expect(!backdrop.encode(from: nil, commandBuffer: buffer, device: device))
        #expect(backdrop.encode(from: readable, commandBuffer: buffer, device: device))
        buffer.commit()
        buffer.waitUntilCompleted()
        let blurred = try #require(backdrop.texture)
        #expect(blurred.width == 330 && blurred.height == 717 && blurred.pixelFormat == .bgra8Unorm)
        backdrop.drop()
        #expect(backdrop.texture == nil)
    }

    /// The shader lays an icon on the blurred map leaning a quarter of the
    /// way to the appearance's ground, and draws no rim.
    @Test func theShaderFrostsTheDiscAndDrawsNoRim() {
        let source = MapFacesShaders.source
        #expect(MapFacesBackdrop.tint == 0.25)
        #expect(source.contains("kBackdropTint = \(MapFacesBackdrop.tint)"))
        #expect(source.contains("texture2d<float> backdrop [[texture(2)]]"))
        #expect(!source.contains("mix(rim, picture, inside)"), "the rim is drawn again")
    }
}
