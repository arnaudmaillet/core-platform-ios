import CoreContracts
import CoreModels
import CoreNetworkingMocks
import Foundation
import SwiftProtobuf
import Testing
@testable import CoreNetworking

/// A shared post on the chat wire (#2718): one undeclared field, the
/// sender's reference on a send, the post resolved for the reader on a
/// message and on the inbox's preview.
struct SharedPostWireTests {
    private let author = SharedPostPreview.Author(
        profileID: ProfileID("prof-7"), handle: "lena.k", displayName: "Léna K & co + friends",
        avatarURL: URL(string: "https://picsum.photos/seed/lena/200/200"), isFriend: true
    )

    private func preview(_ content: SharedPostPreview.Content) -> SharedPost {
        .available(SharedPostPreview(postID: "post-12", author: author, content: content))
    }

    private var everyKind: [SharedPost] {
        [
            preview(.media(.init(kind: .photo, coverURL: URL(string: "https://cdn.example/p.jpg?w=1080&h=1350"),
                                 pixelWidth: 1080, pixelHeight: 1350))),
            preview(.media(.init(kind: .video, coverURL: URL(string: "mock://frame0/?src=mock%3A%2F%2Fvideo%2F7"),
                                 pixelWidth: 720, pixelHeight: 1280, duration: 12.4))),
            preview(.media(.init(kind: .carousel, coverURL: URL(string: "https://cdn.example/c.jpg"),
                                 pixelWidth: 1080, pixelHeight: 1080, pageCount: 4))),
            preview(.text(.init(excerpt: "1 + 1 = 2 & 50% of \"quotes\"?\nSecond line #tag"))),
            preview(.text(.init(excerpt: "Listen to this", hasVoice: true))),
            preview(.text(.init(excerpt: "Join us", isShowcase: true))),
            .unavailable(postID: "post-gone"),
        ] + dated
    }

    /// The bubble's date line and voice length (#2720) ride along.
    private var dated: [SharedPost] {
        let day = Date(timeIntervalSince1970: 1_764_892_800.25)
        return [
            .available(SharedPostPreview(
                postID: "post-13", author: author,
                content: .text(.init(excerpt: "Hear me", hasVoice: true, voiceDuration: 42.5)), publishedAt: day
            )),
            .available(SharedPostPreview(
                postID: "post-14", author: author,
                content: .media(.init(kind: .photo, coverURL: nil, pixelWidth: 10, pixelHeight: 20)), publishedAt: day
            )),
        ]
    }

    @Test func everyKindRoundTrips() {
        for post in everyKind {
            #expect(SharedPostWire.decode(SharedPostWire.encode(.resolved(post))) == .resolved(post))
        }
        let reference = SharedPostWire.Value.reference(postID: "p 1+2")
        #expect(SharedPostWire.decode(SharedPostWire.encode(reference)) == reference)
    }

    @Test func theReferenceRidesASendAndTheResolvedPostAMessageAndAPreview() throws {
        var send = Chat_V1_SendMessageRequest()
        send.conversationID = "conv-0"
        send.body = ""
        SharedPostWire.writeReference("post-12", to: &send)
        let sent = try Chat_V1_SendMessageRequest(serializedBytes: try send.serializedData())
        #expect(SharedPostWire.value(in: sent) == .reference(postID: "post-12"))
        #expect(sent.conversationID == "conv-0")
        #expect(sent.mediaRef.isEmpty, "a shared post is never a media message")

        for post in everyKind {
            var view = Chat_V1_MessageView()
            view.messageID = "m1"
            SharedPostWire.write(post, to: &view)
            let read = try Chat_V1_MessageView(serializedBytes: try view.serializedData())
            #expect(SharedPostWire.sharedPost(in: read) == post)
            #expect(read.messageID == "m1")

            var preview = Chat_V1_MessagePreview()
            SharedPostWire.write(post, to: &preview)
            let row = try Chat_V1_MessagePreview(serializedBytes: try preview.serializedData())
            #expect(SharedPostWire.sharedPost(in: row) == post)
        }
    }

    /// A reference the server never resolved reveals nothing.
    @Test func anUnresolvedReferenceReadsAsUnavailable() {
        var view = Chat_V1_MessageView()
        SharedPostWire.writeReference("post-12", to: &view)
        #expect(SharedPostWire.sharedPost(in: view) == .unavailable(postID: "post-12"))
        #expect(SharedPostWire.sharedPost(in: Chat_V1_MessageView()) == nil, "a plain message carries none")
    }

    @Test func aShapeThisBuildDoesntKnowIsUnavailableNeverSomethingElse() {
        #expect(SharedPostWire.decode("cpshare://v1/poll?id=p9") == .resolved(.unavailable(postID: "p9")))
        // A media or a text with no author shows nothing of the post.
        #expect(SharedPostWire.decode("cpshare://v1/media?id=p9&k=photo&c=x") == .resolved(.unavailable(postID: "p9")))
        #expect(SharedPostWire.decode("cpshare://v1/text?id=p9&t=hi") == .resolved(.unavailable(postID: "p9")))
        #expect(SharedPostWire.decode("cpshare://v1/media?id=p9&k=gif&ai=a") == .resolved(.unavailable(postID: "p9")))
        // Not ours, or no post at all.
        #expect(SharedPostWire.decode("cpmedia://v1?kind=image") == nil)
        #expect(SharedPostWire.decode("cpshare://v1/post") == nil)
        #expect(SharedPostWire.decode("cpshare://v2/post?id=p9") == nil)
    }

    /// The mock's corpus has a readable post for every kind a card draws,
    /// and a deleted one.
    @Test func theMockSeedsEveryKind() {
        let backendDataset = MockSocialDataset()
        let shared = MockSharedPosts.corpus(backendDataset, mayRead: { _, _ in true }, areFriends: { _, _ in false })
        #expect(Set(shared.seeds.keys) == Set(MockSharedPosts.SeedKind.allCases))
        #expect(shared.resolve(MockSharedPosts.deletedPostID, MockSocialDataset.viewerProfileID)
            == .unavailable(postID: MockSharedPosts.deletedPostID))
        let photo = shared.resolve(shared.seeds[.photo] ?? "", MockSocialDataset.viewerProfileID)
        guard case .media(let media) = photo.preview?.content else {
            Issue.record("the photo seed reads as \(photo)")
            return
        }
        #expect(media.kind == .photo)
        #expect(media.pixelWidth > 0 && media.pixelHeight > 0)
        // A reader the rule refuses reads nothing of it.
        let refused = MockSharedPosts.corpus(backendDataset, mayRead: { _, _ in false }, areFriends: { _, _ in true })
        let photoID = shared.seeds[.photo] ?? ""
        #expect(refused.resolve(photoID, "prof-x") == .unavailable(postID: photoID))
    }
}
