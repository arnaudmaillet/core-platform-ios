import CoreModels
import FeedInterface
import PostGrid
import PostSurfaces
import UIKit

extension PostGridsAssembly {
    /// The wall of media (#3244) over Discover's list: which posts it shows for
    /// good is still open, and is this source's to answer, not the wall's.
    func makeMediaWall() -> UIViewController? {
        guard let discovery = dependencies.discovery else { return nil }
        return MediaWallViewController(
            source: DiscoveryWallSource(feed: discovery),
            imagePipeline: imagePipeline, videoPlayback: videoPlayback,
            bookmarks: bookmarks, withheldPosts: unavailablePosts, postOpenWarm: postOpenWarm,
            openPost: { [self] presenter, origin, ids in
                snapFeed.presentSnapFeedHero(postIDs: ids, from: presenter, origin: origin)
            }
        )
    }
}

/// Discover's list, page by page.
@MainActor
final class DiscoveryWallSource: MediaWallSource {
    private let feed: any FeedProviding

    init(feed: any FeedProviding) {
        self.feed = feed
    }

    func page(after token: String?) async throws -> (posts: [GalleryPost], next: String?) {
        let page = if let token { try await feed.loadPage(afterToken: token) } else { try await feed.loadFirstPage() }
        return (page.entries.map { GalleryPost(entry: $0) }, page.nextPageToken)
    }
}
