import DesignSystem
import Testing
import UIKit
@testable import ThreadKit

/// WRITING, ONE GLASS BLOCK OF TWO LINES ON EVERY HOST (#3160, the owner
/// 2026-12-26): the words over the tools, all of it the field's own content, and
/// one line again while a voice is recorded.
@MainActor
struct ComposerBlockTests {
    typealias Host = ComposerOneLookTests.Host
    typealias Stage = ComposerOneLookTests.Stage

    /// `host` as it writes. A row at rest is opened as its keys would.
    private static func writing(_ host: Host) -> Stage {
        let stage = ComposerOneLookTests.stage(host)
        stage.bar.writesInBlock = true
        stage.window.layoutIfNeeded()
        stage.layout()
        return stage
    }

    /// Looks until `condition` holds: a budget of looks, never a clock (#2392).
    private static func settle(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<3_000 {
            await Task.yield()
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    private static func frame(_ view: UIView, in bar: CommentsInputBar) -> CGRect {
        view.convert(view.bounds, to: bar.field.contentView)
    }

    @Test(arguments: Host.allCases)
    func everyHostWritesInTheOneBlock(host: Host) {
        let stage = Self.writing(host)
        defer { stage.tearDown() }
        let bar = stage.bar, content = bar.field.contentView
        #expect(bar.debugLook == CommentsInputBar.debugBlockLook(on: host.ground), "\(host): \(bar.debugLook)")
        #expect(bar.leadingContent.isDescendant(of: content) && bar.block.end.isDescendant(of: content),
                "\(host): a tool is laid over the glass, not in it")
        #expect(bar.debugTrailingItem == nil && bar.block.end.worn?.face == .microphone, "\(host): two microphones")

        let field = bar.convert(bar.field.frame, to: stage.window)
        #expect(abs(field.minX - ComposerBlock.margin) < 0.5, "\(host): \(field)")
        #expect(abs(stage.window.bounds.width - field.maxX - ComposerBlock.margin) < 0.5, "\(host): \(field)")
        #expect(abs(field.height - bar.oneLineHeight) < 0.5, "\(host): \(field)")

        let tools = [bar.leadingContent, bar.emoteButton, bar.block.end].map { Self.frame($0, in: bar) }
        #expect(tools[0].maxX <= tools[1].minX && tools[1].maxX <= tools[2].minX + 0.5, "\(host): \(tools)")
        #expect(abs(content.bounds.maxX - tools[2].midX - 24) < 0.5, "\(host): \(tools)")
        for tool in tools {
            #expect(abs(tool.height - ComposerPlace.height) < 0.5, "\(host): \(tool)")
            #expect(abs(content.bounds.maxY - tool.midY - 24) < 0.5, "\(host): \(tool) is off the disc's line")
            #expect(bar.placeholderLabel.frame.maxY <= tool.minY + ComposerBlock.textFoot, "\(host): the words run over the tools")
        }
        // 44 pt under a finger, whatever is drawn: no tool takes another's.
        bar.setProfileSwitch { _ in }
        #expect(bar.blockTools.count == tools.count + max(0, bar.showsAttachmentsApart ? bar.configuration.attachments.count - 1 : 0))
        for tool in bar.blockTools {
            let middle = CGPoint(x: tool.midX, y: tool.midY)
            let owner = bar.hitTest(middle, with: nil)
            let reach = CGRect(x: tool.maxX - ComposerPlace.height / 2, y: tool.midY, width: 0, height: 0).insetBy(dx: -21.5, dy: -21.5)
            for corner in [CGPoint(x: reach.minX, y: reach.minY), CGPoint(x: reach.maxX, y: reach.maxY)] {
                #expect(bar.hitTest(corner, with: nil) === owner, "\(host): \(corner) is not \(tool)'s")
            }
        }
    }

    /// The tools hold still and keep their touch while the words grow over them.
    @Test(arguments: Host.allCases)
    func theToolsHoldStillUnderTheWords(host: Host) {
        let stage = Self.writing(host)
        defer { stage.tearDown() }
        let bar = stage.bar
        func tools() -> [CGRect] {
            [bar.leadingContent, bar.emoteButton, bar.block.end].map { $0.convert($0.bounds, to: stage.window) }
        }
        let still = tools(), one = bar.field.frame.height
        for draft in ["S", "So good, the light\nat the end is unreal\nand I watched it twice", ""] {
            bar.draftText = draft
            stage.window.layoutIfNeeded()
            stage.layout()
            #expect(zip(tools(), still).allSatisfy { abs($0.midX - $1.midX) < 0.5 && abs($0.midY - $1.midY) < 0.5 },
                    "\(host), \(draft.debugDescription): \(tools()) from \(still)")
            #expect(bar.block.end.worn?.face == (draft.isEmpty ? .microphone : .send))
            #expect(bar.textView.frame.maxY <= Self.frame(bar.emoteButton, in: bar).minY + 0.5, "\(host): the text runs under the tools")
            #expect((bar.field.frame.height > one + 20) == draft.contains("\n"), "\(host): \(bar.field.frame.height) from \(one)")
            for tool in [bar.emoteButton, bar.block.end] {
                let hit = bar.hitTest(tool.convert(CGPoint(x: tool.bounds.midX, y: tool.bounds.midY), to: bar), with: nil)
                #expect(hit?.isDescendant(of: tool) == true, "\(host): the touch went to \(String(describing: hit))")
            }
        }
    }

