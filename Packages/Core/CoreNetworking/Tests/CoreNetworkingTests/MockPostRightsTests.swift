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
        #expect(rights.applied(to: view, readers: ["prof-9"], allowsSaving: false).downloadsDisabled)
        #expect(rights.applied(to: view, readers: [], allowsSaving: false).downloadsDisabled, "a guest too")
        #expect(!rights.applied(to: view, readers: ["prof-3"], allowsSaving: false).downloadsDisabled)
        #expect(!rights.applied(to: view, readers: ["prof-9"], allowsSaving: true).downloadsDisabled)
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
}
