import CoreGraphics
import Foundation
import Metal
import QuartzCore

/// Which cell holds which picture, and which cell goes when the atlas is
/// full: the least recently drawn (#2628). Pure, for tests; the atlas keeps
/// one on the main thread.
struct MapFacesCellTable {
    let capacity: Int
    /// A cell drawn within this many frames is never taken: the GPU may still
    /// read it (three frames in flight).
    let guardFrames: Int
    private(set) var cellByKey: [String: Int] = [:]
    private var keyByCell: [Int: String] = [:]
    private var lastUse: [Int]
    private var free: [Int]

    init(capacity: Int, guardFrames: Int = 3) {
        self.capacity = capacity
        self.guardFrames = guardFrames
        lastUse = Array(repeating: Int.min / 2, count: capacity)
        free = Array((0..<capacity).reversed())
    }

    /// The cell holding `key`, if any.
    func cell(of key: String) -> Int? { cellByKey[key] }

    /// The key `cell` holds, if any.
    func key(of cell: Int) -> String? { keyByCell[cell] }

    /// A cell for `key`: a free one, else the least recently used one no
    /// frame in flight reads. Nil when every cell is in use.
    mutating func allocate(_ key: String, frame: Int) -> (cell: Int, evicted: String?)? {
        if let cell = cellByKey[key] {
            lastUse[cell] = frame
            return (cell, nil)
        }
        var evicted: String?
        let cell: Int
        if let next = free.popLast() {
            cell = next
        } else {
            var oldest: Int?
            for index in 0..<capacity where lastUse[index] < frame - guardFrames {
                if oldest == nil || lastUse[index] < lastUse[oldest ?? index] { oldest = index }
            }
            guard let oldest else { return nil }
            cell = oldest
            evicted = keyByCell[oldest]
            if let evicted { cellByKey[evicted] = nil }
        }
        cellByKey[key] = cell
        keyByCell[cell] = key
        lastUse[cell] = frame
        return (cell, evicted)
    }

    /// `cell` is drawn this frame.
    mutating func touch(_ cell: Int, frame: Int) {
        guard cell >= 0, cell < capacity else { return }
        lastUse[cell] = frame
    }

    /// `key`'s cell is free again.
    mutating func release(_ key: String) {
        guard let cell = cellByKey.removeValue(forKey: key) else { return }
        keyByCell[cell] = nil
        lastUse[cell] = Int.min / 2
        free.append(cell)
    }
}

/// The faces' pictures on the GPU (#2628): 2048² pages of 144 px cells
/// (14 × 14 = 196 a page), mipmapped down to 9 px (5 levels, each a whole
/// cell), in one texture array.
///
/// - **Filled off the main thread**: a cell's levels are drawn on a
///   background queue (`MapFacesPicture`) and wait in `pending`.
/// - **Uploaded at most `uploadsPerFrame` a frame**, inside the custom
///   layer's `render` (the spike: 4 cells in 0.23 ms). A cell being filled is
///   read by no instance yet, so writing it while the GPU draws is safe.
/// - **Least recently drawn cells are evicted** when the pages are full
///   (`MapFacesCellTable`); a generation per cell drops a fill that lands
///   after its cell changed hands.
final class MapFacesAtlas: @unchecked Sendable {
    static let side = 2048
    static let cell = 144
    static let cellsPerRow = side / cell
    static let cellsPerPage = cellsPerRow * cellsPerRow
    static let levels = 5
    /// Two pages: 392 cells, for 300 faces and their badges (21 MB a page).
    static let pages = 2
    static var capacity: Int { cellsPerPage * pages }
    static var cellUV: Float { Float(cell) / Float(side) }
    static let uploadsPerFrame = 4

    private struct Pending {
        let cell: Int
        let generation: Int
        let levels: [Data]
    }

    private let lock = NSLock()
    private var pending: [Pending] = []
    private let queue = DispatchQueue(label: "map-faces-atlas", qos: .userInitiated, attributes: .concurrent)

    // Main thread only.
    private(set) var texture: MTLTexture?
    private var table = MapFacesCellTable(capacity: MapFacesAtlas.capacity)
    private var generations = [Int](repeating: 0, count: MapFacesAtlas.capacity)
    /// The cells whose current picture is on the GPU.
    private(set) var ready = Set<Int>()
    private(set) var uploadedCells = 0
    private(set) var evictions = 0
    /// Bumped with each new texture: every picture is drawn again into it.
    private(set) var epoch = 0
    /// A key lost its cell to a newer picture (main thread): its owner draws
    /// none until it asks again.
    var onEvict: ((String) -> Void)?

    func makeTexture(device: MTLDevice) {
        guard texture == nil else { return }
        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type2DArray
        descriptor.pixelFormat = .rgba8Unorm
        descriptor.width = Self.side
        descriptor.height = Self.side
        descriptor.arrayLength = Self.pages
        descriptor.mipmapLevelCount = Self.levels
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        texture = device.makeTexture(descriptor: descriptor)
        texture?.label = "map-faces-atlas"
        epoch += 1
    }

