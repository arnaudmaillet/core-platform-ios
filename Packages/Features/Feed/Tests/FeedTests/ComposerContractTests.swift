import CoreModels
import DesignSystem
import FeedInterface
import Testing
import UIKit
import VoiceKit
import VoiceKitUI
@testable import Feed
@testable import ThreadKit

/// #2308: ONE composer contract for a conversation and a post's comments.
/// Each host declares only what differs (`ComposerConfiguration`: its voice,
/// its attachments, its emote panel, its column); the row, the own bubble,
/// tap to type, hold to talk and the attachments' rule are the composer's.
/// The conversation's own declaration is tested beside its attachments
/// (`ConversationRowAttachmentsTests.theConversationDeclaresItsVoiceAndItsAttachments`).
@MainActor
struct ComposerContractTests {
    private static let step = CommentsInputBar.Metrics.controlSize + Spacing.sm

    private static func source(_ index: Int) -> ComposerAttachmentSource {
        ComposerAttachmentSource(id: "test.source.\(index)", symbol: "photo", title: "Source \(index)") {}
    }

    /// A bar on a window's root view, laid out.
    private func hostedBar(
        _ configuration: ComposerConfiguration, railFace: CommentsInputBar.RailFace = .repost
    ) -> (CommentsInputBar, UIView, UIWindow) {
        let screen = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = screen
        window.isHidden = false
        let bar = CommentsInputBar()
        bar.configuration = configuration
        bar.railFace = railFace
        bar.translatesAutoresizingMaskIntoConstraints = false
        screen.view.addSubview(bar)
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: screen.view.leadingAnchor, constant: 16),
            bar.trailingAnchor.constraint(equalTo: screen.view.trailingAnchor, constant: -12),
            bar.bottomAnchor.constraint(equalTo: screen.view.bottomAnchor, constant: -40),
        ])
        screen.view.layoutIfNeeded()
        return (bar, screen.view, window)
    }

    private static func descendants(of view: UIView) -> [UIView] {
        view.subviews + view.subviews.flatMap { descendants(of: $0) }
    }

    // MARK: - The declarations

    /// What each kind of voice records for: a message's five minutes on the
    /// clock, a comment's and a post's minute in seconds — and none.
    @Test func eachVoiceCarriesItsLimitAndItsTimer() {
        #expect(!ComposerConfiguration.Voice.none.records)
        #expect(ComposerConfiguration.Voice.message.records)
        #expect(ComposerConfiguration.Voice.message.limit == VoiceRecorder.maximumDuration)
        #expect(ComposerConfiguration.Voice.message.timerStyle == .clock)
        #expect(ComposerConfiguration.Voice.comment.limit == 60)
        #expect(ComposerConfiguration.Voice.comment.timerStyle == .seconds)
        #expect(ComposerConfiguration.Voice.post.limit == TextPostVoice.maximumDuration)
        #expect(ComposerConfiguration.Voice.post.timerStyle == .seconds)
        #expect(VoiceComposer(for: .post, draftKey: nil).recorder.limit == TextPostVoice.maximumDuration)
        #expect(VoiceComposer(for: .message, draftKey: nil).recorder.limit == VoiceRecorder.maximumDuration)
    }

    /// A post's comments: a voice comment (#2309), no attachments (#2310 is
    /// on hold), the post's column; in the sheet, no column. A fresh
    /// composer is a post's comments.
    @Test func theCommentsDeclareAVoiceCommentAndNoAttachments() {
        for contract in [ComposerConfiguration.comments, .commentsSheet] {
            #expect(contract.voice == .comment)
            #expect(contract.attachments.isEmpty)
            #expect(contract.emote == .emotes)
        }
        #expect(ComposerConfiguration.comments.column == .post)
        #expect(ComposerConfiguration.commentsSheet.column == .none)
        #expect(CommentsInputBar().configuration.laysOutLike(.comments))
    }

    // MARK: - A post's comments

    /// On the post screens the comments composer is the one composer, from
    /// the comments' contract. From a source that carries no voice (#2309:
    /// `commentsVoice`) — this panel has none — no hold, no microphone and no
    /// voice promised: the own bubble is the send, dimmed while the field is
    /// empty (#3160).
    @Test func thePostsComposerWithoutAVoiceSourceHasNoVoiceAndNoInlineWaveform() throws {
        let (controller, window) = SnapActionColumnLayoutTests.engagedPanel()
        defer { window.isHidden = true }
        let bar = controller.composeBar
        bar.onVoiceHold = { _ in }
        #expect(bar.configuration.column == .post && bar.configuration.attachments.isEmpty)
        #expect(bar.configuration.voice == .none, "a source with no voice records one")
        #expect(controller.voiceComposer == nil)
        #expect(!bar.speaksFromField)
        #expect(!bar.debugFieldHoldBegins, "a comment's field records")
        #expect(bar.debugTextView.accessibilityCustomActions == nil, "VoiceOver offers a voice")
        #expect(bar.configuration.leadingBubble == .avatar && bar.debugAttachMenu == nil)
        let buttons = Self.descendants(of: bar).compactMap { $0 as? UIButton }
        #expect(!buttons.contains { $0.accessibilityLabel == "Record voice comment" }, "a voice that doesn't work")
        let field = try #require(SnapActionColumnLayoutTests.fieldView(in: bar))
        // The writing block's last button waits there, unseen (#3160).
        #expect(bar.block.end.worn == nil && bar.block.end.isDescendant(of: field))
        #expect(Self.descendants(of: field).compactMap { $0 as? UIButton }
            .allSatisfy { $0 === bar.emoteButton || $0.isDescendant(of: bar.block.end) },
                "a button in the field besides the emotes")
        #expect(bar.trailingFace == .emptySend && !bar.debugTrailingIsEnabled)
        bar.draftText = "Nice one"
        #expect(bar.debugShowsSend && bar.debugTrailingIsEnabled, "no send over a draft")
    }

    /// The comments sheet (#2087) declares no column: no stake, no slot,
    /// whatever the page later asks, and the own bubble ends the row at the
    /// bar's edge.
    @Test func theSheetsComposerHasNoColumn() throws {
        let (controller, window) = SnapActionColumnLayoutTests.engagedPanel()
        defer { window.isHidden = true }
        controller.setComposerBare()
        let bar = controller.composeBar
        #expect(bar.configuration.column == .none && bar.configuration.attachments.isEmpty)
        // The sheet's voice is the page's (#2309): none from this source.
        #expect(bar.configuration.voice == controller.commentsVoice)
        #expect(!bar.showsStake && bar.railFace == .noSlot)
        // A page's later asks do not bring the column back.
        bar.showsStake = true
        bar.railFace = .repost
        #expect(!bar.showsStake && bar.railFace == .noSlot)
        controller.view.layoutIfNeeded()
        bar.layoutIfNeeded()
        let bubble = bar.debugOwnBubbleFrame
        let field = try #require(SnapActionColumnLayoutTests.fieldView(in: bar)).frame
        #expect(abs(bubble.maxX - bar.bounds.maxX) < 0.5, "the own bubble \(bubble) short of the bar's end")
        #expect(abs(bubble.minX - (field.maxX + Spacing.sm)) < 0.5)
        #expect(bar.debugRailButton.isHidden)
    }

    /// The own bubble stands between the field and a post's slot at rest,
    /// and rides the keyboard into the slot's room as the row clears the
    /// column — which never moves.
    @Test func theOwnBubbleRidesTheKeyboardBesideAStillColumn() throws {
        let (bar, host, window) = hostedBar(.comments)
        defer { window.isHidden = true }
        let rail = bar.debugRailButton
        let bubble = bar.debugRowActionButton
        let keyboard = SnapActionColumnLayoutTests.fakeKeyboard(in: host, for: bar, top: host.bounds.height + 80)
        host.layoutIfNeeded()
        let restRail = rail.convert(rail.bounds, to: host)
        #expect(abs(bar.debugOwnBubbleFrame.maxX - (rail.frame.minX - Spacing.sm)) < 0.5, "own bubble \(bar.debugOwnBubbleFrame), slot \(rail.frame)")
        #expect(abs(bar.debugOwnBubbleFrame.maxY - rail.frame.maxY) < 0.5, "the own bubble is off the slot's line")

        keyboard.constant = bar.frame.minY - 200
        SnapActionColumnLayoutTests.relayout(host, bar)
        #expect(bar.riseProgress == 1)
        #expect(abs(bar.debugOwnBubbleFrame.maxX - bar.bounds.maxX) < 0.5, "the risen bubble did not take the slot's room")
        let field = try #require(SnapActionColumnLayoutTests.fieldView(in: bar))
        #expect(abs(bar.debugOwnBubbleFrame.maxY - field.frame.maxY) < 0.5, "the bubble stayed under the keyboard")
        #expect(rail.convert(rail.bounds, to: host) == restRail, "the column moved")
    }

    // MARK: - The attachments, any number

    /// A conversation's list of any length is the menu of "+", in its order; an
    /// empty one is no "+" and no empty menu (#3160). The field and the own
    /// bubble stand where they stand on every host.
    @Test func anAttachmentListOfAnyLengthIsTheMenuOfPlus() {
        for count in 0...4 {
            let (bar, _, window) = hostedBar(.conversation(voice: .none, attachments: (0..<count).map(Self.source)))
            defer { window.isHidden = true }
            #expect(bar.configuration.leadingBubble == (count > 0 ? .attachments : .none))
            let titles = (0..<count).map { "Source \($0)" }
            #expect((bar.debugAttachMenu?.children.map(\.title) ?? []) == titles, "\(count)")
            #expect((bar.debugAttachMenu == nil) == (count == 0), "\(count): an empty menu")
            let side = CommentsInputBar.Metrics.controlSize
            #expect(abs(bar.field.frame.minX - (count > 0 ? side + Spacing.sm : 0)) < 0.5, "\(count): \(bar.field.frame)")
            #expect(abs(bar.debugOwnBubbleFrame.minX - (bar.field.frame.maxX + Spacing.sm)) < 0.5)
        }
    }

    /// A host's new list — an entry added, the last one gone — is a new menu;
    /// the composer names no kind of media, it draws what the list says.
    @Test func aNewEntryIsOneMoreRow() {
        let bar = CommentsInputBar()
        bar.configuration = .conversation(voice: .none, attachments: [Self.source(0)])
        #expect(bar.debugAttachMenu?.children.map(\.title) == ["Source 0"])
        bar.configuration.attachments = [Self.source(0), Self.source(1)]
        #expect(bar.debugAttachMenu?.children.map(\.title) == ["Source 0", "Source 1"])
        bar.configuration.attachments = []
        #expect(bar.debugAttachMenu == nil && bar.leadingBubble.isHidden)
    }

    // MARK: - Voice, where a host declares it

    /// Turned on (a text post's draft records a voice post, #2209; a post's
    /// comments a voice comment, #2309): the field's hold begins over an empty field
    /// at rest, the microphone shows and VoiceOver offers it under the host's
    /// wording; turned off, all of it goes.
    @Test func aDeclaredVoiceTurnsTheHoldOnAndOff() {
        let bar = CommentsInputBar()
        bar.frame = CGRect(x: 0, y: 0, width: 390, height: 120)
        bar.onVoiceHold = { _ in }
        bar.configuration.voice = .post
        bar.layoutIfNeeded()
        #expect(bar.speaksFromField)
        #expect(bar.debugFieldHoldBegins)
        #expect(bar.trailingFace == .microphone && bar.debugMicrophoneHoldBegins)
        #expect(bar.debugTextView.accessibilityCustomActions?.map(\.name) == ["Record voice post"])
        #expect(bar.debugTrailingLabel == "Record voice post")

        bar.configuration.voice = .none
        #expect(!bar.speaksFromField)
        #expect(!bar.debugFieldHoldBegins)
        #expect(bar.trailingFace == .emptySend && !bar.debugMicrophoneHoldBegins)
        #expect(bar.debugTextView.accessibilityCustomActions == nil)
    }
}
