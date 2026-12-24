import Connect
import CoreContracts
import CoreNetworking
import CoreNetworkingMocks
import Foundation
import Testing

/// `UpdatePost` on the mock keeps the fleet's rules (#3109), so a client that
/// would lose a post's media there loses it here.
struct MockPostEditingTests {
    private let viewer = MockSocialDataset.viewerProfileID

    private func client() -> Post_V1_PostServiceClient {
        let bff = MockBFF()
        let store = MockPostStore()
        let social = MockSocialServices(postStore: store)
        social.register(on: bff)
        MockPostAuthoringService(
            store: store, mayMention: { _, profile in profile != "prof-closed" },
            storedPost: { social.storedPost($0) }
        ).register(on: bff)
        return Post_V1_PostServiceClient(
            client: ConnectClientFactory.makeUnauthenticated(host: "https://mock.bff.local", httpClient: bff)
        )
    }

    /// A post of the viewer's with media.
    private func mediaPost(_ client: Post_V1_PostServiceClient, kind: Post_V1_PostKind) async throws -> Post_V1_PostView {
        for index in 0..<8 {
            var request = Post_V1_GetPostRequest()
            request.postID = String(format: "post-me-%02d", index)
            if let view = await client.getPost(request: request, headers: [:]).message, view.kind == kind { return view }
        }
        throw NoSuchPost()
    }

    private struct NoSuchPost: Error {}

    private func update(
        _ post: Post_V1_PostView, caption: String, attachments: [Post_V1_MediaAttachmentInput], as profile: String
    ) -> Post_V1_UpdatePostRequest {
        var request = Post_V1_UpdatePostRequest()
        request.postID = post.postID
        request.profileID = profile
        request.caption = caption
        request.attachments = attachments
        return request
    }

    private func inputs(_ post: Post_V1_PostView) -> [Post_V1_MediaAttachmentInput] {
        post.attachments.map { view in
            var input = Post_V1_MediaAttachmentInput()
            input.cdnURL = view.cdnURL
            input.mimeType = view.mimeType
            input.width = view.width
            input.height = view.height
            input.thumbnailURL = view.thumbnailURL
            input.assetID = view.assetID
            return input
        }
    }

    @Test func anEditIsKeptForTheSession() async throws {
        let client = client()
        let post = try await mediaPost(client, kind: .mainVideo)
        let answer = await client.updatePost(
            request: update(post, caption: "New words", attachments: inputs(post), as: viewer), headers: [:]
        )
        #expect(answer.message?.success == true)
        var read = Post_V1_GetPostRequest()
        read.postID = post.postID
        let after = await client.getPost(request: read, headers: [:]).message
        #expect(after?.caption == "New words")
        #expect(after?.attachments == post.attachments)
        #expect(after?.publishedAtMs == post.publishedAtMs)
    }

    /// ⚠️ An update replaces the media with what it is given: nothing sent, the
    /// carousel is refused and the video is gone.
    @Test func aCaptionSentAloneLosesTheMedia() async throws {
        let client = client()
        let video = try await mediaPost(client, kind: .mainVideo)
        _ = await client.updatePost(request: update(video, caption: "x", attachments: [], as: viewer), headers: [:])
        var read = Post_V1_GetPostRequest()
        read.postID = video.postID
        #expect(await client.getPost(request: read, headers: [:]).message?.attachments.isEmpty == true)

        let carousel = try await mediaPost(client, kind: .carousel)
        let refused = await client.updatePost(
            request: update(carousel, caption: "x", attachments: [], as: viewer), headers: [:]
        )
        #expect(refused.error?.message?.contains("PST-2001") == true)
    }

    @Test func onlyTheAuthorEditsAndMentionsAreCheckedAgain() async throws {
        let client = client()
        let post = try await mediaPost(client, kind: .mainVideo)
        let stranger = await client.updatePost(
            request: update(post, caption: "x", attachments: inputs(post), as: "prof-1"), headers: [:]
        )
        #expect(stranger.error?.code == .permissionDenied)
        let refused = await client.updatePost(
            request: update(post, caption: "hi [@closed](profile:prof-closed)", attachments: inputs(post), as: viewer), headers: [:]
        )
        #expect(refused.error?.message?.contains("PST-1009") == true)
    }
}
