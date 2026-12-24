import Connect
import CoreContracts
import CoreNetworking
import CoreNetworkingMocks
import Foundation
import Testing

/// The mock refuses a post the server refuses, with its codes (#3134): one it
/// took kindly would publish in the simulator and fail on a phone.
struct MockPostRulesTests {
    private let author = MockSocialDataset.viewerProfileID

    private func client() -> Post_V1_PostServiceClient {
        let bff = MockBFF()
        let store = MockPostStore()
        let social = MockSocialServices(postStore: store)
        social.register(on: bff)
        MockPostAuthoringService(
            store: store, mayMention: { _, profile in profile != "prof-closed" }, storedPost: { social.storedPost($0) }
        ).register(on: bff)
        return Post_V1_PostServiceClient(
            client: ConnectClientFactory.makeUnauthenticated(host: "https://mock.bff.local", httpClient: bff)
        )
    }

    private func photo(_ index: Int = 0) -> Post_V1_MediaAttachmentInput {
        var input = Post_V1_MediaAttachmentInput()
        input.cdnURL = "https://cdn/\(index).jpg"
        input.thumbnailURL = input.cdnURL
        input.mimeType = "image/jpeg"
        (input.width, input.height) = (1080, 1350)
        return input
    }

    private func video(_ index: Int = 0) -> Post_V1_MediaAttachmentInput {
        var input = photo(index)
        input.cdnURL = "https://cdn/\(index).mp4"
        input.mimeType = "video/mp4"
        return input
    }

    private func create(
        _ kind: Post_V1_PostKind, _ attachments: [Post_V1_MediaAttachmentInput], caption: String = "Words"
    ) async -> ResponseMessage<Post_V1_CreatePostResponse> {
        var request = Post_V1_CreatePostRequest()
        request.profileID = author
        request.kind = kind
        request.caption = caption
        request.attachments = attachments
        return await client().createPost(request: request, headers: [:])
    }

    @Test func whatTheServerTakesIsTaken() async {
        #expect(await create(.textOnly, []).message != nil)
        #expect(await create(.mainVideo, [video()]).message != nil)
        #expect(await create(.carousel, [photo(), video(1)]).message != nil)
        #expect(await create(.carousel, (0..<10).map(photo)).message != nil)
        // Kinder than the server for now (backend#1017): one photo, and only
        // a photo.
        #expect(await create(.carousel, [photo()]).message != nil)
    }

    /// Long clips are the server's to take (backend#1017): never a reason here.
    @Test func aClipsLengthIsNeverAReason() async {
        var long = video(1)
        long.durationSeconds = 170
        #expect(await create(.carousel, [photo(), long]).message != nil)
        #expect(await create(.mainVideo, [long]).message != nil)
    }

    @Test func aCarouselHoldsTwoToTen() async {
        for refused in [await create(.carousel, []), await create(.carousel, [video()])] {
            #expect(refused.error?.message?.hasPrefix("PST-2001") == true)
            #expect(refused.error?.code == .invalidArgument)
        }
        let eleven = await create(.carousel, (0..<11).map(photo))
        #expect(eleven.error?.message?.hasPrefix("PST-2002") == true)
    }

    @Test func aVideoCarriesItsStillAndEverythingItsSize() async {
        var bare = video(1)
        bare.thumbnailURL = ""
        #expect(await create(.mainVideo, [bare]).error?.message?.hasPrefix("PST-3001") == true)
        #expect(await create(.carousel, [photo(), bare]).error?.message?.hasPrefix("PST-3001") == true)
        var flat = photo()
        flat.height = 0
        #expect(await create(.carousel, [photo(), flat]).error?.message?.hasPrefix("PST-3004") == true)
        #expect(await create(.mainVideo, [flat]).error?.message?.hasPrefix("PST-3004") == true)
    }

    @Test func aCaptionIsCountedInScalarsAndItsPeopleByTheirLinks() async {
        #expect(await create(.textOnly, [], caption: String(repeating: "a", count: 2_200)).message != nil)
        let long = await create(.textOnly, [], caption: String(repeating: "👨‍👩‍👧‍👦", count: 315))
        #expect(long.error?.message?.hasPrefix("PST-9004") == true)

        let people = (0..<20).map { "[@p\($0)](profile:prof-\($0))" }.joined(separator: " ")
        #expect(await create(.textOnly, [], caption: people + " [@me](profile:\(author))").message != nil)
        let crowd = await create(.textOnly, [], caption: people + " [@one](profile:prof-more)")
        #expect(crowd.error?.message?.hasPrefix("PST-9004") == true)
    }

    /// Only a link mentions: the bare handle of someone who takes no mentions
    /// is words.
    @Test func onlyALinkAsksWhoCanMention() async {
        #expect(await create(.textOnly, [], caption: "hi @closed").message != nil)
        let refused = await create(.textOnly, [], caption: "hi [@closed](profile:prof-closed)")
        #expect(refused.error?.message?.hasPrefix("PST-1009") == true)
        #expect(refused.error?.code == .permissionDenied)
        #expect(MockPostRules.mentionedProfiles(in: "[@a](profile:1) @b [@c](profile:2), [@a](profile:1) [@d](profile:") == ["1", "2"])
    }

    /// The kind a post was created as is the one it reads back as, whatever
    /// comes first in it.
    @Test func aPostReadsBackAsTheKindItWasCreatedAs() async throws {
        let client = client()
        var request = Post_V1_CreatePostRequest()
        request.profileID = author
        request.kind = .carousel
        request.attachments = [video(), photo(1)]
        let created = try #require(await client.createPost(request: request, headers: [:]).message)
        var read = Post_V1_GetPostRequest()
        read.postID = created.postID
        #expect(await client.getPost(request: read, headers: [:]).message?.kind == .carousel)
    }

    /// An edit goes through the same rules.
    @Test func anEditIsHeldToTheSameRules() async throws {
        let client = client()
        var request = Post_V1_CreatePostRequest()
        request.profileID = author
        request.kind = .carousel
        request.attachments = [photo(), photo(1)]
        let created = try #require(await client.createPost(request: request, headers: [:]).message)
        var edit = Post_V1_UpdatePostRequest()
        edit.postID = created.postID
        edit.profileID = author
        edit.attachments = (0..<11).map(photo)
        #expect(await client.updatePost(request: edit, headers: [:]).error?.message?.hasPrefix("PST-2002") == true)
        edit.attachments = request.attachments
        edit.caption = String(repeating: "a", count: 2_201)
        #expect(await client.updatePost(request: edit, headers: [:]).error?.message?.hasPrefix("PST-9004") == true)
        edit.caption = "Shorter"
        #expect(await client.updatePost(request: edit, headers: [:]).message?.success == true)
    }
}
