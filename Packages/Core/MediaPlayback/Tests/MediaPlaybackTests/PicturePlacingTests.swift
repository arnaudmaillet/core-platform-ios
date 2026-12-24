import AVFoundation
import Testing
import UIKit
@testable import MediaPlayback

/// THE PICTURE IS AT ITS PLACE ON ITS FIRST FRAME (#3148): a clip that follows
/// one of another shape on a reused surface never slides or grows there.
///
/// `AVSampleBufferDisplayLayer` animates its own content for 0.25 s when its
/// gravity changes (`placePicture`). Nothing here reads its private layers:
/// whatever the layer hosts beside the surface's own views carries no
/// animation once a change is made.
@MainActor
@Suite(.enabled(if: VideoRenderFlags.usesSampleBufferLayer, "the player layer has no such content"))
struct PicturePlacingTests {
    private nonisolated static let landscape = CGSize(width: 320, height: 180)
    private nonisolated static let portrait = CGSize(width: 180, height: 320)
    private nonisolated static let square = CGSize(width: 200, height: 200)

    /// The page's order: the clip shown, the next one's gravity, its first
    /// frame, its framing — and the page recycled once more.
    @Test(arguments: [
        (landscape, portrait), (portrait, landscape), (square, portrait), (landscape, square),
    ])
    func aClipOfAnotherShapeIsPlacedAtOnce(_ before: CGSize, _ after: CGSize) throws {
        let (view, window) = try surface()
        view.videoGravity = .resizeAspect
        #expect(view.enqueue(try frame(before)))
        settle(view)

        view.videoGravity = .resizeAspectFill
        #expect(moving(view).isEmpty, "taken for \(after): \(moving(view))")
        #expect(view.enqueue(try frame(after)))
        #expect(moving(view).isEmpty, "the first frame of \(after): \(moving(view))")
        view.videoGravity = .resizeAspect
        #expect(moving(view).isEmpty, "framed for \(after): \(moving(view))")
        settle(view)
        #expect(moving(view).isEmpty, "laid out for \(after): \(moving(view))")
        // ⚠️ No frame after the flush: the layer takes none for a while.
        view.flushPendingSamples()
        view.videoGravity = .resizeAspectFill
        #expect(moving(view).isEmpty, "recycled after \(after): \(moving(view))")
        withExtendedLifetime(window) {}
    }

    @Test func aNewSizePlacesThePictureAtOnce() throws {
        let (view, window) = try surface()
        #expect(view.enqueue(try frame(Self.landscape)))
        settle(view)
        view.frame = CGRect(x: 0, y: 0, width: 200, height: 200)
        settle(view)
        #expect(moving(view).isEmpty, "\(moving(view))")
        withExtendedLifetime(window) {}
    }

    /// Only the layer's own picture is concerned: the poster fading over it
    /// goes on.
    @Test func thePostersFadeIsLeftAlone() throws {
        let (view, window) = try surface()
        view.setPoster(UIImage(systemName: "star"))
        view.posterView.layer.add(CABasicAnimation(keyPath: "position"), forKey: "position")
        view.videoGravity = .resizeAspect
        #expect(view.posterView.layer.animation(forKey: "position") != nil)
        withExtendedLifetime(window) {}
    }

    // MARK: - The surface

    private func surface() throws -> (VideoRenderView, UIWindow) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let view = VideoRenderView()
        try #require(view.sampleBufferLayer != nil, "the default backing")
        view.frame = window.bounds
        window.addSubview(view)
        window.isHidden = false
        settle(view)
        return (view, window)
    }

    private func settle(_ view: VideoRenderView) {
        view.setNeedsLayout()
        view.layoutIfNeeded()
        CATransaction.flush()
    }

    /// The animations on what the layer hosts itself.
    private func moving(_ view: VideoRenderView) -> [String] {
        (view.layer.sublayers ?? []).filter { !($0.delegate is UIView) }.flatMap { $0.animationKeys() ?? [] }
    }

    /// A decoded frame of `size`, shown as soon as it is enqueued.
    private func frame(_ size: CGSize) throws -> CMSampleBuffer {
        var pixels: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [String: Any]()] as CFDictionary
        CVPixelBufferCreate(
            nil, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA, attributes, &pixels
        )
        let buffer = try #require(pixels)
        let format = try CMVideoFormatDescription(imageBuffer: buffer)
        let sample = try CMSampleBuffer(
            imageBuffer: buffer, formatDescription: format,
            sampleTiming: CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
        )
        sample.sampleAttachments[0][.displayImmediately] = true
        return sample
    }
}
