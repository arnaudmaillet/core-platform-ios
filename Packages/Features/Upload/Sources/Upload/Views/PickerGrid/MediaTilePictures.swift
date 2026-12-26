import CacheKit
import UIKit

/// The picker's thumbnails, as they stand in for one another from one level to
/// the next (#3163): one for every album, freed with the picker.
///
/// A photo already on screen at one size is the photo to show at another until
/// its own arrives: that is what keeps a pinch from ever uncovering an empty
/// tile. So the last picture of each item is kept here, within a budget, and a
/// tile asks for a picture through this.
@MainActor
final class MediaTilePictures {
    /// One item's thumbnail at roughly this size, nil when it can't be read.
    var source: (@MainActor (String, CGSize) async -> UIImage?)?

    struct Entry: Sendable {
        let image: UIImage
        /// The size it was asked for at.
        let size: CGSize
    }

    /// Room for every photo a fast pinch out of one per row uncovers at once:
    /// some 60 on the largest iPhone, just under 1 MB each at three per row, and a
    /// few ahead of the screen.
    ///
    /// ⚠️ Squares only. A full-width photo is some 9 MB and is NOT kept: a few of
    /// them pushed out the dozens of squares. Each has its square to stand in for
    /// it.
    private static let budget = 72 * 1024 * 1024

    /// Announced to the device cache: a memory warning, the background and a
    /// logout free these pictures as they free the feed's. `expendable`: Photos
    /// gives them again. `viewer`: they are the viewer's.
    private let recent = MemoryCache<String, Entry>(
        namespace: CacheNamespace("upload.picker", category: .other, scope: .viewer, priorityClass: .expendable),
        budget: .fixed(bytes: budget),
        limits: CacheLimits(bytes: budget, speculativeShare: CacheCoordinator.speculativeShare)
    )

    init() {
        UIAssetCaches.shared.adopt(recent)
    }

    /// The device cache keeps what it was told about until the next picker's
    /// takes its name: it must not keep the pictures.
    deinit { recent.removeAll() }

    func picture(of id: String) -> UIImage? { recent.value(for: id)?.image }

    /// Fills `tile` with `id`'s thumbnail at `size`.
    ///
    /// `quick`, for a whole photo, is the square to show first when there is
    /// nothing at all to stand in: one still in iCloud takes a while, and its
    /// small one is on the device.
    func fill(_ tile: MediaPickerTileView, with id: String, size: CGSize, quick: CGSize?) {
        tile.want(size)
        let known = recent.value(for: id)
        if let known, known.size == size {
            tile.showThumbnail(known.image, for: id, size: size)
            return
        }
        let needsQuick = known == nil && tile.picture == nil
        Task { [weak self, weak tile] in
            if needsQuick, let quick, let small = await self?.fetch(id, size: quick, isKept: true) {
                tile?.showThumbnail(small, for: id, size: size)
            }
            // A tile reused while the small one came has no use for the large.
            guard tile?.representedID == id else { return }
            let image = await self?.fetch(id, size: size, isKept: quick == nil)
            tile?.showThumbnail(image, for: id, size: size)
        }
    }

    private func fetch(_ id: String, size: CGSize, isKept: Bool) async -> UIImage? {
        guard let image = await source?(id, size) else { return nil }
        guard isKept else { return image }
        let pixels = image.size.width * image.scale * image.size.height * image.scale
        recent.insert(Entry(image: image, size: size), for: id, cost: Int(pixels) * 4)
        return image
    }
}