    /// A conversation and the sheet open with their keys and fold after them; a
    /// field that is not the one being written in stays a row.
    @Test func theRowOpensOnItsOwnKeysOnly() throws {
        for host in Host.rows {
            let stage = ComposerOneLookTests.stage(host)
            defer { stage.tearDown() }
            let bar = stage.bar, row = bar.field.frame
            #expect(bar.configuration.opensOnKeys && !bar.writesInBlock)
            bar.followKeys(open: true)
            #expect(!bar.writesInBlock, "\(host): it opened for another field's keys")
            bar.textView.inputView = UIView(frame: .zero)
            try #require(bar.textView.becomeFirstResponder())
            bar.followKeys(open: true)
            #expect(bar.writesInBlock, "\(host)")
            bar.followKeys(open: false)
            stage.layout()
            #expect(!bar.writesInBlock && bar.field.frame == row, "\(host): \(bar.field.frame) from \(row)")
            #expect(bar.leadingContent.isDescendant(of: bar.leadingBubble) && bar.trailingFace == .microphone)
            #expect(bar.debugTrailingItem != nil && bar.block.end.worn == nil)
        }
    }

    /// ⚠️ A PAGE SWIPED BACK SAYS ITS KEYS LEAVE AS THE SWIPE STARTS (#3273): the
    /// field keeps its shape until the swipe ends.
    @Test func aSwipeBackNeverFoldsTheFieldUnderTheFinger() throws {
        for host in Host.rows {
            let stage = ComposerOneLookTests.stage(host)
            defer { stage.tearDown() }
            let bar = stage.bar, swipe = SwipeStub()
            bar.textView.inputView = UIView(frame: .zero)
            try #require(bar.textView.becomeFirstResponder())
            bar.followKeys(open: true)
            bar.setKeyboardOpen(true)
            bar.draftText = "Hello"
            stage.layout()
            let open = bar.field.frame
            bar.block.hostTransition = { _ in swipe }

            bar.keysWillLeave()
            stage.layout()
            #expect(bar.writesInBlock && bar.isKeyboardOpen && bar.field.frame == open, "\(host): folded under the finger")
            swipe.end(cancelled: true)
            stage.layout()
            #expect(bar.writesInBlock && bar.isKeyboardOpen && bar.field.frame == open, "\(host): a cancelled swipe folded it")

            bar.keysWillLeave()
            swipe.end(cancelled: false)
            #expect(!bar.writesInBlock && !bar.isKeyboardOpen && bar.draftText == "Hello", "\(host): the page gone, still a block")

            // The keys go with no page leaving: it folds at once.
            bar.followKeys(open: true)
            bar.block.hostTransition = { _ in nil }
            bar.keysWillLeave()
            #expect(!bar.writesInBlock, "\(host)")
        }
    }

    /// Nothing of "+"'s bubble is left over the block (#3261), and it is back
    /// with its glass in the row.
    @Test func thePlusBubbleIsAwayWhileTheFieldIsTheBlock() {
        let stage = ComposerOneLookTests.stage(.conversation)
        defer { stage.tearDown() }
        let bar = stage.bar
        let window = bar.convert(bar.bounds, to: nil).insetBy(dx: -500, dy: -1_000)
        let place = bar.leadingBubble.convert(bar.leadingBubble.bounds, to: nil)
        #expect(window.contains(place))
        bar.writesInBlock = true
        stage.layout()
        #expect(bar.leadingBubble.isHidden)
        #expect(!window.intersects(bar.leadingBubble.convert(bar.leadingBubble.bounds, to: nil)))
        #expect(bar.leadingContent.isDescendant(of: bar.field.contentView))
        bar.writesInBlock = false
        stage.layout()
        #expect(!bar.leadingBubble.isHidden && bar.leadingBubble.effect != nil)
        #expect(abs(bar.leadingBubble.convert(bar.leadingBubble.bounds, to: nil).minY - place.minY) < 1)
        #expect(bar.leadingContent.isDescendant(of: bar.leadingBubble))
    }

