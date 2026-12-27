import CoreGraphics
import Foundation
import ImageIO
import MediaCore
import UIKit
import UniformTypeIdentifiers

/// Which markers hold their pictures whole (#3166): the ones whose face is
/// drawn, and a few spares.
///
/// A marker's pictures are megabytes: its cover, decoded up to 1,200 px, and a
/// clip's whole preview sheet, 5 MB. Every post received has a marker, drawn
/// as a face, as a dot or not at all, and each kept them for as long as its
/// post stayed in the view: 1,000 posts, gigabytes.
///
/// - **A drawn face** keeps them: a tap flies them, at once.
/// - **Any other marker** keeps a small still of the picture its face shows
///   (`MapMarkerStill`, a few KB). Its face is drawn from it when it comes
///   back, with nothing to wait for, and the whole pictures return behind it.
/// - **The spares**: the last few markers that stopped being drawn, or whose
///   picture has just landed, keep theirs, so a face that goes and comes back
///   changes nothing, and a map of a few posts lets go of none.
///
/// Pure: the store keeps one and does what it says.
struct MapWholePictures {
    /// How many markers with no face drawn keep their pictures.
    static let spareCount = 12

    /// The markers whose face is drawn.
    private(set) var drawn: Set<String> = []
    /// The others that hold their pictures whole, the oldest first.
    private(set) var spares: [String] = []

    /// A whole picture landed on `id`. Returns the markers to reduce.
    mutating func landed(_ id: String) -> [String] {
        spares.removeAll { $0 == id }
        guard !drawn.contains(id) else { return [] }
        spares.append(id)
        return overflow()
    }

    /// The faces drawn are `ids` now; `isWhole` says who holds its pictures.
    /// Returns the drawn ones that miss theirs, and the markers to reduce.
    mutating func laid(_ ids: Set<String>, isWhole: (String) -> Bool) -> (wanted: [String], reduced: [String]) {
        let left = drawn.subtracting(ids).filter(isWhole)
        drawn = ids
        spares.removeAll { ids.contains($0) }
        spares += left.sorted()
        return (ids.filter { !isWhole($0) }.sorted(), overflow())
    }

    /// The markers left the map.
    mutating func remove(_ ids: Set<String>) {
        drawn.subtract(ids)
        spares.removeAll { ids.contains($0) }
    }

    private mutating func overflow() -> [String] {
        let extra = Array(spares.prefix(max(0, spares.count - Self.spareCount)))
        spares.removeFirst(extra.count)
        return extra
    }
}

/// A marker's cover at the size its face shows it, kept ENCODED (#3166): a few
/// KB, decoded each time it is drawn and never kept decoded.
enum MapMarkerStill {
    static let quality = 0.92

    /// `image` reduced (`MapHeardPicture.reduced`: its short side an atlas
    /// cell's) and encoded. Any thread; nil when it cannot be made.
    static func made(of image: CGImage) -> CGImage? {
        let data = NSMutableData()
        guard let small = MapHeardPicture.reduced(image),
              let encoder = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(encoder, small, [
            kCGImageDestinationLossyCompressionQuality: quality,
        ] as CFDictionary)
        // Never kept decoded: ImageIO would, after the first draw.
        let lazily = [kCGImageSourceShouldCache: false] as CFDictionary
        guard CGImageDestinationFinalize(encoder),
              let source = CGImageSourceCreateWithData(data, lazily) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, lazily)
    }
}
