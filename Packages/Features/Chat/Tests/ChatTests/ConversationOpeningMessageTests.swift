import CoreModels
import CoreStorage
import DesignSystem
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Chat
@testable import ThreadKit

/// A message's push opens its conversation at that message (#2722): the
/// bubble is brought into view instead of the tail. With no message named,
/// or one outside the loaded history, the conversation opens at its tail.
@MainActor
struct ConversationOpeningMessageTests {
    private final class Driver: ConversationThreadDriving {
        var onPhaseChange: ((ConversationThreadPhase) -> Void)?
        var onPeerChange: ((ConversationThreadPerson) -> Void)?
        var onViewerChange: ((ConversationThreadPerson) -> Void)?
        var onReplyStateChange: ((ConversationThreadReplyDraft?) -> Void)?
        var onActionNotice: ((String, String) -> Void)?
        var onPinnedChange: ((Bool?) -> Void)?
        var onLoadingOlderChange: ((Bool) -> Void)?
        let sendsMedia = false
        let messages: [ConversationThreadMessage]
        var openingMessageID: String?
        private(set) var openingReads = 0

        init(messages: [ConversationThreadMessage], opening: String?) {
            self.messages = messages
            openingMessageID = opening
        }

        func takeOpeningMessageID() -> String? {
            openingReads += 1
            defer { openingMessageID = nil }
            return openingMessageID
        }

        func viewDidLoad() {
            onPeerChange?(ConversationThreadPerson(id: ProfileID("them"), name: "Ava", avatarURL: nil))
            onPhaseChange?(.content(messages))
        }
        func refresh() {}
        func send(_ text: String) {}
        func beginReply(to messageID: String) {}
        func cancelReply() {}
        func forward(_ messageID: String) {}
        func delete(_ messageID: String) {}
        func didTapIdentity() {}
        func togglePinned() {}
        func pickMedia(_ source: ConversationThreadMediaSource, from presenter: UIViewController) {}
        func retry(_ messageID: String) {}
    }

    /// Forty messages, oldest first: far taller than the screen.
    private static let history: [ConversationThreadMessage] = (0..<40).map { index in
        ConversationThreadMessage(
            id: "m-\(index)", senderID: ProfileID(index.isMultiple(of: 2) ? "them" : "me"),
            body: "Message number \(index)", sentAt: Date(timeIntervalSince1970: TimeInterval(index * 60)),
            isMine: !index.isMultiple(of: 2), quote: nil
        )
    }

    private func screen(opening: String?) -> (ConversationThreadViewController, Driver, UIWindow) {
        let driver = Driver(messages: Self.history, opening: opening)
        let screen = ConversationThreadViewController(
            driver: driver, mode: .full, prefill: "",
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            presence: SectionPresenceStore(scope: StorageScope()),
            voicePlayed: VoicePlayedStore(scope: StorageScope())
        )
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let navigation = UINavigationController(rootViewController: screen)
        window.rootViewController = navigation
        window.isHidden = false
        // The host shows the window but drives no appearance: as the app's
        // stack does, `viewWillAppear`, the layout, then `viewDidAppear`.
        navigation.beginAppearanceTransition(true, animated: false)
        window.layoutIfNeeded()
        navigation.endAppearanceTransition()
        screen.view.layoutIfNeeded()
        return (screen, driver, window)
    }

    private func settle(_ condition: () -> Bool) async {
        for _ in 0..<300 where !condition() {
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    private func isVisible(_ screen: ConversationThreadViewController, _ id: String) -> Bool {
        screen.collectionView.layoutIfNeeded()
        guard let path = screen.dataSource.indexPath(for: .message(id)) else { return false }
        return screen.collectionView.indexPathsForVisibleItems.contains(path)
    }

    /// The screen scrolls to the message once it has appeared, and flashes
    /// it when the scroll lands. ⚠️ A package's test host has no display, so
    /// an animated scroll never moves there: the jump is read off the bubble
    /// it is bound for (`pendingFlashID`) and the tail it left.
    @Test func aNamedMessageIsBroughtIntoView() async {
        let (screen, driver, window) = screen(opening: "m-3")
        defer { window.isHidden = true }
        await settle { screen.pendingFlashID != nil }
        #expect(screen.pendingFlashID == "m-3", "bound for the pushed message")
        #expect(driver.openingMessageID == nil, "read once")
        #expect(driver.openingReads == 1)
    }

    @Test func noMessageNamedOpensAtTheTail() async {
        let (screen, driver, window) = screen(opening: nil)
        defer { window.isHidden = true }
        await settle { driver.openingReads > 0 }
        #expect(driver.openingReads == 1, "asked once the screen appeared")
        #expect(screen.pendingFlashID == nil)
        #expect(isVisible(screen, "m-39"))
        #expect(!isVisible(screen, "m-3"))
    }

    /// A message outside the loaded history leaves the conversation at its tail.
    @Test func anUnknownMessageLeavesTheTail() async {
        let (screen, driver, window) = screen(opening: "m-unknown")
        defer { window.isHidden = true }
        await settle { driver.openingReads > 0 }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(screen.pendingFlashID == nil)
        #expect(isVisible(screen, "m-39"))
    }
}
