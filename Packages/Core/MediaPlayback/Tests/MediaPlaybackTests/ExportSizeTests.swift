import AVFoundation
import CoreGraphics
import Foundation
import MediaPlaybackFixtures
import Testing
import UIKit
@testable import MediaPlayback

/// Videos go out at up to 1080p, upright or landscape, on every route (#3114).
@Suite(.serialized, .exclusiveMediaWork)
struct ExportSizeTests {
    /// What was shot, its longer side first, and what is published.
    struct Size: Sendable, CustomTestStringConvertible {
        let shot: (long: Int, short: Int)
        let published: (long: Int, short: Int)
        let upright: Bool

        var testDescription: String { "\(shot.long)x\(shot.short) \(upright ? "upright" : "landscape")" }

        static let all: [Size] = [false, true].flatMap { upright in
            [
                Size(shot: (3_840, 2_160), published: (1_920, 1_080), upright: upright),
                Size(shot: (1_920, 1_080), published: (1_920, 1_080), upright: upright),
                Size(shot: (1_280, 720), published: (1_280, 720), upright: upright)
            ]
        }
    }

    /// The four ways a file is made: as shot, by a range, by a composition with
    /// nothing drawn, and drawn frame by frame.
    @Test(arguments: Size.all)
    func aClipIsPublishedAtUpTo1080p(_ size: Size) async throws {
        let clip = try await ShotClip.write(
            seconds: 1, width: size.shot.long, height: size.shot.short, upright: size.upright
        )
        defer { try? FileManager.default.removeItem(at: clip) }
        let halves = [VideoExportSegment(start: 0, end: 0.4), VideoExportSegment(start: 0.5, end: 0.9)]
        let plans: [(String, VideoExportPlan)] = [
            ("untouched", VideoExportPlan(sourceURL: clip)),
            ("trimmed", VideoExportPlan(sourceURL: clip, timeRange: 0.2...0.8)),
            ("cut", VideoExportPlan(sourceURL: clip, segments: halves)),
            ("drawn", VideoExportPlan(sourceURL: clip, finish: FrameFinish(look: FrameLook(preset: .mono))))
        ]
        let width = size.upright ? size.published.short : size.published.long
        let height = size.upright ? size.published.long : size.published.short

        for (route, plan) in plans {
            let exported = try await VideoExporter().exportAnswering(plan)
            #expect(exported.pixelWidth == width && exported.pixelHeight == height,
                    "\(route): \(exported.pixelWidth)x\(exported.pixelHeight)")
            guard route == "untouched" else { continue }
            let poster = try #require(await VideoExporter().posterImage(for: exported))
            #expect(poster.cgImage?.width == width && poster.cgImage?.height == height,
                    "the poster is \(poster.size)")
        }
    }

    /// A crop is capped on what it keeps, and on both its sides: the square out
    /// of an upright 4K clip is 1080 wide, and so is the 4:5.
    @Test(arguments: [(CGFloat(0.5625), 1_080), (CGFloat(0.703125), 1_350)])
    func aCropOutOf4KIs1080Wide(kept: CGFloat, height: Int) async throws {
        let clip = try await ShotClip.write(seconds: 1, width: 3_840, height: 2_160, upright: true)
        defer { try? FileManager.default.removeItem(at: clip) }
        let crop = FrameCrop(rect: CGRect(x: 0, y: (1 - kept) / 2, width: 1, height: kept))

        let exported = try await VideoExporter().exportAnswering(
            VideoExportPlan(sourceURL: clip, finish: FrameFinish(crop: crop))
        )

        #expect(exported.pixelWidth == 1_080 && exported.pixelHeight == height,
                "\(exported.pixelWidth)x\(exported.pixelHeight)")
    }

    /// ⚠️ **WHAT IS WATCHED IN THE EDITOR IS WHAT IS PUBLISHED.** The editor plays
    /// its canvas at 1280 on the longer side and the file is written at 1920:
    /// the crop, the look, its effect and the words land on the same places, at
    /// the same share of the picture. Both are read at one small size and
    /// compared pixel by pixel.
    @Test(arguments: [false, true])
    func thePublishedPictureIsTheEditorsAtItsNewSize(upright: Bool) async throws {
        let clip = try await ShotClip.write(seconds: 1, width: 3_840, height: 2_160, upright: upright)
        defer { try? FileManager.default.removeItem(at: clip) }
        var dials = LookAdjustments()
        dials.contrast = 0.3
        dials.vignette = 0.8
        let words = FrameOverlay(
            content: .text(TextOverlay(text: "1080", colour: .black, background: .box)),
            placement: OverlayPlacement(centre: CGPoint(x: 0.4, y: 0.65), scale: 3, rotation: 0.3)
        )
        let finish = FrameFinish(
            crop: FrameCrop(rect: CGRect(x: 0.1, y: 0.05, width: 0.8, height: 0.8)),
            look: FrameLook(adjustments: dials, effect: LookEffect(kind: .pixellate, intensity: 0.6)),
            overlays: [words]
        )

        let watched = try await VideoExporter.arrangement(
            of: AVURLAsset(url: clip), cut: [], orientation: .always,
            longestSide: VideoPlaybackController.previewLongestSide, finish: finish
        )
        let exported = try await VideoExporter().exportAnswering(VideoExportPlan(sourceURL: clip, finish: finish))
        let canvas = try await Self.picture(of: watched.asset, composition: watched.videoComposition)
        let published = try await Self.picture(of: AVURLAsset(url: exported.fileURL), composition: nil)

        #expect(max(canvas.width, canvas.height) == 1_280, "guard: the canvas is \(canvas.width)x\(canvas.height)")
        #expect(max(published.width, published.height) > 1_280, "guard: the file is larger than the canvas")
        let apart = try Self.difference(canvas, published)
        #expect(apart.mean < 3, "the two pictures are \(apart.mean) of 255 apart")
        #expect(apart.share < 0.03, "\(apart.share) of the picture is not the same")
        // The witness: without the words the same reading tells them apart.
        let bare = FrameFinish(crop: finish.crop, look: finish.look)
        let without = try await VideoExporter.arrangement(
            of: AVURLAsset(url: clip), cut: [], orientation: .always,
            longestSide: VideoPlaybackController.previewLongestSide, finish: bare
        )
        let wordless = try await Self.picture(of: without.asset, composition: without.videoComposition)
        #expect(try Self.difference(wordless, published).share > 0.03, "guard: the reading sees the words")
    }

    private static func picture(of asset: AVAsset, composition: AVVideoComposition?) async throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.videoComposition = composition
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        return try await generator.image(at: CMTime(value: 1, timescale: 2)).image
    }

    /// How far two pictures are apart once each is drawn 96 pixels square: the
    /// mean, out of 255, and the share of the picture more than 24 apart.
    private static func difference(_ one: CGImage, _ other: CGImage) throws -> (mean: Double, share: Double) {
        let first = try greys(one)
        let second = try greys(other)
        let gaps = zip(first, second).map { abs(Int($0) - Int($1)) }
        let total = Double(gaps.count)
        return (Double(gaps.reduce(0, +)) / total, Double(gaps.filter { $0 > 24 }.count) / total)
    }

    private static func greys(_ image: CGImage) throws -> [UInt8] {
        let side = 96
        var pixels = [UInt8](repeating: 0, count: side * side)
        let context = try #require(CGContext(
            data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ))
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        return pixels
    }
}