    /// One inner margin (#3274): the text and the first control start on the
    /// same line, whatever the field holds; the send's disc is as far from the
    /// end as from the bottom.
    @Test(arguments: [0, 1, 2, 4])
    func theTextAndTheFirstControlStartOnOneLine(attachments: Int) throws {
        for host in Host.allCases where host == .conversation || attachments == 0 {
            let stage = Self.writing(host)
            defer { stage.tearDown() }
            let bar = stage.bar, content = bar.field.contentView
            if host == .conversation, attachments > 0 {
                bar.configuration = .conversation(voice: .message, attachments: (0..<attachments).map {
                    ComposerAttachmentSource(id: "test.\($0)", symbol: "photo", title: "Source \($0)") {}
                })
                stage.layout()
            }
            bar.draftText = "Hello"
            stage.layout()
            let caret = bar.textView.caretRect(for: bar.textView.beginningOfDocument)
            let text = bar.textView.convert(caret, to: content).midX
            #expect(abs(text - 16) < 0.6, "\(host): the text at \(text)")
            #expect(abs(bar.placeholderLabel.frame.minX - 16) < 0.5, "\(host): \(bar.placeholderLabel.frame)")
            let first = try #require(Self.firstDrawing(of: bar))
            #expect(abs(first.minX - 16) < 0.5, "\(host), \(attachments) attachments: \(first)")
            let end = Self.frame(bar.block.end, in: bar)
            let disc = ComposerBlockEnd.discSide / 2
            #expect(abs(content.bounds.maxX - end.midX - disc - 8) < 0.5, "\(host): \(end)")
            #expect(abs(content.bounds.maxY - end.midY - disc - 8) < 0.5, "\(host): \(end)")
        }
    }

    /// What the first control draws, in the field: the face, or its glyph.
    private static func firstDrawing(of bar: CommentsInputBar) -> CGRect? {
        if !bar.avatarView.isHidden { return bar.avatarView.convert(bar.avatarView.bounds, to: bar.field.contentView) }
        let button = bar.showsAttachmentsApart ? bar.attachFirst.arrangedSubviews.first as? UIButton : bar.attachButton
        guard let glyph = button?.imageView else { return nil }
        return glyph.convert(glyph.bounds, to: bar.field.contentView)
    }

