import Metal
import MetalPerformanceShaders
import UIKit

/// The map behind the faces, blurred (#2756, the owner on the device,
/// 2026-12-06): an icon's disc shows the map frosted, tinted a quarter of
/// the way to the appearance's ground (white in light mode, near-black in
/// dark), instead of an opaque disc. An icon's face wears no rim: around it
/// and in its mark's cut the map itself shows, sharp. A cover's, an
/// avatar's and a name's keep theirs (the owner, the same day).
///
/// Each frame the faces draw, the drawable so far — tiles, roads, labels;
/// the faces' layer is the very top — is scaled down to a quarter and
/// blurred (Metal Performance Shaders) on the frame's own command buffer,
/// before the faces' pass samples it at each pixel's screen position.
///
/// ⚠️ MAPBOX'S DRAWABLE IS `framebufferOnly` BY DEFAULT: no shader may read
/// it, and the blur gets nothing. `makeReadable(in:)` turns that off on the
/// map's `CAMetalLayer` when the faces' layer is installed (PLATFORM_TRAPS).
/// Should the drawable stay unreadable, the disc falls back to its opaque
/// light grey and nothing else changes.
final class MapFacesBackdrop {
    /// The blur works on a drawable this many times smaller per side.
    static let downscale = 4
    /// The blur's radius, in the small texture's pixels.
    static let sigma: Float = 5
    /// How far the disc's frost leans to the appearance's ground (the
    /// owner, 2026-12-06: "met le flou a 25%").
    static let tint: Float = 0.25

    /// The blurred map, valid for the frame `encode` last said yes to.
    private(set) var texture: MTLTexture?
    private var small: MTLTexture?
    private var scaler: MPSImageBilinearScale?
    private var blur: MPSImageGaussianBlur?

    /// The small texture's size for a drawable of `width` × `height`.
    static func size(width: Int, height: Int) -> (width: Int, height: Int) {
        (max(width / downscale, 1), max(height / downscale, 1))
    }

    /// Whether a shader can read `texture`: not `framebufferOnly`, one
    /// sample, readable.
    static func canRead(_ texture: MTLTexture) -> Bool {
        !texture.isFramebufferOnly && texture.sampleCount == 1 && texture.usage.contains(.shaderRead)
    }

    /// Lets the faces read the map's drawable: every `CAMetalLayer` under
    /// `view` (the map view's own) stops being framebuffer-only.
    @MainActor
    static func makeReadable(in view: UIView) {
        if let layer = view.layer as? CAMetalLayer, layer.framebufferOnly { layer.framebufferOnly = false }
        view.subviews.forEach(makeReadable(in:))
    }

    /// Encodes `source`'s blur on `commandBuffer`: true when `texture` holds
    /// it, false when `source` can't be read (the disc's opaque fallback).
    func encode(from source: MTLTexture?, commandBuffer: MTLCommandBuffer, device: MTLDevice) -> Bool {
        guard let source, Self.canRead(source) else { return false }
        let size = Self.size(width: source.width, height: source.height)
        if small?.width != size.width || small?.height != size.height || small?.pixelFormat != source.pixelFormat {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: source.pixelFormat, width: size.width, height: size.height, mipmapped: false
            )
            descriptor.usage = [.shaderRead, .shaderWrite]
            descriptor.storageMode = .private
            small = device.makeTexture(descriptor: descriptor)
            texture = device.makeTexture(descriptor: descriptor)
        }
        if scaler == nil { scaler = MPSImageBilinearScale(device: device) }
        if blur == nil { blur = MPSImageGaussianBlur(device: device, sigma: Self.sigma) }
        guard let small, let texture, let scaler, let blur else { return false }
        scaler.encode(commandBuffer: commandBuffer, sourceTexture: source, destinationTexture: small)
        blur.encode(commandBuffer: commandBuffer, sourceTexture: small, destinationTexture: texture)
        return true
    }

    /// Lets the textures and kernels go (the layer's rendering ended).
    func drop() {
        texture = nil
        small = nil
        scaler = nil
        blur = nil
    }
}
