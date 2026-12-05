import AuthInterface
import CoreContracts
import CoreModels
import CoreNetworking
import CoreNetworkingMocks
import DesignSystem
import Foundation
import Testing
import UIKit
@testable import Chat

/// The conversation list when the last message is a shared post (#2722):
/// "Sent a post", "Lena: Sent a post" or "You sent a post", and a small
/// tile — the cover, a text glyph, nothing for an unavailable post — behind
/// `-chat-post-share`.
@MainActor
struct SharedPostInboxTests {
    private struct Session: AuthSessionProviding {
        func currentState() async -> AuthState { .authenticated(AccountID(MockAuthService.accountID)) }
        func stateUpdates() async -> AsyncStream<AuthState> {
            AsyncStream { $0.yield(.authenticated(AccountID(MockAuthService.accountID))); $0.finish() }
        }
        func logout() async {}
    }

    private static let lena = SharedPostPreview.Author(
        profileID: ProfileID("prof-lena"), handle: "lena", displayName: "Lena Klein", avatarURL: nil, isFriend: false
    )
    private static let cover = URL(string: "mock://cover/post-photo")
    private static let photo = SharedPost.available(SharedPostPreview(
        postID: "post-photo", author: lena, content: .media(.init(kind: .photo, coverURL: cover))
    ))
    private static let text = SharedPost.available(SharedPostPreview(
        postID: "post-text", author: lena, content: .text(.init(excerpt: "Weekend build log"))
    ))
    private static let gone = SharedPost.unavailable(postID: "post-gone")

    private static func row(
        _ post: SharedPost?, mine: Bool = false, group: Bool = false, last: String = SharedPost.summary
    ) -> Conversation {
        Conversation(
            id: ConversationID(group ? "grp" : "dm"), title: group ? "Night walk" : "Lena Klein",
            lastMessage: last, lastActivityAt: Date(), otherMemberIDs: [ProfileID("prof-lena")],
            lastMessageIsMine: mine, kind: group ? .group : .direct,
            identity: group ? ConversationIdentity(name: "Night walk", photoURL: nil, memberCount: 4) : nil,
            lastMessageSenderName: group && !mine ? "Lena Klein" : nil,
            lastSharedPost: post
        )
    }

    private static func model(_ conversation: Conversation, flag: Bool = true) -> ConversationDisplayModel {
        ConversationDisplayModel(conversation: conversation, drawsSharedPosts: flag)
    }

    // MARK: - The preview line

    @Test func aDirectShareReadsSentAPost() {
        #expect(Self.model(Self.row(Self.photo)).previewLine == "Sent a post")
        #expect(Self.model(Self.row(Self.photo, mine: true)).previewLine == "You sent a post")
    }

    @Test func aGroupShareNamesItsSenderButNeverSignsTheViewersTwice() {
        #expect(Self.model(Self.row(Self.text, group: true)).previewLine == "Lena: Sent a post")
        #expect(Self.model(Self.row(Self.text, mine: true, group: true)).previewLine == "You sent a post")
    }

    /// The note is the last message: it wins, as any text does.
    @Test func theNoteWins() {
        let model = Self.model(Self.row(nil, last: "This is so you 😂"))
        #expect(model.previewLine == "This is so you 😂")
        #expect(model.sharedPostThumb == nil)
    }

    /// Flag off: today's "Shared a post", no tile.
    @Test func flagOffReadsAsBefore() {
        let model = Self.model(Self.row(Self.photo, group: true), flag: false)
        #expect(model.previewLine == "Lena: Shared a post")
        #expect(model.sharedPostThumb == nil)
    }

    // MARK: - The tile

    @Test func theTileIsTheCoverATextGlyphOrNothing() {
        #expect(Self.model(Self.row(Self.photo)).sharedPostThumb == .cover(Self.cover))
        #expect(Self.model(Self.row(Self.text)).sharedPostThumb == .text)
        let unavailable = Self.model(Self.row(Self.gone))
        #expect(unavailable.sharedPostThumb == nil)
        #expect(unavailable.previewLine == "Sent a post", "the words stay: something was sent")
    }