    /// The texture went with the rendering (`renderingWillEnd`): every
    /// picture is drawn again into the next one.
    func dropTexture() {
        texture = nil
        ready.removeAll()
        table = MapFacesCellTable(capacity: Self.capacity)
        lock.lock()
        pending.removeAll()
        lock.unlock()
    }

    var hasPending: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !pending.isEmpty
    }

    /// The cells holding a picture, or waiting for one.
    var usedCells: Int { table.cellByKey.count }

    /// The cell `key` is drawn in, its picture asked for when the key is new:
    /// `draw` runs on a background queue. Nil when the atlas is full.
    func cell(for key: String, frame: Int, draw: @escaping @Sendable () -> CGImage?) -> Int? {
        if let cell = table.cell(of: key) {
            table.touch(cell, frame: frame)
            return cell
        }
        guard let (cell, evicted) = table.allocate(key, frame: frame) else { return nil }
        if let evicted {
            evictions += 1
            onEvict?(evicted)
        }
        ready.remove(cell)
        generations[cell] += 1
        let generation = generations[cell]
        queue.async { [self] in
            guard let image = draw(), let levels = Self.levels(of: image) else { return }
            lock.lock()
            pending.append(Pending(cell: cell, generation: generation, levels: levels))
            lock.unlock()
        }
        return cell
    }

    /// A cell for `key` whose picture's `levels` are drawn already (#2950,
    /// a face's frozen still): first in line, so the next frame uploads it
    /// before it draws the faces. Nil when the atlas is full.
    func place(_ key: String, levels: [Data], frame: Int) -> Int? {
        guard let (cell, evicted) = table.allocate(key, frame: frame) else { return nil }
        if let evicted {
            evictions += 1
            onEvict?(evicted)
        }
        ready.remove(cell)
        generations[cell] += 1
        lock.lock()
        pending.insert(Pending(cell: cell, generation: generations[cell], levels: levels), at: 0)
        lock.unlock()
        return cell
    }

    /// The cell `key` holds, if any (its picture may still be on its way).
    func existingCell(for key: String) -> Int? { table.cell(of: key) }

    /// The key `cell` holds, if any.
    func key(of cell: Int) -> String? { table.key(of: cell) }

    func touch(_ cell: Int, frame: Int) { table.touch(cell, frame: frame) }

    /// `key`'s picture is no longer wanted: its cell is free.
    func release(_ key: String) {
        guard let cell = table.cell(of: key) else { return }
        table.release(key)
        ready.remove(cell)
        generations[cell] += 1
    }

    /// Uploads up to `perFrame` drawn cells; returns the cells now ready.
    func upload(perFrame: Int = uploadsPerFrame) -> [Int] {
        guard let texture else { return [] }
        lock.lock()
        let batch = Array(pending.prefix(perFrame))
        pending.removeFirst(batch.count)
        lock.unlock()
        var landed: [Int] = []
        for item in batch where item.generation == generations[item.cell] {
            let slice = item.cell / Self.cellsPerPage
            let inPage = item.cell % Self.cellsPerPage
            let column = inPage % Self.cellsPerRow
            let row = inPage / Self.cellsPerRow
            for level in 0..<Self.levels {
                let side = Self.cell >> level
                let region = MTLRegionMake2D(column * side, row * side, side, side)
                item.levels[level].withUnsafeBytes { bytes in
                    guard let base = bytes.baseAddress else { return }
                    texture.replace(
                        region: region, mipmapLevel: level, slice: slice, withBytes: base,
                        bytesPerRow: side * 4, bytesPerImage: side * side * 4
                    )
                }
            }
            ready.insert(item.cell)
            landed.append(item.cell)
        }
        uploadedCells += landed.count
        return landed
    }

    // MARK: - Levels

    /// Level 0 aspect-filled into the cell, then each level drawn from it.
    static func levels(of image: CGImage) -> [Data]? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var result: [Data] = []
        var base: CGImage?
        for level in 0..<levels {
            let side = cell >> level
            var data = Data(count: side * side * 4)
            let drawn: CGImage? = data.withUnsafeMutableBytes { bytes -> CGImage? in
                guard let context = CGContext(
                    data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) else { return nil }
                context.interpolationQuality = .high
                let source = base ?? image
                context.draw(source, in: aspectFill(source, side: Double(side)))
                return context.makeImage()
            }
            if base == nil { base = drawn }
            result.append(data)
        }
        return result
    }

    static func aspectFill(_ image: CGImage, side: Double) -> CGRect {
        let width = Double(max(image.width, 1))
        let height = Double(max(image.height, 1))
        let fill = side / min(width, height)
        return CGRect(
            x: (side - width * fill) / 2, y: (side - height * fill) / 2, width: width * fill, height: height * fill
        )
    }
}
