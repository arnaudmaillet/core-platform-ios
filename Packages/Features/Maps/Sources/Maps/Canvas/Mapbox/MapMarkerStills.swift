import CoreModels
import CoreGraphics
import MediaCore

/// The posts' small stills, kept past their markers (#3238): a post that comes
/// back to the map, or whose face stops being drawn once more, has its picture
/// at once. Made again each time, a globe trip reduced and encoded the same
/// covers over and over, and decoded a 5 MB sheet for each to do it.
///
/// A few KB each (`MapMarkerStill`). Only what a post ends up showing is kept:
/// a clip's cover seen before its sheet is not.
struct MapMarkerStills {
    /// About 5 MB of them.
    static let most = 600

    private var kept: [PostID: (picture: String, still: CGImage)] = [:]
    private var order: [PostID] = []

    var count: Int { kept.count }

    /// `pin`'s still, if it was made of the picture `pin` has now.
    func still(of pin: MapPin) -> CGImage? {
        guard let entry = kept[pin.postID], entry.picture == Self.picture(of: pin) else { return nil }
        return entry.still
    }

    mutating func keep(_ still: CGImage, of pin: MapPin) {
        guard let picture = Self.picture(of: pin) else { return }
        if kept.updateValue((picture, still), forKey: pin.postID) == nil { order.append(pin.postID) }
        while order.count > Self.most { kept[order.removeFirst()] = nil }
    }

    /// What `pin`'s face ends up showing: its sheet's first frame, else its cover.
    private static func picture(of pin: MapPin) -> String? {
        pin.hasPreviewSheet ? pin.previewSheetID : pin.thumbnailURL?.absoluteString
    }
}

/// Makes the stills one at a time (#3238): sixty at once took five cores from
/// the map. One nobody waits for any more is not made.
actor MapStillMaker {
    private(set) var made = 0

    func still(of image: SendableImage) -> SendableImage? {
        guard !Task.isCancelled, let still = MapMarkerStill.made(of: image.image) else { return nil }
        made += 1
        return SendableImage(image: still)
    }
}
