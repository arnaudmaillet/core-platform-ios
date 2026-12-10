import Foundation

extension MockSocialDataset {
    /// The page counts of `shareGalleries`: every size the corpus's own
    /// carousels (3, 4 and 12 pages) lack, up to ten.
    public static let shareGalleryPageCounts = [2, 5, 6, 7, 8, 9, 10]

    /// Galleries that exist only to be SHARED in conversations (#2820, the
    /// owner 2026-12-10), so the bubble's grid shows every shape: one photo
    /// gallery per count, by the first authors (followed, readable), half an
    /// hour apart before the newest post.
    ///
    /// Outside `posts` — no feed, map, profile or count sees them — but
    /// `post(for:)` finds them, so a tile opens its post at its page.
    ///
    /// Every third page from the second is a VIDEO, the clip of one of the
    /// corpus's video posts — a clip the map previews, so its tile plays the
    /// same baked sheet (#2820, the owner 2026-12-10).
    public var shareGalleries: [PostRecord] {
        let newestMS = posts.map(\.publishedAtMS).max() ?? 0
        let shapes: [(Int, Int)] = [(1080, 1350), (1080, 1080), (1600, 900)]
        let writers = authors.prefix(8)
        guard !writers.isEmpty else { return [] }
        var seen = Set<String>()
        let clips = posts.compactMap(\.media).filter { MockMediaFixtures.isVideoURL($0.url) && seen.insert($0.url).inserted }
        var nextClip = 0
        return Self.shareGalleryPageCounts.enumerated().map { index, count in
            let pages = (0..<count).map { page -> (url: String, width: Int, height: Int) in
                if page % 3 == 1, !clips.isEmpty {
                    defer { nextClip += 1 }
                    return clips[nextClip % clips.count]
                }
                return Self.galleryPhoto(gallery: 40 + index, page: page, fallback: "share-gallery-\(count)-\(page)",
                                         shape: shapes[page % shapes.count])
            }
            return PostRecord(
                postID: "post-share-gallery-\(count)",
                authorProfileID: writers[writers.startIndex + index % writers.count].profileID,
                caption: "\(count) photos from the weekend.",
                media: pages[0],
                extraMedia: Array(pages.dropFirst()),
                publishedAtMS: newestMS - Int64(index + 1) * 30 * 60_000,
                parentID: ""
            )
        }
    }
}
