import CoreGraphics
import Foundation
import MediaCore
import Metal
import QuartzCore

/// The top three's sprite sheets on the GPU (#2637; the faces' default since
/// #2645): the post's baked preview sheet (`previewSheetID`; only the heard
/// face holds a player, #2769), its frames in a texture page the
/// shader picks from by time (`MapFaceSheetCode`). No player, no view.
///
/// - **One slot a sheet**, `slots` of them in one texture array: three for
///   the three and a spare. A face that leaves the three stops touching its
///   slot and keeps it until a newcomer needs one: the least recently drawn
///   goes, never one a frame in flight may still read (`MapFacesCellTable`'s
///   guard), and a face that comes back finds its sheet still up.
/// - **A slot is a grid** of `columns` × `rows` square cells of `cell` px:
///   each frame is the centre of the sheet's frame at its face's shape
///   (#2785: square, 4:5 or 5:4, drawn stretched into the square cell — the
///   shader fills the face from it, as a cover's cell), gutter left out, at
///   the sheet's own resolution (`resolution`). A sheet with more frames
///   than a slot holds is sampled evenly.
/// - **Drawn off the main thread** (`pixels(of:)`), **uploaded one row of
///   cells a frame** inside the custom layer's `render` — about the
///   atlas's four cells' bytes (`MapFacesAtlas.uploadsPerFrame`). A slot is
///   drawn by no instance until its last row is up.
/// - **Made only when asked** (`isEnabled`, which the faces' canvas turns on):
///   until then, no texture.
final class MapFacesSheets: @unchecked Sendable {
    static let cell = 168
    static let columns = 6
    static let rows = 4
    static let slots = 4
    static var framesPerSlot: Int { columns * rows }
    static var width: Int { cell * columns }
    static var height: Int { cell * rows }
    /// How far the clock runs before it wraps, in seconds: a float keeps a
    /// 0.25 ms step there.
    static let clockPeriod = 3_600.0

    /// The texture's frame grid, as the shader reads it (`clock.yzw`).
    static var gridUniforms: SIMD3<Float> {
        SIMD3(1 / Float(columns), 1 / Float(rows), Float(columns))
    }

    /// One sheet, drawn into a slot's grid.
    struct Drawn: Sendable {
        let pixels: Data
        let frames: Int
        /// Frames per second, after any sampling.
        let rate: Float
        /// The source frame's pixels, short side, gutter left out.
        let sourceSide: Int
    }

    /// A slot whose sheet is on the GPU.
    struct Ready: Equatable {
        let frames: Int
        let rate: Float
        let sourceSide: Int
    }

    private struct Pending {
        let slot: Int
        let generation: Int
        let drawn: Drawn
        var rowsUp = 0
    }

    private let lock = NSLock()
    private var pending: [Pending] = []
    private let queue = DispatchQueue(label: "map-faces-sheets", qos: .userInitiated)

    // Main thread only.
    var isEnabled = false
    private(set) var texture: MTLTexture?
    private var table = MapFacesCellTable(capacity: MapFacesSheets.slots)
    private var generations = [Int](repeating: 0, count: MapFacesSheets.slots)
    private(set) var ready: [Int: Ready] = [:]
    private(set) var uploadedRows = 0

    func makeTexture(device: MTLDevice) {
        guard isEnabled, texture == nil else { return }
        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type2DArray
        descriptor.pixelFormat = .rgba8Unorm
        descriptor.width = Self.width
        descriptor.height = Self.height
        descriptor.arrayLength = Self.slots
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        texture = device.makeTexture(descriptor: descriptor)
        texture?.label = "map-faces-sheets"
    }

    /// The texture went with the rendering: every sheet is drawn again.
    func dropTexture() {
        texture = nil
        ready.removeAll()
        table = MapFacesCellTable(capacity: Self.slots)
        for slot in generations.indices { generations[slot] += 1 }
        lock.lock()
        pending.removeAll()
        lock.unlock()
    }

