import Connect
import CoreContracts
import CoreModels
import CoreNetworking
import Testing
@testable import CoreNetworkingMocks

/// What a post says of what its reader may do with it (#3111): whether they
/// may save it, and the sound it is linked to.
struct MockPostRightsTests {
    private static func view(by author: String) -> Post_V1_PostView {
        var view = Post_V1_PostView()
        view.postID = "p"
        view.profileID = author
        return view
    }

    @Test func aRefusalIsForEveryoneButTheAuthor() {
        let rights = MockPostRights()
        let view = Self.view(by: "prof-3")
        var refuses = MockSocialServices.defaultInteractionSettings
        refuses.allowDownloads = false
        let allows = MockSocialServices.defaultInteractionSettings
        #expect(rights.applied(to: view, readers: ["prof-9"], settings: refuses).downloadsDisabled)
        #expect(rights.applied(to: view, readers: [], settings: refuses).downloadsDisabled, "a guest too")
        #expect(!rights.applied(to: view, readers: ["prof-3"], settings: refuses).downloadsDisabled)
        #expect(!rights.applied(to: view, readers: ["prof-9"], settings: allows).downloadsDisabled)
    }

    /// The corpus holds photographs and clips of both kinds.
    @Test func theCorpusSeedsPostsThatMayBeSavedAndPostsThatMayNot() {
        let media = MockBackend().dataset.posts.filter { $0.media != nil }
        for refused in [true, false] {
            let posts = media.filter { MockPostRights.authorsRefusingSaves.contains($0.authorProfileID) == refused }
            let clips = posts.filter { MockMediaFixtures.isVideoURL($0.media?.url ?? "") }
            #expect(!clips.isEmpty, "refused: \(refused)")
            #expect(clips.count < posts.count, "photographs too, refused: \(refused)")
        }
    }

    @Test func theSeededAuthorsRefuseAndKeepTheirOtherDefaults() throws {
        let settings = try #require(MockPostRights.seededInteractionSettings["prof-3"])
        #expect(!settings.allowDownloads)
        #expect(settings.allowSoundReuse && settings.comments == .everyone)
        #expect(MockPostRights.seededInteractionSettings["prof-13"]?.comments == .followers)
    }

    @Test(arguments: [PostSoundReference.Origin.original, .reused])
    func aLinkToASoundTravelsWhole(origin: PostSoundReference.Origin) {
        var view = Post_V1_PostView()
        view.audioRef = PostSoundWire.message(for: PostSoundReference(id: "sound-7", origin: origin))
        #expect(PostSoundWire.reference(in: view) == PostSoundReference(id: "sound-7", origin: origin))
    }

    /// The server reads a link without a kind, or without an id, as none.
    @Test func anUnfinishedLinkIsNone() {
        var view = Post_V1_PostView()
        #expect(PostSoundWire.reference(in: view) == nil)
        view.audioRef.audioID = "sound-7"
        #expect(PostSoundWire.reference(in: view) == nil)
        view.audioRef = Post_V1_AudioReference()
        view.audioRef.audioKind = .reused
        #expect(PostSoundWire.reference(in: view) == nil)
    }

    // MARK: - A post made with a sound (#3113)

    private func posts(_ backend: MockBackend) -> Post_V1_PostServiceClient {
        Post_V1_PostServiceClient(
            client: ConnectClientFactory.makeUnauthenticated(host: "https://mock.bff.local", httpClient: backend.bff)
        )
    }

    private func request(sound: String, pages: Int = 1) -> Post_V1_CreatePostRequest {
        var request = Post_V1_CreatePostRequest()
        request.profileID = MockSocialDataset.viewerProfileID
        request.kind = .carousel
        request.attachments = (0..<pages).map { page in
            var attachment = Post_V1_MediaAttachmentInput()
            attachment.cdnURL = "mock://photo/\(page)"
            attachment.mimeType = "image/jpeg"
            (attachment.width, attachment.height) = (1080, 1350)
            return attachment
        }
        request.audioRef = PostSoundWire.message(for: PostSoundReference(id: sound, origin: .reused))
        return request
    }

    @Test func aPostMadeWithASoundComesBackWithItsLinkAndEveryPage() async throws {
        let backend = MockBackend()
        let client = posts(backend)
        let sound = try #require(backend.dataset.posts.first { $0.authorProfileID == "prof-5" }?.postID)

        let created = try await client.createPost(request: request(sound: sound, pages: 3), headers: [:]).result.get()
        var publish = Post_V1_PublishPostRequest()
        publish.postID = created.postID
        publish.profileID = MockSocialDataset.viewerProfileID
        _ = try await client.publishPost(request: publish, headers: [:]).result.get()

        var read = Post_V1_GetPostRequest()
        read.postID = created.postID
        let view = try await client.getPost(request: read, headers: [:]).result.get()
        #expect(PostSoundWire.reference(in: view) == PostSoundReference(id: sound, origin: .reused))
        #expect(view.attachments.count == 3)
        #expect(backend.postStore.posts(withSound: sound) == [created.postID])
    }

    /// As post.v1 refuses it (PST-1008): nothing is stored.
    @Test func aSoundItsAuthorKeepsRefusesThePostMadeWithIt() async throws {
        let backend = MockBackend()
        let kept = try #require(MockPostRights.authorsKeepingTheirSounds.first)
        let sound = try #require(backend.dataset.posts.first { $0.authorProfileID == kept }?.postID)
        let answer = await posts(backend).createPost(request: request(sound: sound), headers: [:])
        #expect(answer.error?.code == .permissionDenied)
        #expect(answer.error?.message?.contains("PST-1008") == true)
        #expect(backend.postStore.createdCount == 0)
    }
}