    /// The attachments one by one where the row has its "+"; past what the line
    /// holds, "+" stays.
    @Test(arguments: [1, 2, 3, 4])
    func theAttachmentsStandInTheBlock(count: Int) throws {
        let stage = ComposerOneLookTests.stage(.conversation)
        defer { stage.tearDown() }
        let bar = stage.bar
        var opened: [Int] = []
        bar.configuration = .conversation(voice: .message, attachments: (0..<count).map { index in
            ComposerAttachmentSource(id: "test.\(index)", symbol: "photo", title: "Source \(index)") { opened.append(index) }
        })
        #expect(bar.attachButton.alpha == 1 && bar.attachFirst.alpha == 0 && bar.attachRow.alpha == 0, "apart in the row")
        bar.writesInBlock = true
        stage.layout()
        let apart = count <= ComposerBlock.maxAttachments
        #expect(bar.showsAttachmentsApart == apart)
        #expect(bar.attachButton.alpha == (apart ? 0 : 1) && bar.attachFirst.alpha == (apart ? 1 : 0))
        guard apart else { return }
        let buttons = (bar.attachFirst.arrangedSubviews + bar.attachRow.arrangedSubviews).compactMap { $0 as? UIButton }
        #expect(buttons.map(\.accessibilityLabel) == (0..<count).map { "Source \($0)" })
        for button in buttons {
            let middle = button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: bar)
            #expect(bar.hitTest(middle, with: nil) === button, "\(button.accessibilityLabel ?? "") lost its touch")
            button.sendActions(for: .primaryActionTriggered)
        }
        #expect(opened == Array(0..<count))
    }

    /// A take has the tools' line and nothing else; the words' comes back after.
    @Test(arguments: Host.allCases)
    func aTakeFoldsTheBlockToOneLine(host: Host) async {
        let stage = Self.writing(host)
        defer { stage.tearDown() }
        let bar = stage.bar, strip = UIView()
        func field() -> CGRect { bar.convert(bar.field.frame, to: stage.window) }
        let open = field()
        bar.showVoiceOverlay(strip)
        stage.layout()
        #expect(abs(field().height - 48) < 0.5 && abs(field().maxY - open.maxY) < 0.5,
                "\(host): \(field()) from \(open)")
        #expect(strip.frame.height == ComposerPlace.height && strip.frame.maxX <= Self.frame(bar.block.end, in: bar).minX + 0.5)
        #expect(await Self.settle { bar.attachFirst.alpha == 0 && bar.attachRow.alpha == 0 })

        bar.showVoiceOverlay(strip) {}
        #expect(bar.block.end.worn?.face == .send, "\(host): a kept take has no send")
        bar.showVoiceOverlay(nil)
        stage.layout()
        #expect(field() == open && bar.block.end.worn?.face == .microphone, "\(host): \(field()) from \(open)")
        #expect((bar.attachFirst.alpha == 1) == (host == .conversation))
    }

    /// ⚠️ A CANCELLED HOLD'S DISC GOES WHERE THE FINGER LEFT IT (the owner's film,
    /// 2026-12-26): on its way home its red faded, and a bare microphone slid
    /// over the emotes. The microphone is back at its own place meanwhile.
    @Test(arguments: Host.allCases)
    func aCancelledHoldLeavesInPlace(host: Host) async {
        let stage = Self.writing(host)
        defer { stage.tearDown() }
        let bar = stage.bar, home = bar.debugOwnBubbleFrame
        bar.beginVoiceHold()
        #expect(bar.block.end.worn == nil, "\(host): the microphone stays under the disc")
        bar.moveVoiceHold(cancel: 1, travel: 120)
        stage.layout()
        let left = bar.debugOwnBubbleFrame
        #expect(left.midX < home.midX - 60, "\(host): guard, the disc follows the finger")
        bar.endVoiceHold()
        #expect(bar.discLeaves && !bar.voiceHoldReturning, "\(host): the disc travels home")
        #expect(abs(bar.debugOwnBubbleFrame.midX - left.midX) < 0.5, "\(host): \(bar.debugOwnBubbleFrame) from \(left)")
        #expect(bar.block.end.worn?.face == .microphone, "\(host): no microphone at its place")
        #expect(await Self.settle { !bar.discLeaves && bar.debugHoldGlyph.isHidden })
        stage.layout()
        #expect(abs(bar.debugOwnBubbleFrame.midX - home.midX) < 0.5 && bar.block.end.alpha == 1)
    }
}

/// A back swipe's transition: under the finger until `end`.
@MainActor
private final class SwipeStub: NSObject, UIViewControllerTransitionCoordinator {
    private var completions: [(any UIViewControllerTransitionCoordinatorContext) -> Void] = []

    func end(cancelled: Bool) {
        isCancelled = cancelled
        let waiting = completions
        completions = []
        for completion in waiting { completion(self) }
    }

    func animate(
        alongsideTransition animation: ((any UIViewControllerTransitionCoordinatorContext) -> Void)?,
        completion: ((any UIViewControllerTransitionCoordinatorContext) -> Void)?
    ) -> Bool {
        if let completion { completions.append(completion) }
        return true
    }

    func animateAlongsideTransition(
        in view: UIView?, animation: ((any UIViewControllerTransitionCoordinatorContext) -> Void)?,
        completion: ((any UIViewControllerTransitionCoordinatorContext) -> Void)?
    ) -> Bool {
        animate(alongsideTransition: animation, completion: completion)
    }

    func notifyWhenInteractionEnds(_ handler: @escaping (any UIViewControllerTransitionCoordinatorContext) -> Void) {}
    func notifyWhenInteractionChanges(_ handler: @escaping (any UIViewControllerTransitionCoordinatorContext) -> Void) {}

    private(set) var isCancelled = false
    let isAnimated = true
    let presentationStyle = UIModalPresentationStyle.none
    let initiallyInteractive = true
    let isInterruptible = true
    let isInteractive = true
    let transitionDuration: TimeInterval = 0.35
    let percentComplete: CGFloat = 0
    let completionVelocity: CGFloat = 1
    let completionCurve = UIView.AnimationCurve.easeInOut
    let containerView = UIView()
    let targetTransform = CGAffineTransform.identity
    func viewController(forKey key: UITransitionContextViewControllerKey) -> UIViewController? { nil }
    func view(forKey key: UITransitionContextViewKey) -> UIView? { nil }
}
