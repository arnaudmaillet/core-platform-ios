import AVFoundation
import CoreMedia
import Foundation

/// A clip as a phone's camera leaves it: it says where, when and with what it
/// was shot (#3099). What the tests of an upload start from, with the reading
/// that says whether any of it came through.
///
/// The position is written everywhere a file can hold one: on the film, on its
/// picture track, and as a track of timed positions, which some cameras write.
public enum ShotClip {
    /// Paris, as a phone spells it (ISO 6709).
    public static let position = "+48.8566+002.3522+035.000/"
    public static let latitude = 48.8566
    public static let longitude = 2.3522
    public static let moment = "2026-05-04T10:11:12+0200"
    static let device = "iPhone 99 Pro"

    /// Writes the clip to a file of its own: `seconds` at 30 frames a second,
    /// 160 x 120 unless told otherwise. `upright` is a phone held up: the same
    /// pixels, turned a quarter by the track's transform. `noisy` is a grain that
    /// changes on every frame: heavy at an encoder's own rate, and still
    /// something it can make lighter, which pixels wholly at random are not.
    public static func write(
        seconds: Int = 2, width: Int = 160, height: Int = 120, upright: Bool = false,
        noisy: Bool = false
    ) async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("shot-\(UUID().uuidString).mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        writer.metadata = [
            item(.quickTimeMetadataLocationISO6709, position),
            item(.quickTimeUserDataLocationISO6709, position),
            item(.quickTimeMetadataCreationDate, moment),
            item(.quickTimeMetadataMake, "Apple"),
            item(.quickTimeMetadataModel, device)
        ]
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: noisy ? [AVVideoAverageBitRateKey: 30_000_000] : [:]
        ])
        if upright {
            video.transform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: CGFloat(height), ty: 0)
        }
        video.metadata = [item(.quickTimeUserDataLocationISO6709, position)]
        let pictures = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height
        ])
        writer.add(video)
        let positions = AVAssetWriterInputMetadataAdaptor(assetWriterInput: AVAssetWriterInput(
            mediaType: .metadata, outputSettings: nil, sourceFormatHint: try timedPositionFormat()
        ))
        writer.add(positions.assetWriterInput)

        let grain = noisy ? Grain(bytes: width * height * 4 + 1_024 * height) : nil

        guard writer.startWriting() else { throw writer.error ?? VideoSynthesisError.writerUnavailable }
        writer.startSession(atSourceTime: .zero)
        let length = CMTime(value: CMTimeValue(seconds), timescale: 1)
        guard positions.append(AVTimedMetadataGroup(
            items: [item(.quickTimeMetadataLocationISO6709, position, type: timedPositionType)],
            timeRange: CMTimeRange(start: .zero, duration: length)
        )) else { throw writer.error ?? VideoSynthesisError.encodingFailed }
        positions.assetWriterInput.markAsFinished()

        for frame in 0..<(seconds * 30) {
            while !video.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(2)) }
            guard let pool = pictures.pixelBufferPool else { throw VideoSynthesisError.encodingFailed }
            var made: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
            guard let pixels = made else { throw VideoSynthesisError.encodingFailed }
            CVPixelBufferLockBaseAddress(pixels, [])
            if let grain {
                grain.fill(pixels, frame: frame)
            } else {
                paint(pixels, shade: Int32(40 + frame % 80))
            }
            CVPixelBufferUnlockBaseAddress(pixels, [])
            pictures.append(pixels, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 30))
        }
        video.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? VideoSynthesisError.encodingFailed }
        return url
    }

    /// Everything `file` says beside its picture and its sound: each metadata
    /// item of the film and of its tracks, each track of timed metadata, and
    /// each of this clip's own words found in the bytes. Empty is a file that
    /// tells nothing.
    public static func traces(in file: URL) async throws -> [String] {
        let asset = AVURLAsset(url: file)
        var found = try await asset.load(.metadata).map { "film: \(name(of: $0))" }
        for track in try await asset.load(.tracks) {
            found += try await track.load(.metadata).map { "\(track.mediaType.rawValue): \(name(of: $0))" }
            if track.mediaType == .metadata { found.append("a track of timed metadata") }
        }
        return found + words(in: try Data(contentsOf: file))
    }

    /// This clip's own words found as they are in `bytes`.
    public static func words(in bytes: Data) -> [String] {
        ["+48.8566", "2026-05-04", device].filter { bytes.range(of: Data($0.utf8)) != nil }.map { "bytes: \($0)" }
    }

    /// A mid grey with a grain of a few shades, made once: each frame takes it
    /// from another place, which costs a copy instead of a million draws.
    private struct Grain {
        private static let shift = 4_096
        private let shades: [UInt8]

        init(bytes: Int) {
            var random = [UInt8](repeating: 0, count: bytes + 64 * Self.shift)
            arc4random_buf(&random, random.count)
            shades = random.map { 112 + ($0 & 31) }
        }

        func fill(_ pixels: CVPixelBuffer, frame: Int) {
            guard let base = CVPixelBufferGetBaseAddress(pixels) else { return }
            let size = CVPixelBufferGetDataSize(pixels)
            let start = (frame * 29 % 64) * Self.shift
            shades.withUnsafeBytes { bytes in
                guard let grain = bytes.baseAddress else { return }
                memcpy(base, grain + start, min(size, bytes.count - start))
            }
        }
    }

    /// `shade` on the left half, a lighter one on the right, and the lightest
    /// along the top quarter: a picture that shows which way up it is.
    private static func paint(_ pixels: CVPixelBuffer, shade: Int32) {
        guard let base = CVPixelBufferGetBaseAddress(pixels) else { return }
        let row = CVPixelBufferGetBytesPerRow(pixels)
        let half = CVPixelBufferGetWidth(pixels) / 2 * 4
        let height = CVPixelBufferGetHeight(pixels)
        for line in 0..<height {
            let start = base + line * row
            memset(start, line < height / 4 ? shade + 120 : shade, half)
            memset(start + half, line < height / 4 ? shade + 120 : shade + 60, half)
        }
    }

    private static func name(of item: AVMetadataItem) -> String {
        item.identifier?.rawValue ?? "unnamed"
    }

    private static let timedPositionType = kCMMetadataDataType_QuickTimeMetadataLocation_ISO6709 as String

    private static func timedPositionFormat() throws -> CMFormatDescription {
        let identifier = kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier as String
        let type = kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType as String
        let language = kCMMetadataFormatDescriptionMetadataSpecificationKey_ExtendedLanguageTag as String
        let specification: [String: String] = [
            identifier: AVMetadataIdentifier.quickTimeMetadataLocationISO6709.rawValue,
            type: timedPositionType,
            language: "und"
        ]
        var format: CMFormatDescription?
        CMMetadataFormatDescriptionCreateWithMetadataSpecifications(
            allocator: nil, metadataType: kCMMetadataFormatType_Boxed,
            metadataSpecifications: [specification] as CFArray, formatDescriptionOut: &format
        )
        guard let format else { throw VideoSynthesisError.encodingFailed }
        return format
    }

    private static func item(
        _ identifier: AVMetadataIdentifier, _ value: String, type: String = kCMMetadataBaseDataType_UTF8 as String
    ) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.identifier = identifier
        item.value = value as NSString
        item.dataType = type
        item.extendedLanguageTag = "und"
        return item
    }
}
