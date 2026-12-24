import AuthInterface
import Connect
import CoreContracts
import CoreModels
import CoreNetworking
import CoreNetworkingMocks
import EntityStore
import Foundation
import MediaCore
import MediaCoreFixtures
import MediaPlayback
import MediaPlaybackFixtures
import Testing
import UIKit
@testable import Upload

/// What the app sends is what post.v1 takes (#3134), against a mock that
/// refuses what the server refuses.
@MainActor
struct PostRulesTests {
    private struct Session: AuthSessionProviding {
        func currentState() async -> AuthState { .authenticated(AccountID(MockAuthService.accountID)) }
        func stateUpdates() async -> AsyncStream<AuthState> {
            AsyncStream { $0.yield(.authenticated(AccountID(MockAuthService.accountID))); $0.finish() }
        }
        func logout() async {}
    }

    private struct Harness {
        let composer: PostComposer
        let bff: MockBFF
        let posts: Post_V1_PostServiceClient

        func served(_ entry: FeedEntry) async throws -> Post_V1_PostView {
            var request = Post_V1_GetPostRequest()
            request.postID = entry.post.id.rawValue
            return try await posts.getPost(request: request, headers: [:]).result.get()
        }

        func requestCount(_ method: String) -> Int {
            bff.recordedRequests.filter { $0.path.hasSuffix("/" + method) }.count
        }
    }

    private func harness(
        posterFrame: @escaping @Sendable (ExportedVideo) async -> UIImage? = { await VideoExporter().posterImage(for: $0) }
    ) -> Harness {
        let (bff, blobs, store) = (MockBFF(), MockBlobStore(), MockPostStore())
        MockAuthService().register(on: bff)
        MockSocialServices(postStore: store).register(on: bff)
        MockMediaService(store: blobs).register(on: bff)
        MockPostAuthoringService(store: store).register(on: bff)
        let client = ConnectClientFactory.makeUnauthenticated(host: "https://mock.bff.local", httpClient: bff)
        let composer = PostComposer(
            mediaClient: Media_V1_MediaServiceClient(client: client),
            postClient: Post_V1_PostServiceClient(client: client),
            profileClient: Profile_V1_ProfileServiceClient(client: client),
            authSession: Session(),
            uploadTransport: MockMediaUploadTransport(store: blobs),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            composedChannel: ComposedPostChannel(), entities: EntityStore(), onPublished: { _ in },
            posterFrame: posterFrame,
            publishedVideos: PublishedVideoFiles(
                root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            )
        )
        return Harness(composer: composer, bff: bff, posts: Post_V1_PostServiceClient(client: client))
    }

    private func photo() -> ComposeMedia {
        .image(PickedImage(UIGraphicsImageRenderer(size: CGSize(width: 60, height: 40)).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 60, height: 40))
        }))
    }

    private func video() async throws -> ComposeMedia {
        let url = try #require(URL(string: "mock://video/rules-\(UUID().uuidString)?w=64&h=64"))
        let file = try await PlaceholderVideoFetcher(durationSeconds: 0.4, framesPerSecond: 10).playableURL(for: url)
        return .video(PickedVideo(sourceURL: file))
    }

    // MARK: - The kind

    /// Each is taken by a mock holding the server's rules, and reads back as
    /// what was made.
    @Test func onePhotoOneVideoTwoItemsAndTheMostAreEachTaken() async throws {
        let harness = harness()
        let picture = try await harness.composer.publish(media: [photo()], caption: "", as: nil)
        #expect(try await harness.served(picture).kind == PostRules.singlePhotoKind)
        let film = try await harness.composer.publish(media: [video()], caption: "", as: nil)
        #expect(try await harness.served(film).kind == .mainVideo)
        let pair = try await harness.composer.publish(media: [video(), photo()], caption: "", as: nil)
        let served = try await harness.served(pair)
        #expect(served.kind == .carousel)
        #expect(served.attachments.count == 2)
        let most = (0..<PostLimits.items).map { _ in photo() }
        let full = try await harness.composer.publish(media: most, caption: "", as: nil)
        #expect(try await harness.served(full).attachments.count == PostLimits.items)
        let words = try await harness.composer.publish(media: [], caption: "Words", as: nil)
        #expect(try await harness.served(words).kind == .textOnly)
    }

    /// A clip whose frame can't be drawn leaves with a picture all the same:
    /// never its own address, never a size of nothing.
    @Test func aVideoAlwaysCarriesAStillThatIsAPicture() async throws {
        let harness = harness(posterFrame: { _ in nil })
        let entry = try await harness.composer.publish(media: [video()], caption: "", as: nil)
        let clip = try #require(entry.post.attachments.first)
        let still = try #require(clip.thumbnailURL)
        #expect(clip.pixelWidth > 0 && clip.pixelHeight > 0)
        #expect(!still.isFileURL && still.pathExtension != "mp4")
        #expect(harness.requestCount("IssueUploadTicket") == 2, "the still goes up as a picture of its own")
    }

    // MARK: - The limits

    /// The app's numbers and the server's, which the mock holds on its own.
    @Test func theAppsLimitsAreTheServers() {
        #expect(PostLimits.items == MockPostRules.carouselItems.upperBound)
        #expect(PostLimits.captionScalars == MockPostRules.captionScalars)
        #expect(PostLimits.mentions == MockPostRules.mentions)
        #expect(MediaPickerSelection.limit == PostLimits.items)
    }

    /// The screens say it first; past them, nothing goes out either.
    @Test func oneTooManyIsSaidAndNothingIsSent() async throws {
        let harness = harness()
        let eleven = (0...PostLimits.items).map { _ in photo() }
        let items = await #expect(throws: ComposeError.self) {
            try await harness.composer.publish(media: eleven, caption: "", as: nil)
        }
        let words = "A post can hold 10 photos and videos at most. Remove 1 to continue."
        #expect(items == .overLimit(words))
        #expect(items?.errorDescription == words)
        #expect(items.map(PublishFailureText.message(for:)) == words)
        #expect(items.map { PublishFailureText.isRetryable($0) } == false, "trying again changes nothing")

        let long = await #expect(throws: ComposeError.self) {
            try await harness.composer.publish(media: [], caption: String(repeating: "a", count: 2_203), as: nil)
        }
        #expect(long == .overLimit("Your text is 3 characters too long. Shorten it to post."))
        #expect(harness.bff.recordedRequests.isEmpty, "something was sent for a post that can't go out")
    }

    // MARK: - Mentions

    /// The link goes out, and the author's own post reads `@handle` at once.
    @Test func aMentionLeavesAsItsLinkAndReadsAsItsHandle() async throws {
        let harness = harness()
        let wire = "Thanks [@ava.moreau](profile:prof-1)!"
        let entry = try await harness.composer.publish(media: [photo()], caption: wire, as: nil)
        #expect(try await harness.served(entry).caption == wire)
        #expect(entry.post.caption == "Thanks @ava.moreau!")

        let embed = PostEmbed.channel(ChannelEmbed(conversationID: ConversationID("ch"), name: "Film"))
        let card = try await harness.composer.publishShowcasePost(
            caption: wire, embed: embed, place: .offMap, as: nil, idempotencyKey: UUID().uuidString
        )
        #expect(try await harness.served(card).caption == wire)
        #expect(card.post.caption == "Thanks @ava.moreau!")
    }
}
