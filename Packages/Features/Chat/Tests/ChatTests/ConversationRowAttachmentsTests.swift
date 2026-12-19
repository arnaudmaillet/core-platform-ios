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

/// #2305: on a conversation's screen the camera and the library stand in the
/// composer's row, between the field and the own bubble; the pin and the
/// bell left the top bar for the footer. #2344: the camera and the library
/// are ONE glass capsule (a horizontal `SnapGlassColumn`) that folds into the own
/// bubble while the reader writes, and the pin and the bell share one
/// platter, `[peer pill] … [pin · bell] [⋯]`.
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

    private static let step = CommentsInputBar.Metrics.controlSize + Spacing.sm

    // MARK: - The composer's row

    /// The capsule's glass and its glyphs, in the bar's space.
    private static func capsule(of bar: CommentsInputBar) throws -> (glass: CGRect, glyphs: [CGRect]) {
        let column = try #require(bar.debugAttachmentColumn)
        let glyphs = bar.debugAttachmentButtons.map { $0.convert($0.bounds, to: bar) }
        let shapes = column.debugShapes.map { column.convert($0, to: bar) }
        // The capsule is the shape holding the glyphs — and, since #2677,
        // the own bubble's place after them.
        let glass = try #require(shapes.first { shape in glyphs.allSatisfy { shape.insetBy(dx: -0.5, dy: -0.5).contains($0) } })
        return (glass, glyphs)
    }

    /// `[avatar][field][🖼 ☺]` (#2677), hosted as the screen hosts it: ONE
    /// glass capsule holding the library's glyph — a row-high square, a
    /// 45 pt target — AND the own bubble, which wears no glass of its own
    /// over it. It stays clear of the field and of its text; the camera is
    /// gone.
    @Test func theLibraryAndTheOwnBubbleShareOneCapsule() throws {
        let (screen, window) = makeScreen()
        defer { window.isHidden = true }
        let bar = screen.debugComposeBar
        window.layoutIfNeeded()
        bar.layoutIfNeeded()
        #expect(bar.debugShowsAttachments)
        let buttons = bar.debugAttachmentButtons
        try #require(buttons.count == 1)
        #expect(buttons.map(\.accessibilityLabel) == ["Photo Library"])
        #expect(buttons.allSatisfy { $0.isAccessibilityElement && $0.window != nil })
        let column = try #require(bar.debugAttachmentColumn)
        #expect(column.debugShapes.count == 1, "not one capsule: \(column.debugShapes)")

        let (glass, glyphs) = try Self.capsule(of: bar)
        let side = CommentsInputBar.Metrics.controlSize
        let field = bar.inputRowView.frame
        let own = bar.debugOwnBubbleFrame
        let glyph = try #require(glyphs.first)
        #expect(abs(glyph.width - side) < 0.5 && abs(glyph.height - side) < 0.5 && glyph.width >= 44, "\(glyph)")
        #expect(abs(glass.width - 2 * side) < 0.5 && abs(glass.height - side) < 0.5, "the capsule \(glass)")
        // 1. Clear of the field.
        #expect(!glass.intersects(field.insetBy(dx: 0.5, dy: 0.5)), "the capsule \(glass) covers the field \(field)")
        #expect(abs(glass.minX - (field.maxX + Spacing.sm)) < 1, "the capsule \(glass), the field \(field)")
        // 2. The own bubble is the capsule's end, on its line, right after
        // the library.
        #expect(abs(glass.maxX - own.maxX) < 1 && abs(own.minX - glyph.maxX) < 1, "the capsule \(glass), the own bubble \(own)")
        #expect(abs(glass.midY - own.midY) < 1, "the capsule \(glass) off the own bubble's line \(own)")
        // 3. The field's text untouched.
        let text = bar.debugTextView.convert(bar.debugTextView.bounds, to: bar)
        #expect(!glass.intersects(text.insetBy(dx: 0.5, dy: 0.5)), "the capsule \(glass) covers the text \(text)")
        // The column draws the own bubble's glass: the bubble's own face is
        // plain, so no doubled glass.
        #expect(bar.ownBubbleWearsColumnGlass)
        #expect(abs(bar.debugFieldTrailingInset - (Self.step + side)) < 0.5)
    }

    /// ⚠️ A DRAFT FOLDS NOTHING (#2913, reverses #2344): typed into, the
    /// field keeps its end, the capsule its glyphs and the own bubble its
    /// place — the reader can add a photo mid-sentence. Emptied, nothing
    /// moves either.
    @Test func aDraftLeavesTheCapsuleWhereItStands() throws {
        let (screen, window) = makeScreen()
        defer { window.isHidden = true }
        let bar = screen.debugComposeBar
        window.layoutIfNeeded()
        bar.layoutIfNeeded()
        let bubble = bar.debugOwnBubbleFrame
        let column = try #require(bar.debugAttachmentColumn)
        try #require(bar.debugShowsAttachments)
        let (rest, _) = try Self.capsule(of: bar)
        let inset = bar.debugFieldTrailingInset
        let restFoot = bar.bounds.maxY - rest.maxY

        for draft in ["On my way", "On my way\nsee you there", ""] {
            bar.draftText = draft
            bar.layoutIfNeeded()
            #expect(bar.debugShowsAttachments, "\(draft.debugDescription): the attachments folded")
            #expect(column.debugShapes.map(\.width) == [2 * CommentsInputBar.Metrics.controlSize],
                    "\(draft.debugDescription): the capsule changed: \(column.debugShapes)")
            // In the bar's space, whose top rises with the lines: the
            // capsule keeps its place off the bar's foot.
            let glass = try Self.capsule(of: bar).glass
            #expect(abs(glass.minX - rest.minX) < 0.5 && abs(glass.width - rest.width) < 0.5
                && abs((bar.bounds.maxY - glass.maxY) - restFoot) < 0.5, "\(draft.debugDescription): the capsule moved: \(glass)")
            #expect(bar.debugAttachmentButtons.allSatisfy { $0.isAccessibilityElement })
            #expect(abs(bar.debugFieldTrailingInset - inset) < 0.5, "\(draft.debugDescription): the field's end moved")
            #expect(abs(bar.debugOwnBubbleFrame.minX - bubble.minX) < 0.5, "\(draft.debugDescription): the own bubble moved")
        }
    }

    /// On screen, a voice take — the one thing that folds the capsule now —
    /// sends it by the glass column's fold; under Reduce Motion it
    /// cross-fades, the field at once.
    @Test func theFoldIsTheGlassColumnsAndReduceMotionCrossFades() throws {
        let previous = MotionPreference.appReducesMotion
        defer { MotionPreference.appReducesMotion = previous }
        for reduces in [false, true] {
            MotionPreference.appReducesMotion = reduces
            let (screen, window) = makeScreen()
            defer { window.isHidden = true }
            let bar = screen.debugComposeBar
            window.layoutIfNeeded()
            bar.layoutIfNeeded()
            let motions = bar.debugAttachmentMotions
            bar.showVoiceOverlay(VoiceRecordingStrip())
            #expect(bar.debugAttachmentMotions == motions + 1)
            let expected: CommentsInputBar.AttachmentChange = MotionPreference.reducesMotion ? .crossFaded : .folded
            #expect(bar.debugAttachmentChange == expected, "reduces \(reduces): \(bar.debugAttachmentChange)")
            if MotionPreference.reducesMotion {
                // The field at once: no spring left on its frame.
                #expect(abs(bar.debugFieldTrailingInset - Self.step) < 0.5)
            }
            bar.showVoiceOverlay(nil)
            #expect(bar.debugAttachmentChange == expected)
            #expect(bar.debugShowsAttachments)
        }
    }

    /// The column's shapes per state (#2677): ONE run, the entries right
    /// before the own bubble's place; the own bubble's place alone under a
    /// voice take or without sources; mirrored right to left.
    @Test func theCapsulesShapesPerState() {
        let side: CGFloat = 45
        let width = CommentsInputBar.attachmentColumnWidth(count: 2)
        #expect(width == 3 * side)
        let anchorID = CommentsInputBar.ownBubbleAnchorID
        let rest = CommentsInputBar.attachmentShapes(ids: ["a", "b"], shows: true, width: width, side: side, rightToLeft: false)
        #expect(rest.map { $0.map(\.id) } == [["a", "b", anchorID]])
        #expect(rest[0].map(\.frame) == [
            CGRect(x: 0, y: 0, width: side, height: side), CGRect(x: side, y: 0, width: side, height: side),
            CGRect(x: 2 * side, y: 0, width: side, height: side),
        ])
        let underATake = CommentsInputBar.attachmentShapes(ids: ["a", "b"], shows: false, width: width, side: side, rightToLeft: false)
        #expect(underATake.map { $0.map(\.id) } == [[anchorID]])
        let none = CommentsInputBar.attachmentShapes(ids: [], shows: true, width: width, side: side, rightToLeft: false)
        #expect(none.map { $0.map(\.id) } == [[anchorID]])
        let mirrored = CommentsInputBar.attachmentShapes(ids: ["a", "b"], shows: true, width: width, side: side, rightToLeft: true)
        #expect(mirrored[0].last?.frame.minX == 0, "the own bubble at the leading edge")
        #expect(mirrored[0].dropLast().map(\.frame.minX) == [2 * side, side], "b is the own bubble's neighbour")
    }

    /// A voice take is the row's: they go while it shows, and come back
    /// after it.
    @Test func aVoiceTakeHidesThem() {
        let (screen, window) = makeScreen()
        defer { window.isHidden = true }
        let bar = screen.debugComposeBar
        window.layoutIfNeeded()
        bar.showVoiceOverlay(VoiceRecordingStrip())
        #expect(!bar.debugShowsAttachments, "the attachments stood beside a take")
        bar.showVoiceOverlay(nil)
        #expect(bar.debugShowsAttachments)
    }

    /// The contract's one rule for every host's list (#2308), since #2913:
    /// shown in every state — at rest, on focus, beside a draft or a picked
    /// attachment — but under a voice take, which owns the row; never
    /// without sources.
    @Test func theRuleKeepsThemButUnderAVoiceTake() {
        let rule = CommentsInputBar.showsAttachments
        #expect(rule(true, []))
        #expect(rule(true, .text), "a draft folded them")
        #expect(rule(true, .attachments), "a picked attachment folded them")
        #expect(!rule(true, .voiceTake), "shown beside a voice take")
        #expect(!rule(true, [.text, .voiceTake]))
        #expect(!rule(false, []), "shown with no sources")
    }

    /// Each hands its own source to the driver, ending editing first.
    @Test func eachPicksItsSourceThroughTheDriver() {
        let driver = Driver()
        let (screen, window) = makeScreen(driver)
        defer { window.isHidden = true }
        let buttons = screen.debugComposeBar.debugAttachmentButtons
        buttons.first?.sendActions(for: .primaryActionTriggered)
        #expect(driver.picked == [.library])
    }

    /// None where the footer offered none: a driver that sends no media, a
    /// channel's reader (#2215). A group the viewer posts in keeps them.
    @Test func noneForATextOnlyDriverOrAChannelsReader() {
        let (textOnly, textWindow) = makeScreen(Driver(sendsMedia: false))
        defer { textWindow.isHidden = true }
        #expect(textOnly.debugComposeBar.debugAttachmentButtons.isEmpty)

        let driver = Driver()
        let (screen, window) = makeScreen(driver)
        defer { window.isHidden = true }
        driver.onGroupChange?(ConversationThreadGroup(
            name: "Daily light", photoURL: nil, subtitle: "12 members", members: [:], isChannel: false
        ))
        #expect(screen.debugComposeBar.debugAttachmentButtons.count == 1, "a group's member lost the library")
        driver.onGroupChange?(ConversationThreadGroup(
            name: "Daily light", photoURL: nil, subtitle: "12.4K subscribers", members: [:],
            isChannel: true, readerStanding: .subscribed
        ))
        #expect(screen.debugComposeBar.debugAttachmentButtons.isEmpty, "a channel's reader can attach")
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

    /// The post's composer declares none (#2308: `ComposerConfiguration
    /// .comments`). The same list declared by comments later (#2310) shows
    /// with no change to the composer — the column stays.
    @Test func thePostsComposerHasNoAttachments() {
        let post = CommentsInputBar()
        #expect(post.configuration.attachments.isEmpty)
        #expect(post.debugAttachmentButtons.isEmpty)
        #expect(!post.debugShowsAttachments)

        post.configuration.attachments = [
            ComposerAttachmentSource(id: "test.camera", symbol: "camera", accessibilityLabel: "Camera") {},
        ]
        #expect(post.debugAttachmentButtons.count == 1)
        #expect(post.debugShowsAttachments)
        #expect(post.configuration.column == .post)
    }

    /// The same entries with new actions keep their bubbles; a tap runs the
    /// newest action.
    @Test func newActionsKeepTheBubbles() {
        let bar = CommentsInputBar()
        let taps = Taps()
        bar.configuration = .conversation(voice: .none, attachments: [
            ComposerAttachmentSource(id: "test.camera", symbol: "camera", accessibilityLabel: "Camera") { taps.names.append("old") },
        ])
        let button = bar.debugAttachmentButtons.first
        bar.configuration = .conversation(voice: .none, attachments: [
            ComposerAttachmentSource(id: "test.camera", symbol: "camera", accessibilityLabel: "Camera") { taps.names.append("new") },
        ])
        #expect(bar.debugAttachmentButtons.first === button, "the glyph was rebuilt for a new action")
        button?.sendActions(for: .primaryActionTriggered)
        #expect(taps.names == ["new"])
    }

    // MARK: - The contract (#2308)

    /// A conversation builds the one composer from its contract: a message's
    /// voice (five minutes) where its driver sends voice, `[library]` (#2677),
    /// no column — and its recorder takes the declared limit.
    @Test func theConversationDeclaresItsVoiceAndItsAttachments() {
        let (screen, window) = makeScreen(Driver(sendsVoice: true))
        defer { window.isHidden = true }
        let contract = screen.debugComposeBar.configuration
        #expect(contract.voice == .message)
        #expect(contract.voice.limit == VoiceRecorder.maximumDuration)
        #expect(contract.voice.limit == 5 * 60)
        #expect(contract.attachments.map(\.id) == [ConversationThreadViewController.libraryID])
        #expect(contract.column == .none)
        #expect(contract.emote == .emotes)
        #expect(screen.debugComposeBar.speaksFromField)
        #expect(screen.debugComposeBar.debugPlaceholderHint == CommentsInputBar.voiceHint)
        #expect(screen.voiceComposer?.recorder.limit == VoiceRecorder.maximumDuration)

        // A driver that sends no voice: the field does not record, and
        // nothing says it does.
        let (quiet, quietWindow) = makeScreen(Driver(sendsVoice: false))
        defer { quietWindow.isHidden = true }
        #expect(quiet.debugComposeBar.configuration.voice == .none)
        #expect(!quiet.debugComposeBar.speaksFromField)
        #expect(quiet.voiceComposer == nil)
        #expect(quiet.debugComposeBar.debugPlaceholderHint == nil)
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
        #expect(items[pin].image == AppSymbol.bookmark.image())
        #expect(items[bell].image == AppSymbol.bell.image())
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
        #expect(pin.image == AppSymbol.bookmarkFill.image())
        #expect(pin.accessibilityLabel == "Unpin conversation")

        bell.primaryAction?.performWithSender(nil, target: nil)
        #expect(driver.mutes == [true])
        let after = try #require(screen.debugBarItems.first { $0.identifier == ConversationThreadViewController.bellID })
        #expect(after === bell, "a new item per state")
        #expect(after.image == AppSymbol.bellSlash.image())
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
