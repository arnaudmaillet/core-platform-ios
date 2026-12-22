import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A post's photograph on its way to the photo library (#3111).
///
/// ⚠️ **ALWAYS DRAWN AGAIN, SO NOTHING OF THE FILE'S OWN CAN TRAVEL.** A picture
/// a server hands over may still carry where it was shot (#3099). Only its
/// pixels are read here, at their full size, upright; the new file is written
/// with no property but its quality.
enum SavedPicture {
    static let quality = 0.95

    static func encoded(_ data: Data, credit: MediaCredit?) throws -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let upright = Self.upright(source) else { throw MediaSaveError.unreadable }
        let size = CGSize(width: upright.width, height: upright.height)
        let drawn: CGImage
        if let mark = credit?.mark(on: size) {
            let marked = OverlayRasterizer.composite(
                [mark.overlay], over: CIImage(cgImage: upright), time: 0, artwork: mark.artwork
            )
            let space = colourSpace(of: upright)
            guard let rendered = EditingRenderContext.shared.createCGImage(
                marked, from: CGRect(origin: .zero, size: size), format: .RGBA8, colorSpace: space
            ) else { throw MediaSaveError.unreadable }
            drawn = rendered
        } else {
            drawn = upright
        }
        return try jpeg(drawn)
    }

    /// The picture at its full size, turned the way it is meant to be seen.
    private static func upright(_ source: CGImageSource) -> CGImage? {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let width = properties?[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = properties?[kCGImagePropertyPixelHeight] as? Int ?? 0
        guard width > 0, height > 0 else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height)
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// The picture's own space, so a wide-colour photograph stays wide; sRGB
    /// for a grey or a CMYK one, which the render cannot be written in.
    private static func colourSpace(of image: CGImage) -> CGColorSpace {
        if let own = image.colorSpace, own.model == .rgb, own.supportsOutput { return own }
        return CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    }

    private static func jpeg(_ image: CGImage) throws -> Data {
        let written = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            written, UTType.jpeg.identifier as CFString, 1, nil
        ) else { throw MediaSaveError.unreadable }
        let options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw MediaSaveError.unreadable }
        return written as Data
    }
}
