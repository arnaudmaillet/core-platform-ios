import AuthInterface
import CoreContracts
import CoreModels
import CoreNetworking
import CoreNetworkingMocks
import Foundation
import Testing
@testable import Chat

/// A post shared in a conversation (#2718): a message of its own, the note
/// right after it, resolved for the reader at every read — behind
/// `-chat-post-share`, drawn as "Shared a post" until its bubble (#2720).
struct SharedPostMessageTests {
    private struct Session: AuthSessionProviding {
        func currentState() async -> AuthState { .authenticated(AccountID(MockAuthService.accountID)) }
        func stateUpdates() async -> AsyncStream<AuthState> {
            AsyncStream { $0.yield(.authenticated(AccountID(MockAuthService.accountID))); $0.finish() }
        }
        func logout() async {}
    }

    private static let stranger = "prof-stranger"

    private func make(seedsSharedPosts: Bool = true) -> (ChatRepository, MockBackend) {
        let backend = MockBackend(
            persistence: UserDefaults(suiteName: "SharedPostMessageTests") ?? .standard,
            seedsGroups: true, seedsSharedPosts: seedsSharedPosts
        )
        let client = backend.makeRPCClient()
        let repository = ChatRepository(
            chatClient: Chat_V1_ChatServiceClient(client: client),
            profileClient: Profile_V1_ProfileServiceClient(client: client),
            authSession: Session()
        )
        return (repository, backend)
    }

    /// Conversation `id` as `reader` reads it, straight off the wire.
    private func history(_ id: ConversationID, as reader: String, on backend: MockBackend) async throws
        -> [Chat_V1_MessageView] {
        var request = Chat_V1_GetHistoryRequest()
        request.conversationID = id.rawValue
        request.requesterID = reader
        let response = await Chat_V1_ChatServiceClient(client: backend.makeRPCClient())
            .getHistory(request: request, headers: [:])
        return try #require(response.message).messages
    }

    private func seededShares(_ repository: ChatRepository) async throws -> [SharedPost] {
        let first = try await repository.loadMessages(in: ConversationID("conv-0"))
        let second = try await repository.loadMessages(in: ConversationID("conv-1"))
        return (first + second).compactMap(\.sharedPost)
    }

    // MARK: - The model

    @Test func theSixSeededKindsDecode() async throws {
        let (repository, _) = make()
        let shares = try await seededShares(repository)
        let kinds = shares.compactMap { share -> String? in
            switch share.preview?.content {
            case .media(let media): media.kind.rawValue
            case .text(let text): text.isShowcase ? "showcase" : text.hasVoice ? "voiceText" : "text"
            case nil: nil
            }
        }
        #expect(Set(kinds) == ["photo", "video", "carousel", "text", "voiceText", "showcase"])
        #expect(shares.count { $0.preview == nil } == 1, "one unavailable post")
        for share in shares {
            guard let preview = share.preview else { continue }
            #expect(!preview.author.handle.isEmpty)
            #expect(!preview.author.displayName.isEmpty)
            switch preview.content {
            case .media(let media):
                #expect(media.coverURL != nil)
                #expect(media.kind != .carousel || media.pageCount > 1)
                #expect(media.kind == .photo ? media.duration == nil : true)
            case .text(let text):
                #expect(!text.excerpt.isEmpty)
                #expect(text.excerpt.count <= SharedPostPreview.excerptLimit)
            }
        }
    }

