import CoreModels
import CoreStorage
import DesignSystem
import Foundation
import Testing
import TestSupport
import UIKit
@testable import Chat
@testable import ThreadKit

/// The thread's first-load skeleton through the REAL driver and view model
/// (#2893): a thread with no copy on the device says nothing until its fetch
/// answers. The screen's own tests drive a fake that announces `.loading`,
/// so the bones passed there and never showed in the app.
@MainActor
struct ConversationThreadSkeletonTests {
    /// A repository whose messages answer only once the test releases them:
    /// a slow network the test controls.
    private actor SlowMessages: ChatProviding {
        private let messages: [ChatMessage]
        private let (gate, opener) = AsyncStream<Void>.makeStream()

        init(_ messages: [ChatMessage]) { self.messages = messages }

        /// The network answers.
        nonisolated func release() { opener.finish() }

        func loadMessages(in conversationID: ConversationID) async throws -> [ChatMessage] {
            for await _ in gate {}
            return messages
        }

        func viewerProfileID() async throws -> ProfileID { ProfileID("me") }
        func loadConversations() async throws -> [Conversation] { [] }
        func send(_ body: String, to conversationID: ConversationID, replyingTo replyToID: String?) async throws -> ChatMessage {
            ChatMessage(id: "sent", senderID: ProfileID("me"), body: body, createdAt: Date(), isMine: true)
        }
        func markRead(_ conversationID: ConversationID, upTo messageID: String) async throws {}
        func directConversation(with profileID: ProfileID) async throws -> ConversationID { ConversationID("dm") }
    }

    private static let twoMessages = [
        ChatMessage(id: "m1", senderID: ProfileID("them"), body: "Are you around?", createdAt: Date(), isMine: false),
        ChatMessage(id: "m2", senderID: ProfileID("me"), body: "On my way", createdAt: Date(), isMine: true),
    ]

    /// A presence store of its own, so no other test's memory leaks in.
    private static func freshPresence() throws -> SectionPresenceStore {
        SectionPresenceStore(
            defaults: try #require(UserDefaults(suiteName: "thread-skeleton-\(UUID().uuidString)")), scope: StorageScope()
        )
    }

    /// The conversation `id` as the builder makes it, on screen in a window,
    /// its composer resting on a keyboard parked below the screen (see
    /// `ConversationThreadViewControllerTests.makeScreen`).
    private static func open(
        _ id: String, over repository: SlowMessages, presence: SectionPresenceStore, clock: LoadingClock
    ) throws -> (ConversationThreadViewController, UIWindow) {
        let builder = ChatFeatureBuilder(dependencies: .testing(repository: repository, presence: presence))
        let built = builder.makeConversationViewController(for: ConversationID(id))
        let screen = try #require(built as? ConversationThreadViewController)
        screen.skeletonClock = clock
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = UINavigationController(rootViewController: screen)
        window.isHidden = false
        _ = ComposerProbes.fakeKeyboard(in: screen.view, for: screen.debugComposeBar, top: window.bounds.height + 100)
        screen.view.layoutIfNeeded()
        return (screen, window)
    }

    /// The bottom of the list's last row, on screen.
    private static func lastRowBottom(in screen: ConversationThreadViewController) -> CGFloat? {
        let stream = screen.collectionView
        stream.layoutIfNeeded()
        guard let section = (0..<stream.numberOfSections).last(where: { stream.numberOfItems(inSection: $0) > 0 }),
              let row = stream.layoutAttributesForItem(
                  at: IndexPath(item: stream.numberOfItems(inSection: section) - 1, section: section)
              ) else { return nil }
        return stream.convert(row.frame, to: screen.view).maxY
    }

    /// The composer's top, on screen.
    private static func composerTop(in screen: ConversationThreadViewController) -> CGFloat {
        let bar = screen.debugComposeBar
        bar.superview?.layoutIfNeeded()
        return bar.convert(bar.bounds, to: screen.view).minY
    }