    var hasPending: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !pending.isEmpty
    }

    /// The slot `key` is drawn in, its sheet drawn on a background queue
    /// when the key is new. Nil while every slot is in use.
    func slot(for key: String, frame: Int, draw: @escaping @Sendable () -> Drawn?) -> Int? {
        if let slot = table.cell(of: key) {
            table.touch(slot, frame: frame)
            return slot
        }
        guard let (slot, _) = table.allocate(key, frame: frame) else { return nil }
        ready[slot] = nil
        generations[slot] += 1
        let generation = generations[slot]
        queue.async { [self] in
            guard let drawn = draw() else { return }
            lock.lock()
            pending.append(Pending(slot: slot, generation: generation, drawn: drawn))
            lock.unlock()
        }
        return slot
    }

    func existingSlot(for key: String) -> Int? { table.cell(of: key) }

    func key(of slot: Int) -> String? { table.key(of: slot) }

    func touch(_ slot: Int, frame: Int) { table.touch(slot, frame: frame) }

    /// Uploads one row of cells of the oldest sheet on its way; returns the
    /// slot it finished, if any.
    func upload() -> Int? {
        guard let texture else { return nil }
        lock.lock()
        guard var item = pending.first else {
            lock.unlock()
            return nil
        }
        lock.unlock()
        guard item.generation == generations[item.slot] else {
            lock.lock()
            pending.removeFirst()
            lock.unlock()
            return nil
        }
        let row = item.rowsUp
        let bytesPerRow = Self.width * 4
        let band = Self.cell * bytesPerRow
        item.drawn.pixels.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            texture.replace(
                region: MTLRegionMake2D(0, row * Self.cell, Self.width, Self.cell), mipmapLevel: 0,
                slice: item.slot, withBytes: base + row * band, bytesPerRow: bytesPerRow, bytesPerImage: band
            )
        }
        uploadedRows += 1
        item.rowsUp += 1
        let rowsNeeded = (item.drawn.frames + Self.columns - 1) / Self.columns
        lock.lock()
        defer { lock.unlock() }
        guard item.rowsUp >= rowsNeeded else {
            pending[0] = item
            return nil
        }
        pending.removeFirst()
        ready[item.slot] = Ready(frames: item.drawn.frames, rate: item.drawn.rate, sourceSide: item.drawn.sourceSide)
        return item.slot
    }

    // MARK: - Drawing

    /// `sheet`'s frames, each the centre of its frame at `ratio` (width over
    /// height, #2785; gutter left out), in a slot's grid, row-major from the
    /// top. Any thread.
    static func pixels(of sheet: AnimatedIconSheet, ratio: Double = 1) -> Drawn? {
        guard let source = sheet.sheet.cgImage, sheet.frameCount > 0, sheet.frameDuration > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let picked = sampledFrames(count: sheet.frameCount, capacity: framesPerSlot)
        guard let first = sheet.frameRects.first else { return nil }
        let sourceSide = Int(min(first.width * CGFloat(source.width), first.height * CGFloat(source.height)))
        // The sheet decoded once, then cropped frame by frame: a lazily
        // decoded image would decode again for every crop.
        guard let decoded = decode(source, space: space) else { return nil }
        var data = Data(count: width * height * 4)
        let drawn = data.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(
                data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .high
            for (position, index) in picked.steps.enumerated() where index < sheet.frameRects.count {
                guard let frame = decoded.cropping(
                    to: crop(in: sheet.frameRects[index], of: decoded, ratio: ratio)
                ) else {
                    continue
                }
                // Row-major from the top: the context's origin is its
                // bottom-left, its memory starts with the top row.
                let column = position % columns
                let row = position / columns
                context.draw(frame, in: CGRect(
                    x: column * cell, y: height - (row + 1) * cell, width: cell, height: cell
                ))
            }
            return true
        }
        guard drawn else { return nil }
        let rate = Float(1 / (sheet.frameDuration * Double(picked.stride)))
        return Drawn(pixels: data, frames: picked.steps.count, rate: rate, sourceSide: sourceSide)
    }

    /// The frames a slot of `capacity` keeps of `count`: all of them, or
    /// every `stride`th. Pure.
    static func sampledFrames(count: Int, capacity: Int) -> (steps: [Int], stride: Int) {
        guard count > 0, capacity > 0 else { return ([], 1) }
        let step = (count + capacity - 1) / capacity
        return (Array(Swift.stride(from: 0, to: count, by: step)), step)
    }

    /// The centre square of `unit` (a frame's unit rect) in `image`'s pixels.
    static func square(in unit: CGRect, of image: CGImage) -> CGRect {
        crop(in: unit, of: image, ratio: 1)
    }

    /// The centre of `unit` (a frame's unit rect) at `ratio` (width over
    /// height, #2785) in `image`'s pixels.
    static func crop(in unit: CGRect, of image: CGImage, ratio: Double) -> CGRect {
        let rect = CGRect(
            x: unit.minX * CGFloat(image.width), y: unit.minY * CGFloat(image.height),
            width: unit.width * CGFloat(image.width), height: unit.height * CGFloat(image.height)
        )
        return MapFacePicture.centre(of: rect.size, ratio: ratio).offsetBy(dx: rect.minX, dy: rect.minY).integral
    }

    private static func decode(_ image: CGImage, space: CGColorSpace) -> CGImage? {
        guard let context = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.makeImage()
    }

    /// The shader's clock at `time` (any monotonic seconds) from `epoch`.
    static func clock(at time: CFTimeInterval, epoch: CFTimeInterval) -> Float {
        Float((time - epoch).truncatingRemainder(dividingBy: clockPeriod))
    }
}
