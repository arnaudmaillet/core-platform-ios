import DesignSystem
import Testing
import UIKit
@testable import Chat

/// The conversation's pin fills and empties when it is tapped (#3179), and
/// only then; the item is the same one throughout.
@MainActor
struct ConversationPinItemTests {
    /// A conversation: a tap answers at once, as the inbox does.
    @MainActor private final class Conversation {
        private(set) var isPinned = false
        private(set) lazy var pin: ConversationPinItem = .init(traits: { .current }, onTap: { [weak self] in
            guard let self else { return }
            isPinned.toggle()
            pin.render(isPinned)
        })
    }

    private func still(_ isPinned: Bool) -> UIImage? {
        BarItems.glyph(AppSymbol.bookmark.image(role: .control, isOn: isPinned))
    }

    @Test func aTapPlaysAndTenEndOnTheRightState() {
        let conversation = Conversation(), pin = conversation.pin, item = pin.item
        pin.render(false)
        pin.tapped()
        #expect(pin.debugMoves && conversation.isPinned && item.accessibilityLabel == "Unpin conversation")
        #expect(item.image?.renderingMode == .alwaysTemplate, "the bar's own ink")
        for _ in 0 ..< 9 { pin.tapped() }
        #expect(!conversation.isPinned && item.accessibilityLabel == "Pin conversation" && pin.item === item)
    }

    @Test func whatNobodyTappedStaysStill() {
        let conversation = Conversation(), pin = conversation.pin
        #expect(!pin.item.isEnabled && pin.item.image == still(false), "a draft")
        pin.tapped()
        #expect(!conversation.isPinned && !pin.debugMoves, "a draft has nothing to pin")
        pin.render(true)
        #expect(!pin.debugMoves && pin.item.isEnabled && pin.item.image == still(true), "the inbox's own state")
        pin.render(false)
        #expect(!pin.debugMoves && pin.item.image == still(false))
    }
}
