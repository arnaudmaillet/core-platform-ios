import CoreGraphics
import QuartzCore

/// The heard face's picture as another is heard (#2950, the owner's device
/// 2026-12-15: at each change the leaving face dropped from its live frame to
/// its cover and the arriving one showed its cover, then jumped to the live
/// video — a flash at both ends). A cover is one frame of the clip, often
/// far from the one playing: the swap read as the picture changing, not as
/// the same picture stopping or starting.
///
/// - **The face that stops being heard freezes on the frame it showed**: a
///   still taken from the live player at that moment
///   (`MapFacesLive.snapshot`), drawn into its cell in place of its cover
///   and first in the atlas's line, so the next frame shows it where the
///   live picture was. Its sheet stands still: the frozen frame stays while
///   the face is on the screen. Evicted from the atlas (off the screen long
///   enough), the face shows its cover again; dressed for another post, it
///   forgets the still.
/// - **The face that becomes heard keeps what it shows** — its cover, its
///   sharp cover (#2811) or its frozen still — until its clip's first frame
///   is ready, then the frame cross-fades in over `crossFade`, never cut in.
///   A face hidden under the hero's card (#2805: the card flies the live
///   picture home) takes it whole at once.
/// - **The halo and its drop keep their timing** (#2792, #2922): nothing
///   here waits for them, nor they for it.
///
/// Pure: the scene keeps one (`MapFacesScene+Heard`).
struct MapHeardPicture {
    /// How long the clip's first frame takes to show over the still.
    static let crossFade: CFTimeInterval = 0.18

    /// A face's frozen still: its atlas key, the picture, and the post it
    /// was taken of.
    struct Frozen {
        let key: String
        let image: CGImage
        let post: String?
    }

    /// When the heard face's frame began to show; nil before its first.
    private(set) var fadeStart: CFTimeInterval?
    /// The faces showing a frozen still, by face.
    private(set) var frozen: [String: Frozen] = [:]
    /// Each face's post, as last dressed: a still is its post's only.
    private var posts: [String: String] = [:]
    private var stills = 0

    // MARK: - The arriving face

    /// Another face is heard, or none: its frame has not shown yet.
    mutating func heardChanged() {
        fadeStart = nil
    }

    /// The heard face's first frame is ready and drawn from `now` on;
    /// `instant`, it shows whole at once.
    mutating func frameShown(at now: CFTimeInterval, instant: Bool) {
        guard fadeStart == nil else { return }
        fadeStart = instant ? -.infinity : now
    }

    /// A hero's card covers the face (#3003): a frame shown takes it whole
    /// now, the cross-fade cut short where no one sees it.
    mutating func showWhole() {
        guard fadeStart != nil else { return }
        fadeStart = -.infinity
    }

    /// How much of the frame shows over what the face showed before, 0…1,
    /// eased: none before the frame is ready, whole `crossFade` after.
    func share(at now: CFTimeInterval) -> Float {
        guard let fadeStart else { return 0 }
        guard fadeStart.isFinite else { return 1 }
        let unit = min(max((now - fadeStart) / Self.crossFade, 0), 1)
        return Float(unit * unit * (3 - 2 * unit))
    }

    /// Whether the cross-fade still runs: frames wanted.
    func isFading(at now: CFTimeInterval) -> Bool {
        fadeStart != nil && share(at: now) < 1
    }

    // MARK: - The leaving face

    /// `id` freezes on `image`: the atlas key its still is drawn under.
    mutating func freeze(_ id: String, on image: CGImage) -> String {
        stills += 1
        let key = "still:\(id)#\(stills)"
        frozen[id] = Frozen(key: key, image: image, post: posts[id])
        whole.removeAll { $0 == id }
        whole.append(id)
        if whole.count > Self.wholeStills {
            let oldest = whole.removeFirst()
            if let still = frozen[oldest], let small = Self.reduced(still.image) {
                frozen[oldest] = Frozen(key: still.key, image: small, post: still.post)
            }
        }
        return key
    }

    /// The faces whose still is kept at the size it was heard at, the oldest
    /// first (#3128).
    private var whole: [String] = []
    /// How many. A still is over a megabyte, and its face keeps it as long as
    /// it is on the map: a viewer who listens around a view for a while held
    /// one per face. An older one is kept at the size its face shows it
    /// (`MapFacesAtlas.cell`), which is all a hero's card starts from.
    static let wholeStills = 4

    /// `image`, its short side an atlas cell's; nil when it cannot be drawn.
    static func reduced(_ image: CGImage) -> CGImage? {
        let scale = Double(MapFacesAtlas.cell) / Double(max(min(image.width, image.height), 1))
        guard scale < 1, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return image }
        let width = Int((Double(image.width) * scale).rounded()), height = Int((Double(image.height) * scale).rounded())
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    #if DEBUG || LOAD_SUITE
    /// The bytes the stills hold (#3128).
    var heldBytes: Int { frozen.values.reduce(0) { $0 + $1.image.bytesPerRow * $1.image.height } }
    #endif

    /// Whether `id` shows a frozen still.
    func isFrozen(_ id: String) -> Bool { frozen[id] != nil }

    /// `id`'s still is gone — evicted, never drawn, or its face removed;
    /// with `key`, only if it is that one.
    mutating func forget(_ id: String, key: String? = nil) {
        guard let still = frozen[id], key == nil || still.key == key else { return }
        letGo(id)
    }

    /// `id` is dressed for `post`: true when that drops a still taken of
    /// another post.
    mutating func dress(_ id: String, post: String?) -> Bool {
        posts[id] = post
        guard let still = frozen[id], still.post != post else { return false }
        letGo(id)
        return true
    }

    /// `id` left the map: nothing of it is kept.
    mutating func remove(_ id: String) {
        letGo(id)
        posts[id] = nil
    }

    private mutating func letGo(_ id: String) {
        frozen[id] = nil
        whole.removeAll { $0 == id }
    }

    // MARK: - The live path

    /// The face the live path draws on (#2769), and whether it shows its
    /// sharp cover (#2811) under the frame: the heard face once its frame
    /// is ready; else the face whose sharp cover is loaded. A frozen face
    /// never shows that cover: its still is the picture it had, and the
    /// frame cross-fades in over it. Pure.
    static func liveFace(
        heard: String?, hasFrame: Bool, still: String?, isFrozen: (String) -> Bool
    ) -> (id: String?, drawsStill: Bool) {
        if hasFrame, let heard { return (heard, still == heard && !isFrozen(heard)) }
        guard let still, !isFrozen(still) else { return (nil, false) }
        return (still, true)
    }
}
