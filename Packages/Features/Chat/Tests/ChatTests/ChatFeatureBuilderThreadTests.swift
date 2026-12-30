import CoreModels
import CoreNavigation
import CoreStorage
import DesignSystem
import Foundation
import Testing
import Transitions
import UIKit
@testable import Chat

/// A conversation is the text post's screen, Chat's own since #2380 —
/// for an existing thread, a draft and a shared link alike.
@MainActor
struct ChatFeatureBuilderThreadTests {
    private actor Stub: ChatProviding {
        func viewerProfileID() async throws -> ProfileID { ProfileID("me") }
        func loadConversations() async throws -> [Conversation] { [] }
        func loadMessages(in conversationID: ConversationID) async throws -> [ChatMessage] { [] }
        func send(_ body: String, to conversationID: ConversationID, replyingTo replyToID: String?) async throws -> ChatMessage {
            ChatMessage(id: "sent", senderID: ProfileID("me"), body: body, createdAt: Date(), isMine: true)
        }
        func markRead(_ conversationID: ConversationID, upTo messageID: String) async throws {}
        func directConversation(with profileID: ProfileID) async throws -> ConversationID { ConversationID("dm") }
    }

    /// The thread's footer has no emote strip any more (#680): the peer pill
    /// leads it, and the composer's emote button is the way to emotes.
    @Test func anExistingThreadIsTheTextPostsScreen() throws {
        let builder = ChatFeatureBuilder(dependencies: .testing(repository: Stub()))
        let built = builder.makeConversationViewController(for: ConversationID("c1"))
        let screen = try #require(built as? ConversationThreadViewController)
        #expect(screen.mode == .full)
    }

    @Test func aSharedLinkReachesTheScreenAsItsDraft() throws {
        let builder = ChatFeatureBuilder(dependencies: .testing(repository: Stub()))
        let built = builder.makeDraftConversationViewController(
            with: ProfileID("them"), displayName: "Ava", prefill: "https://example.test/p/1"
        )
        let screen = try #require(built as? ConversationThreadViewController)
        #expect(screen.prefill == "https://example.test/p/1")
    }

    /// The map flies a channel's thread out of its marker (#3229) — and only
    /// that one: every other thread, a channel's own from a card included,
    /// stays a pushed screen that UIKit's back leaves. The tab bar, the
    /// playback and the stack's swipe all read it off the type.
    @Test func onlyTheMapsChannelIsAFlightsDestination() throws {
        let builder = ChatFeatureBuilder(dependencies: .testing(repository: Stub()))
        let opening = ChannelOpening(channel: ChannelEmbed(conversationID: ConversationID("ch-1"), name: "Film"))
        let flown = try #require(
            builder.makeFlownChannelViewController(opening: opening) as? ConversationThreadViewController
        )
        #expect((flown as Any) is any ZoomTransitionDestination)
        #expect(flown.leaving == .ownGesture)
        #expect(!flown.hidesBottomBarWhenPushed && (flown as? any FlightDestination)?.concealsAppTabBar == true)

        for pushed in [
            builder.makeChannelViewController(opening: opening),
            builder.makeConversationViewController(for: ConversationID("ch-1")),
        ] {
            let thread = try #require(pushed as? ConversationThreadViewController)
            #expect(!((thread as Any) is any FlightDestination))
            #expect(thread.leaving == .nativeBack && thread.hidesBottomBarWhenPushed)
        }
    }
}
