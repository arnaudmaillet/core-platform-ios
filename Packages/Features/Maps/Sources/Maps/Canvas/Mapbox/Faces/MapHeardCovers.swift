import CacheKit
import CoreGraphics
import CoreVideo
import Foundation
import MediaCore

/// The heard face's sharp cover (#2811, `-map-heard-media-large`): a media
/// a third of the screen wide needs ~400 × 500 px on a 3x screen, and the
/// faces' atlas holds 144 px cells. The face wearing the halo — the first of
/// the three — loads its post's cover (the pin's URL: the feed's poster of
/// the same post) at `bucket`, and the scene draws it through the live
/// picture's path (`MapFacesLive.setStill`) till the clip's first frame
/// takes over. The other two, and the posts a step may land on next, are
/// fetched ahead at the same size, so the next heard face is sharp at once.
@MainActor
final class MapHeardCovers {
    /// The size the covers are decoded at: its short side covers the heard
    /// face's short side (134 pt × 3 ≈ 402 px).
    static let bucket = ImageBucket.px512

    /// Loads `url` at `bucket` and `priority`; nil on failure.
    typealias Load = @Sendable (URL, ImageBucket, CacheFillPriority) async -> CGImage?

    private let load: Load
    /// The face whose cover is loading or shown, and its URL.
    private(set) var current: (id: String, url: URL)?
    private var task: Task<Void, Never>?
    /// The URLs fetched ahead, in order (tests read it).
    private(set) var prefetched: [URL] = []
    private var prefetchedSet = Set<URL>()

    init(load: @escaping Load) {
        self.load = load
    }

    convenience init(pipeline: ImagePipeline) {
        self.init { url, bucket, priority in
            (try? await pipeline.image(for: url, size: bucket, priority: priority))?.cgImage
        }
    }

    /// The heard face is `first` now (nil: none, or not a media), and
    /// `ahead` the covers worth having ready. `show` gets the face's cover
    /// as a frame the live path draws, or nil when it has none any more.
    func update(
        first: (id: String, url: URL)?, ahead: [URL],
        show: @escaping @MainActor (String?, CVPixelBuffer?) -> Void
    ) {
        for url in ahead where !prefetchedSet.contains(url) && url != first?.url {
            prefetchedSet.insert(url)
            prefetched.append(url)
            let load = load
            Task { _ = await load(url, Self.bucket, .next) }
        }
        guard first?.id != current?.id || first?.url != current?.url else { return }
        task?.cancel()
        current = first
        guard let first else {
            task = nil
            show(nil, nil)
            return
        }
        let load = load
        task = Task { [weak self] in
            guard let image = await load(first.url, Self.bucket, .visible), !Task.isCancelled else { return }
            let made = await Task.detached(priority: .userInitiated) { Made(buffer: Self.frame(of: image)) }.value
            guard !Task.isCancelled, let self, self.current?.id == first.id else { return }
            show(first.id, made.buffer)
        }
    }

    /// A frame made off the main thread, handed over once: nothing else
    /// holds it.
    private struct Made: @unchecked Sendable {
        let buffer: CVPixelBuffer?
    }

    /// `image` as a BGRA frame the live path wraps with no copy (Metal and
    /// IOSurface compatible); nil if one could not be made. Pure.
    nonisolated static func frame(of image: CGImage) -> CVPixelBuffer? {
        let width = image.width, height = image.height
        guard width > 0, height > 0 else { return nil }
        let attributes: [CFString: Any] = [
            kCVPixelBufferMetalCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [CFString: Any](),
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
        ]
        var made: CVPixelBuffer?
        guard CVPixelBufferCreate(
            nil, width, height, kCVPixelFormatType_32BGRA, attributes as CFDictionary, &made
        ) == kCVReturnSuccess, let buffer = made else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return buffer
    }
}