    /// A thread with messages whose first load outlasts the gate's delay
    /// shows its bones — as many as it had, the day chip's over them — at
    /// the bottom, just above the composer, where its newest messages land;
    /// the messages then come in by the kit's cross-fade, in the same place.
    @Test func aSlowThreadShowsItsBonesAtTheTailAndItsMessagesCrossFadeInThere() async throws {
        let presence = try Self.freshPresence()
        presence.remember(2, screen: "thread.c-slow", section: "messages")
        let network = SlowMessages(Self.twoMessages)
        let time = ManualLoadingClock()
        let (screen, window) = try Self.open("c-slow", over: network, presence: presence, clock: time.clock)
        defer { window.isHidden = true }
        #expect(screen.debugSkeletonRowCount == 0, "bones before the delay")

        time.advance(LoadingTiming.skeletonDelay)
        #expect(screen.debugSkeletonRowCount == 2, "the thread's remembered count of bones")
        #expect(screen.debugShowsSkeletonDay)
        let boneBottom = try #require(Self.lastRowBottom(in: screen))
        let composerTopThen = Self.composerTop(in: screen)
        let boneGap = composerTopThen - boneBottom
        #expect(boneGap >= 0 && boneGap < 40, "the bones stood \(boneGap) pt above the composer, not just over it")

        // Well past the bones' minimum, so the answer lands the moment it
        // comes. ⚠️ NOT BY EXACTLY THE MINIMUM: 0.15 + 0.3 − 0.15 falls an ulp
        // short of 0.3, and the reveal then waits on a clock nothing steps.
        time.advance(LoadingTiming.minimum * 2)
        network.release()
        let landed = await settle {
            screen.dataSource.snapshot().itemIdentifiers.contains { if case .message = $0 { true } else { false } }
        }
        #expect(landed, "the messages never landed")
        #expect(screen.debugSkeletonRowCount == 0)
        #expect(screen.debugBonesCrossfades == 1, "the bones popped out instead of cross-fading")
        let messageBottom = try #require(Self.lastRowBottom(in: screen))
        // Measured from the composer, which the bones and the messages both
        // rest on (the test host settles its height a few points between the two).
        let landing = (composerTopThen - boneBottom) - (Self.composerTop(in: screen) - messageBottom)
        #expect(abs(landing) < 1, "the newest message landed \(landing) pt from the last bone")
    }

    /// A thread never opened on this device (count unknown) draws the
    /// viewport's count of bones, not nothing; ten seconds on, it says it is
    /// taking longer, with Try Again.
    @Test func aThreadNeverOpenedDrawsTheViewportsCountOfBones() throws {
        let network = SlowMessages(Self.twoMessages)
        let time = ManualLoadingClock()
        let (screen, window) = try Self.open("c-new", over: network, presence: try Self.freshPresence(), clock: time.clock)
        defer {
            network.release()
            window.isHidden = true
        }
        time.advance(LoadingTiming.skeletonDelay)
        let viewport = SnapCommentsLayout.skeletonPlaceholderCount(viewportHeight: screen.collectionView.bounds.height)
        #expect(viewport > 2)
        #expect(screen.debugSkeletonRowCount == viewport)
        #expect(screen.debugShowsSkeletonDay)

        time.advance(LoadingTiming.takingLonger)
        #expect(screen.debugSkeletonRowCount == 0)
        let status = try #require(ComposerProbes.firstView(EmptyStateView.self, in: screen.view))
        #expect(!status.isHidden)
        #expect(status.debugTitle == TakingLongerCopy.title)
    }

    /// A thread remembered empty keeps no bones: its empty state fades in
    /// when the fetch answers (#1773).
    @Test func aThreadRememberedEmptyDrawsNoBones() throws {
        let presence = try Self.freshPresence()
        presence.remember(0, screen: "thread.c-empty", section: "messages")
        let network = SlowMessages([])
        let time = ManualLoadingClock()
        let (screen, window) = try Self.open("c-empty", over: network, presence: presence, clock: time.clock)
        defer {
            network.release()
            window.isHidden = true
        }
        time.advance(LoadingTiming.skeletonDelay)
        #expect(screen.debugSkeletonRowCount == 0)
        #expect(!screen.debugShowsSkeletonDay)
    }
}
