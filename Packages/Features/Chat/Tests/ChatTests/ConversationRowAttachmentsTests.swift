import CoreModels
import CoreStorage
import DesignSystem
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
import VoiceKit
@testable import Chat
@testable import ThreadKit

/// What a conversation can attach (#3160): the photo library and the camera, in
/// the menu of "+", the composer's leading bubble. The pin and the bell stand
/// in the top bar, one platter: `[peer pill] … [pin · bell]` (#2677).
@MainActor
struct ConversationRowAttachmentsTests {
    private final class Driver: ConversationThreadDriving {
        var onPhaseChange: ((ConversationThreadPhase) -> Void)?
        var onPeerChange: ((ConversationThreadPerson) -> Void)?
        var onViewerChange: ((ConversationThreadPerson) -> Void)?
        var onReplyStateChange: ((ConversationThreadReplyDraft?) -> Void)?
        var onActionNotice: ((String, String) -> Void)?
        var onPinnedChange: ((Bool?) -> Void)?
        var onMutedChange: ((Bool?) -> Void)?
        var onLoadingOlderChange: ((Bool) -> Void)?
        var onGroupChange: ((ConversationThreadGroup?) -> Void)?

        let sendsMedia: Bool
        let sendsVoice: Bool
        /// Nil: a draft conversation, nothing to pin or mute yet.
        var pinned: Bool?
        var muted: Bool?
        private(set) var picked: [ConversationThreadMediaSource] = []
        private(set) var pinToggles = 0
        private(set) var mutes: [Bool] = []

        init(sendsMedia: Bool = true, sendsVoice: Bool = false, pinned: Bool? = false, muted: Bool? = false) {
            self.sendsMedia = sendsMedia
            self.sendsVoice = sendsVoice
            self.pinned = pinned
            self.muted = muted
        }

        func viewDidLoad() {
            onPeerChange?(ConversationThreadPerson(id: ProfileID("them"), name: "Ava", avatarURL: nil))
            onPinnedChange?(pinned)
            onMutedChange?(muted)
            onPhaseChange?(.content([
                ConversationThreadMessage(
                    id: "m1", senderID: ProfileID("them"), body: "Hi", sentAt: Date(), isMine: false, quote: nil
                ),
            ]))
        }
        func refresh() {}
        func send(_ text: String) {}
        func beginReply(to messageID: String) {}
        func cancelReply() {}
        func forward(_ messageID: String) {}
        func delete(_ messageID: String) {}
        func didTapIdentity() {}
        func togglePinned() {
            pinToggles += 1
            guard let pinned else { return }
            self.pinned = !pinned
            onPinnedChange?(self.pinned)
        }
        func setMuted(_ muted: Bool, until: Date?, completion: @escaping @MainActor (Bool) -> Void) {
            mutes.append(muted)
            self.muted = muted
            onMutedChange?(muted)
            completion(true)
        }
        func pickMedia(_ source: ConversationThreadMediaSource, from presenter: UIViewController) {
            picked.append(source)
        }
    }

    private func makeScreen(
        _ driver: Driver = Driver(), mode: ConversationThreadMode = .full
    ) -> (ConversationThreadViewController, UIWindow) {
        let screen = ConversationThreadViewController(
            driver: driver, mode: mode, prefill: "", imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            presence: SectionPresenceStore(scope: StorageScope()),
            voicePlayed: VoicePlayedStore(scope: StorageScope())
        )
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = UINavigationController(rootViewController: screen)
        window.isHidden = false
        screen.view.layoutIfNeeded()
        return (screen, window)
    }

    // MARK: - The composer's row

