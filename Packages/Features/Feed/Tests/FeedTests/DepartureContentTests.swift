import CoreModels
import CoreStorage
import MediaCore
import MediaCoreFixtures
import MediaPlayback
import FeedInterface
import PostGrid
import Testing
import Transitions
import UIKit
@testable import Feed
@testable import PostSurfaces

/// The reader's page as a close's departing operand (#2987): a close whose
/// landing is another kind carries the page as the page shows it — a media
/// page's picture, a text page's words — fading over the landing.
@MainActor
struct DepartureContentTests {
    private func model(_ id: String, media: URL?) -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID(id), authorID: ProfileID("a"), authorName: "Ava", metaText: "",
            avatarURL: nil, caption: "caption", mediaURL: media, mediaKind: .image,
            thumbnailURL: nil, audioText: nil, likeCount: 0
        )
    }

    private func makeFeed(_ models: [FeedItemDisplayModel]) -> SnapFeedViewController {
        let controller = SnapFeedViewController(
            viewModel: FeedViewModel(
                repository: QuietFeed(), unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())
            ),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            makeCommentsPanelContent: { _ in UIViewController() },
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewer: { nil }
        )
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        controller.seedProjection(models)
        controller.view.layoutIfNeeded()
        return controller
    }

    /// A media page gives its picture, a content the flight places in the
    /// page's own composition — never words.
    @Test func aMediaPageGivesItsPicture() throws {
        let feed = makeFeed([model("m", media: URL(string: "https://example.test/m.jpg"))])
        let content = try #require(feed.makeZoomDepartureContent())
        #expect(content is ZoomStillContent)
        #expect(content.zoomContentDrawsWords != true)
        #expect(feed.flight.departsMixed, "the page's interface would fade over the landing")
    }

    /// A text page gives its WORDS — a twin of its card, or its ground alone
    /// while the card is not drawn (never a black frame) — never a picture.
    @Test func aTextPageGivesItsWords() throws {
        let feed = makeFeed([model("t", media: nil)])
        let content = try #require(feed.makeZoomDepartureContent())
        let words = content.zoomContentDrawsWords ?? (content.zoomContentRelation != .differentKind)
        #expect(words, "a text page gave a picture")
        #expect((content as? ZoomStillContent)?.picture == nil)
    }

    /// The flight's end puts the page back: the next close decides afresh.
    @Test func theFlightsEndForgetsTheMixedClose() {
        let feed = makeFeed([model("m", media: URL(string: "https://example.test/m.jpg"))])
        _ = feed.makeZoomDepartureContent()
        feed.wordsFlightEnded()
        #expect(!feed.flight.departsMixed)
    }
}

/// A repository that answers nothing: the screen under test decides alone.
private final class QuietFeed: FeedProviding, @unchecked Sendable {
    func cachedFirstPage() async -> [FeedEntry]? { nil }
    func loadFirstPage() async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPage(afterToken token: String) async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPost(_ id: PostID) async throws -> FeedEntry {
        throw FeedError.transport(message: "quiet")
    }
}