    /// `-chat-post-share` off: the text fallback; on, the bubble (#2720)
    /// with no words of its own.
    @Test func aSharedPostReadsAsTheTextFallbackWithTheFlagOff() async throws {
        let (repository, _) = make()
        let message = try #require(
            try await repository.loadMessages(in: ConversationID("conv-0")).first { $0.sharedPost != nil }
        )
        #expect(message.body.isEmpty)
        #expect(message.summary == "Shared a post")
        let off = MessageDisplayModel(message: message, drawsSharedPosts: false)
        #expect(off.body == "Shared a post")
        #expect(off.sharedPost == nil)
        let on = MessageDisplayModel(message: message, drawsSharedPosts: true)
        #expect(on.body.isEmpty)
        #expect(on.sharedPost == message.sharedPost)
        // The inbox row whose last message is a shared post says so (#2722).
        let rows = try await repository.loadInbox(.inbox, after: nil).conversations
        #expect(rows.first { $0.id == ConversationID("conv-1") }?.lastMessage == "Shared a post")
    }

    @Test func theCacheKeepsTheResolvedPost() async throws {
        let (repository, _) = make()
        let message = try #require(
            try await repository.loadMessages(in: ConversationID("conv-0")).first { $0.sharedPost?.preview != nil }
        )
        #expect(ChatLocalCache.MessageRecord(message).message == message)
    }

    // MARK: - The send

    /// Two people (one with a DM, one without) and a group, with a note: in
    /// each, the post and then the note, in that order.
    @Test func aShareSendsThePostThenTheNoteInEachConversation() async throws {
        let (repository, backend) = make()
        let post = try #require(try await seededShares(repository).first { $0.preview != nil })
        let friend = ProfileID(backend.dataset.authors[1].profileID)
        let recipients: [ChatShareRecipient] = [
            .profile(friend), .profile(ProfileID(Self.stranger)), .conversation(ConversationID("grp-hike"))
        ]
        let deliveries = try await repository.share(post, note: "  This one! ", with: recipients)

        #expect(deliveries.map(\.recipient) == recipients)
        let landed = try deliveries.map { try $0.result.get() }
        #expect(landed[0] == ConversationID("conv-1"), "the DM already open is reused")
        #expect(landed[2] == ConversationID("grp-hike"))
        for id in landed {
            let tail = try await repository.loadMessages(in: id).suffix(2)
            #expect(tail.first?.sharedPost?.postID == post.postID)
            #expect(tail.first?.body == "")
            #expect(tail.last?.body == "This one!")
            #expect(tail.last?.sharedPost == nil)
            #expect(tail.allSatisfy { $0.isMine })
        }
        // On the wire: two sends per conversation, nothing else.
        let sends = backend.bff.recordedRequests.filter { $0.path == "/chat.v1.ChatService/SendMessage" }
        #expect(sends.count == 6)
    }

    @Test func aShareToSomeoneWithNoConversationOpensIt() async throws {
        let (repository, backend) = make()
        let post = try #require(try await seededShares(repository).first { $0.preview != nil })
        let before = try await repository.loadInbox(.inbox, after: nil).conversations.map(\.id)
        let delivery = try #require(
            try await repository.share(post, note: nil, with: [.profile(ProfileID(Self.stranger))]).first
        )
        let id = try delivery.result.get()
        #expect(!before.contains(id))
        #expect(backend.bff.recordedRequests.contains { $0.path == "/chat.v1.ChatService/OpenDirectConversation" })
        let messages = try await repository.loadMessages(in: id)
        #expect(messages.count == 1, "no note, no second message")
        #expect(messages.first?.sharedPost?.postID == post.postID)
        let after = try await repository.loadInbox(.inbox, after: nil).conversations
        #expect(after.first { $0.id == id }?.lastMessage == "Shared a post")
    }

    // MARK: - Read-time visibility

    @Test func aPostDeletedAfterTheSendReadsUnavailable() async throws {
        let (repository, backend) = make()
        let post = try #require(try await seededShares(repository).first { $0.preview != nil })
        let id = try #require(
            try await repository.share(post, note: nil, with: [.profile(ProfileID(Self.stranger))]).first
        ).result.get()
        #expect(try await repository.loadMessages(in: id).last?.sharedPost?.preview != nil)

        var delete = Post_V1_DeletePostRequest()
        delete.postID = post.postID
        delete.profileID = try #require(post.preview).author.profileID.rawValue
        _ = try await Post_V1_PostServiceClient(client: backend.makeRPCClient())
            .deletePost(request: delete, headers: [:]).result.get()

        let after = try #require(try await repository.loadMessages(in: id).last?.sharedPost)
        #expect(after == .unavailable(postID: post.postID), "nothing of the post: no media, no text, no author")
    }

    /// The same reader, the same conversation: a public author's post shows,
    /// a private author's — whom the reader doesn't follow — doesn't.
    @Test func aPrivateAuthorsPostReadsUnavailableToANonFollower() async throws {
        let (repository, backend) = make()
        let viewer = MockSocialDataset.viewerProfileID
        let posts = backend.dataset.posts.filter { $0.authorProfileID != viewer && $0.parentID.isEmpty }
        let hidden = try #require(posts.first { backend.socialServices.isPrivate($0.authorProfileID) })
        let shown = try #require(posts.first {
            !backend.socialServices.isPrivate($0.authorProfileID)
                && backend.socialServices.mayReadPost($0.postID, readers: [Self.stranger], privacy: true)
        })
        let id = try #require(try await repository.share(
            .unavailable(postID: shown.postID), note: nil, with: [.profile(ProfileID(Self.stranger))]
        ).first).result.get()
        _ = try await repository.share(.unavailable(postID: hidden.postID), note: nil, with: [.conversation(id)])

        let read = try await history(id, as: Self.stranger, on: backend).compactMap(SharedPostWire.sharedPost(in:))
        #expect(read.first { $0.postID == shown.postID }?.preview != nil)
        #expect(read.first { $0.postID == hidden.postID } == .unavailable(postID: hidden.postID))
    }

    // MARK: - The flag

    @Test func flagOffNothingChanges() async throws {
        let (off, _) = make(seedsSharedPosts: false)
        let (on, _) = make(seedsSharedPosts: true)
        for id in [ConversationID("conv-0"), ConversationID("conv-1")] {
            let without = try await off.loadMessages(in: id)
            #expect(without.allSatisfy { $0.sharedPost == nil })
            let with = try await on.loadMessages(in: id).filter { $0.sharedPost == nil }
            #expect(with.map(\.id) == without.map(\.id), "the flag only adds the shares")
        }
        let rows = try await off.loadInbox(.inbox, after: nil).conversations
        #expect(!rows.contains { $0.lastMessage == "Shared a post" })
    }
}