    /// `(+) [field ☺] (🎙)` (#3160), hosted as the screen hosts it: "+" alone
    /// in the leading bubble, no avatar beside it, and its menu, opened by a
    /// tap — the library on top, the camera below, in outline.
    @Test func plusOpensTheLibraryAndTheCamera() throws {
        let (screen, window) = makeScreen(Driver(sendsVoice: true))
        defer { window.isHidden = true }
        let bar = screen.debugComposeBar
        window.layoutIfNeeded()
        #expect(bar.configuration.leadingBubble == .attachments)
        #expect(bar.avatarView.isHidden && bar.avatarButton.isHidden, "an avatar beside the plus")
        let plus = bar.attachButton
        #expect(plus.accessibilityLabel == "Add attachment" && plus.showsMenuAsPrimaryAction)
        #expect(plus.isDescendant(of: bar.leadingBubble.contentView), "the menu does not grow out of the glass")
        let frame = plus.convert(plus.bounds, to: bar)
        #expect(frame.size == bar.leadingBubble.bounds.size && abs(frame.minX) < 0.5, "\(frame)")
        #expect(abs(bar.inputRowView.frame.minX - (frame.maxX + Spacing.sm)) < 0.5)
        let rows = try #require(bar.debugAttachMenu).children.compactMap { $0 as? UIAction }
        #expect(rows.map(\.title) == ["Photo Library", "Camera"])
        #expect(rows.map(\.identifier.rawValue) == [
            ConversationThreadViewController.libraryID, ConversationThreadViewController.cameraID,
        ])
        #expect(rows.map(\.image) == [AppSymbol.gallery.image(), AppSymbol.camera.image()])
        #expect(plus.preferredMenuElementOrder == .fixed, "the library is not always on top")
    }

    /// A draft moves neither "+" nor its menu: a photo can be added
    /// mid-sentence. A take's bin takes its place, and gives it back.
    @Test func plusStaysBesideADraftAndGivesWayToATakesBin() {
        let (screen, window) = makeScreen()
        defer { window.isHidden = true }
        let bar = screen.debugComposeBar
        window.layoutIfNeeded()
        let place = bar.debugLeadingFrame.minX
        for draft in ["On my way", "On my way\nsee you there", ""] {
            bar.draftText = draft
            bar.layoutIfNeeded()
            #expect(bar.debugAttachMenu?.children.count == 2 && bar.debugLeadingFrame.minX == place, "\(draft.debugDescription)")
        }
        bar.showVoiceDelete {}
        #expect(bar.attachButton.isHidden && bar.debugShowsVoiceDelete)
        bar.showVoiceDelete(nil)
        #expect(!bar.attachButton.isHidden && !bar.debugShowsVoiceDelete)
    }

    /// Each hands its own source to the driver, ending editing first.
    @Test func eachPicksItsSourceThroughTheDriver() {
        let driver = Driver()
        let (screen, window) = makeScreen(driver)
        defer { window.isHidden = true }
        screen.debugComposeBar.debugAttach(ConversationThreadViewController.libraryID)
        screen.debugComposeBar.debugAttach(ConversationThreadViewController.cameraID)
        #expect(driver.picked == [.library, .camera])
    }

    /// No "+", and no empty menu, where nothing can be attached: a driver that sends no media, a
    /// channel's reader (#2215). A group the viewer posts in keeps them.
    @Test func noneForATextOnlyDriverOrAChannelsReader() {
        let (textOnly, textWindow) = makeScreen(Driver(sendsMedia: false))
        defer { textWindow.isHidden = true }
        let quiet = textOnly.debugComposeBar
        textWindow.layoutIfNeeded()
        #expect(quiet.configuration.leadingBubble == .none && quiet.debugAttachMenu == nil && quiet.leadingBubble.isHidden)
        #expect(abs(quiet.inputRowView.frame.minX) < 0.5, "the field leaves room for a bubble that is not there")

        let driver = Driver()
        let (screen, window) = makeScreen(driver)
        defer { window.isHidden = true }
        driver.onGroupChange?(ConversationThreadGroup(
            name: "Daily light", photoURL: nil, subtitle: "12 members", members: [:], isChannel: false
        ))
        #expect(screen.debugComposeBar.debugAttachMenu?.children.count == 2, "a group's member lost the plus")
        driver.onGroupChange?(ConversationThreadGroup(
            name: "Daily light", photoURL: nil, subtitle: "12.4K subscribers", members: [:],
            isChannel: true, readerStanding: .subscribed
        ))
        #expect(screen.debugComposeBar.debugAttachMenu == nil, "a channel's reader can attach")
    }

    /// A preview has no composer, so nothing to attach from.
    @Test func aPreviewHasNoAttachments() {
        let (screen, window) = makeScreen(mode: .preview)
        defer { window.isHidden = true }
        #expect(screen.toolbarItems?.isEmpty ?? true)
        #expect(screen.debugBarItems.compactMap(\.identifier) == ["conversation.peer-pill"], "a preview wears the pill alone")
        #expect(screen.navigationItem.leftBarButtonItems?.first?.identifier == "conversation.peer-pill", "a preview's pill does not lead")
        #expect(!Self.contains(CommentsInputBar.self, in: screen.view))
    }

    /// Comments have the avatar, never a "+" (#3160) — not even with a list
    /// declared, until comments take attachments (#2310).
    @Test func commentsHaveNoPlus() {
        for contract in [ComposerConfiguration.comments, .commentsSheet] {
            let bar = CommentsInputBar()
            bar.configuration = contract
            #expect(contract.attachments.isEmpty)
            bar.configuration.attachments = [ComposerAttachmentSource(id: "test.camera", symbol: "camera", title: "Camera") {}]
            #expect(bar.configuration.leadingBubble == .avatar && bar.debugAttachMenu == nil)
            #expect(!bar.avatarView.isHidden && !bar.leadingBubble.isHidden)
        }
    }

    /// The same rows with new actions keep their menu; a tap runs the newest
    /// action.
    @Test func newActionsKeepTheMenu() {
        let bar = CommentsInputBar()
        let taps = Taps()
        func declare(_ name: String) {
            bar.configuration = .conversation(voice: .none, attachments: [
                ComposerAttachmentSource(id: "test.camera", symbol: "camera", title: "Camera") { taps.names.append(name) },
            ])
        }
        declare("old")
        let menu = bar.debugAttachMenu
        declare("new")
        #expect(menu != nil && bar.debugAttachMenu === menu, "the menu was rebuilt for a new action")
        bar.debugAttach("test.camera")
        #expect(taps.names == ["new"])
    }

    // MARK: - The contract (#2308)

    /// A conversation builds the one composer from its contract: a message's
    /// voice (five minutes) where its driver sends voice, `[library, camera]`
    /// (#3160), no column — and its recorder takes the declared limit.
    @Test func theConversationDeclaresItsVoiceAndItsAttachments() {
        let (screen, window) = makeScreen(Driver(sendsVoice: true))
        defer { window.isHidden = true }
        let contract = screen.debugComposeBar.configuration
        #expect(contract.voice == .message)
        #expect(contract.voice.limit == VoiceRecorder.maximumDuration)
        #expect(contract.voice.limit == 5 * 60)
        #expect(contract.attachments.map(\.id) == [
            ConversationThreadViewController.libraryID, ConversationThreadViewController.cameraID,
        ])
        #expect(contract.column == .none)
        #expect(contract.emote == .emotes)
        #expect(screen.debugComposeBar.speaksFromField)
        #expect(screen.debugComposeBar.trailingFace == .microphone)
        #expect(screen.voiceComposer?.recorder.limit == VoiceRecorder.maximumDuration)

        // A driver that sends no voice: the field does not record, and
        // nothing says it does — the send waits, dimmed.
        let (quiet, quietWindow) = makeScreen(Driver(sendsVoice: false))
        defer { quietWindow.isHidden = true }
        #expect(quiet.debugComposeBar.configuration.voice == .none)
        #expect(!quiet.debugComposeBar.speaksFromField)
        #expect(quiet.voiceComposer == nil)
        #expect(quiet.debugComposeBar.trailingFace == .emptySend)
    }

    // MARK: - The top bar (#2677)

    /// `[‹] … [pill] [pin · bell]` (#2677, the owner 2026-12-02): the
    /// footer's items came up and its ⋯ went. The pin and the bell are
    /// neighbours — no separator, so the bar makes one platter of them — and
    /// a separator keeps the pill its own. No toolbar items, no day bubble.
    @Test func thePillThePinAndTheBellRideTheTopBar() throws {
        let (screen, window) = makeScreen()
        defer { window.isHidden = true }
        let items = screen.debugBarItems
        #expect(items.compactMap(\.identifier) == [
            "conversation.peer-pill", "conversation.pin", ConversationThreadViewController.bellID,
        ])
        // The pill leads (#3041); the pin and the bell are the trailing run,
        // neighbours in one platter, nothing between them.
        #expect(screen.navigationItem.leftBarButtonItems?.compactMap(\.identifier) == ["conversation.peer-pill"])
        #expect(screen.navigationItem.rightBarButtonItems?.compactMap(\.identifier) == [
            ConversationThreadViewController.bellID, "conversation.pin",
        ])
        #expect(screen.navigationItem.rightBarButtonItems?.count == 2, "a separator is left in the trailing run")
        let pin = try #require(items.firstIndex { $0.identifier == "conversation.pin" })
        let bell = try #require(items.firstIndex { $0.identifier == ConversationThreadViewController.bellID })
        #expect(items[pin].image == BarItems.glyph(AppSymbol.bookmark.image()))
        #expect(items[bell].image == BarItems.glyph(AppSymbol.bell.image()))
        #expect(items[pin].accessibilityLabel == "Pin conversation")
        #expect(items[bell].accessibilityLabel == "Notifications")
        #expect(screen.debugMuteItem === items[bell])
        #expect(screen.toolbarItems?.isEmpty ?? true, "the footer kept items")
        #expect(screen.navigationItem.leftBarButtonItems?.count == 1, "a day bubble in the bar")
    }

    /// A draft conversation: the pin drawn, disabled; no bell until there is
    /// a conversation to mute.
    @Test func aDraftsBarHasAQuietPinAndNoBell() throws {
        let driver = Driver(pinned: nil, muted: nil)
        let (screen, window) = makeScreen(driver)
        defer { window.isHidden = true }
        #expect(screen.debugBarItems.compactMap(\.identifier) == ["conversation.peer-pill", "conversation.pin"])
        #expect(screen.debugPinItem.isEnabled == false)
        #expect(screen.debugMuteItem == nil)

        driver.onPinnedChange?(false)
        driver.onMutedChange?(false)
        #expect(screen.debugPinItem.isEnabled)
        #expect(screen.debugMuteItem != nil, "the resolved conversation got no bell")
    }

    /// Pin and Mute from the top bar call the driver; the glyphs follow — the
    /// bell's in place, one item.
    @Test func pinAndMuteFromTheTopBarCallTheDriver() throws {
        let driver = Driver()
        let (screen, window) = makeScreen(driver)
        defer { window.isHidden = true }
        let items = screen.debugBarItems
        let pin = try #require(items.first { $0.identifier == "conversation.pin" })
        let bell = try #require(items.first { $0.identifier == ConversationThreadViewController.bellID })

        pin.primaryAction?.performWithSender(nil, target: nil)
        #expect(driver.pinToggles == 1)
        // Its own animation is filling it (`ConversationPinItemTests`).
        #expect(pin.image != BarItems.glyph(AppSymbol.bookmark.image()))
        #expect(pin.accessibilityLabel == "Unpin conversation")

        bell.primaryAction?.performWithSender(nil, target: nil)
        #expect(driver.mutes == [true])
        let after = try #require(screen.debugBarItems.first { $0.identifier == ConversationThreadViewController.bellID })
        #expect(after === bell, "a new item per state")
        #expect(after.image == BarItems.glyph(AppSymbol.bellSlash.image()))
        #expect(after.accessibilityValue == "Muted")
    }

    @MainActor private final class Taps {
        var names: [String] = []
    }

    private static func contains<T: UIView>(_ type: T.Type, in view: UIView) -> Bool {
        if view is T { return true }
        return view.subviews.contains { contains(type, in: $0) }
    }
}
