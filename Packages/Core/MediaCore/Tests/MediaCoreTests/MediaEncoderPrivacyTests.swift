import CoreGraphics
import Foundation
import ImageIO
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import MediaCore

/// A photo leaves the phone without saying where, when or with what it was
/// taken (#3099). `MediaEncoder` draws the picture again, so nothing of the
/// file it came from is copied; every photo, poster and message picture the
/// app uploads goes through it.
struct MediaEncoderPrivacyTests {
    private static let words = ["2026:05:04", "iPhone 99 Pro", "Rue de Rivoli"]

    /// A JPEG as a phone's camera writes it, `side` pixels wide.
    private static func shot(side: Int) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: side, height: side / 2, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: 0.2, green: 0.6, blue: 0.4, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: side, height: side / 2))
        let picture = try #require(context.makeImage())
        let place: [CFString: Any] = [
            kCGImagePropertyGPSLatitude: 48.8566, kCGImagePropertyGPSLatitudeRef: "N",
            kCGImagePropertyGPSLongitude: 2.3522, kCGImagePropertyGPSLongitudeRef: "E"
        ]
        let properties: [CFString: Any] = [
            kCGImagePropertyGPSDictionary: place,
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: words[0] + " 10:11:12"],
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFMake: "Apple", kCGImagePropertyTIFFModel: words[1]
            ],
            kCGImagePropertyIPTCDictionary: [kCGImagePropertyIPTCSubLocation: words[2]]
        ]
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(
            data, UTType.jpeg.identifier as CFString, 1, nil
        ))
        CGImageDestinationAddImage(destination, picture, properties as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    /// What `data` says beside its picture.
    private static func traces(in data: Data) throws -> [String] {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        var found: [String] = []
        if properties[kCGImagePropertyGPSDictionary] != nil { found.append("a position") }
        if properties[kCGImagePropertyIPTCDictionary] != nil { found.append("a caption record") }
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        if exif[kCGImagePropertyExifDateTimeOriginal] != nil { found.append("a date") }
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        if tiff[kCGImagePropertyTIFFModel] != nil { found.append("a device") }
        return found + words.filter { data.range(of: Data($0.utf8)) != nil }
    }

    /// Both ways through the encoder: a picture kept at its size, and one
    /// brought down to the largest side it allows.
    @Test(arguments: [600, 2_400])
    func aPhotoWithAPositionIsEncodedWithoutIt(side: Int) throws {
        let shot = try Self.shot(side: side)
        let told = try Self.traces(in: shot)
        #expect(told.count == 7, "guard: the photo says all of it: \(told)")
        let picked = try #require(UIImage(data: shot))

        let encoded = try MediaEncoder().encode(picked)

        #expect(encoded.pixelWidth == min(side, MediaEncoder.defaultMaxDimension))
        let traces = try Self.traces(in: encoded.data)
        #expect(traces.isEmpty, "\(traces)")
    }
}