    @Test func theRowDrawsATwentyEightPointTileBeforeTheTime() throws {
        let rowView = ConversationRowView(frame: CGRect(x: 0, y: 0, width: 402, height: 80))
        rowView.configure(with: Self.model(Self.row(Self.photo)))
        rowView.layoutIfNeeded()
        #expect(rowView.debugSharedPostTile == "cover")
        let tile = try #require(Self.find(ConversationSharedPostTile.self, in: rowView))
        #expect(tile.bounds.size == CGSize(width: 28, height: 28))
        let time = rowView.debugTimeLabel.convert(rowView.debugTimeLabel.bounds, to: rowView)
        let gap = time.minX - tile.convert(tile.bounds, to: rowView).maxX
        #expect(gap >= 0 && gap <= Spacing.md + 0.5, "at the trailing end, just before the time: \(gap)")

        // The words keep their friends mark beside a tile.
        rowView.configure(with: Self.model(Self.row(Self.photo)), mark: .friends)
        rowView.layoutIfNeeded()
        #expect(rowView.debugTitleLabel.debugShowsGlyph, "the friends mark went")

        rowView.configure(with: Self.model(Self.row(Self.text)))
        #expect(rowView.debugSharedPostTile == "text")
        rowView.configure(with: Self.model(Self.row(Self.gone)))
        #expect(rowView.debugSharedPostTile == nil)
        rowView.configure(with: Self.model(Self.row(nil, last: "hi")))
        #expect(rowView.debugSharedPostTile == nil)
    }

    private static func find<View: UIView>(_ type: View.Type, in view: UIView) -> View? {
        if let match = view as? View { return match }
        return view.subviews.lazy.compactMap { find(type, in: $0) }.first
    }

    // MARK: - From the wire, and on the device

    private func repository() -> ChatRepository {
        let backend = MockBackend(
            persistence: UserDefaults(suiteName: "SharedPostInboxTests") ?? .standard,
            seedsGroups: true, seedsSharedPosts: true
        )
        let client = backend.makeRPCClient()
        return ChatRepository(
            chatClient: Chat_V1_ChatServiceClient(client: client),
            profileClient: Profile_V1_ProfileServiceClient(client: client),
            authSession: Session(),
            showsGroups: true
        )
    }

    /// The seeded rows read their last message's post off the inbox preview.
    @Test func theInboxRowsCarryTheirLastMessagesPost() async throws {
        let rows = try await repository().loadInbox(.inbox, after: nil).conversations
        func post(_ id: String) -> SharedPost? { rows.first { $0.id == ConversationID(id) }?.lastSharedPost }
        #expect(post("conv-1") == .unavailable(postID: MockSharedPosts.deletedPostID))
        #expect(post("conv-2")?.preview.map { if case .media = $0.content { true } else { false } } == true)
        #expect(post("conv-6")?.preview.map { if case .text = $0.content { true } else { false } } == true)
        #expect(post("conv-4") == nil, "its note came after: the note wins")
        #expect(rows.first { $0.id == ConversationID("conv-4") }?.lastMessage == "This is so you 😂")
        #expect(post("grp-hike") != nil)
        #expect(rows.first { $0.id == ConversationID("grp-printfair") }?.lastMessageIsMine == true)
    }

    /// The device keeps the row's post, and an older record without one
    /// still reads.
    @Test func theCacheKeepsTheRowsPost() throws {
        let record = ChatLocalCache.ConversationRecord(Self.row(Self.photo))
        let data = try JSONEncoder().encode(record)
        #expect(try JSONDecoder().decode(ChatLocalCache.ConversationRecord.self, from: data).conversation.lastSharedPost
                == Self.photo)
        var older = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        older.removeValue(forKey: "lastSharedPost")
        let legacy = try JSONSerialization.data(withJSONObject: older)
        #expect(try JSONDecoder().decode(ChatLocalCache.ConversationRecord.self, from: legacy).lastSharedPost == nil)
    }

    /// The viewer's own send updates the row at once: "You sent a post".
    @Test func sendingASharedPostUpdatesTheRow() {
        let message = ChatMessage(
            id: "m-1", senderID: ProfileID("me"), body: "", createdAt: Date(), isMine: true, sharedPost: Self.text
        )
        let sent = Self.row(nil, last: "hi").sending(message)
        #expect(sent.lastSharedPost == Self.text)
        #expect(Self.model(sent).previewLine == "You sent a post")
    }
}
