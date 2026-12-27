import DesignSystem
import UIKit

/// The conversation's pin in the top bar: one native item, the same instance
/// for as long as the screen lives, beside the bell. Filled once pinned,
/// disabled while there is nothing to pin (a draft).
@MainActor
final class ConversationPinItem {
    static let identifier = "conversation.pin"

    let item: UIBarButtonItem
    /// The pin as the driver last reported it, nil on a draft.
    private(set) var isPinned: Bool?

    private let onTap: () -> Void
    /// Fills and empties on the viewer's tap (#3179); a pin changed from
    /// elsewhere changes still.
    private lazy var icon = AnimatedBarIcon(.pin, on: item, traits: traits) { [weak self] in self?.showGlyph() }
    private let traits: () -> UITraitCollection

    /// The item's action carries no image: UIKit re-applies an action's image
    /// to its item when it fires.
    init(traits: @escaping () -> UITraitCollection, onTap: @escaping () -> Void) {
        self.traits = traits
        self.onTap = onTap
        let relay = Relay()
        item = BarItems.icon(id: Self.identifier, image: AppSymbol.bookmark.image(), label: "") { relay.fire?() }
        item.tintColor = .label
        relay.fire = { [weak self] in self?.tapped() }
        render(nil)
    }

    func render(_ pinned: Bool?) {
        isPinned = pinned
        item.isEnabled = pinned != nil
        item.accessibilityLabel = pinned == true ? "Unpin conversation" : "Pin conversation"
        if !icon.show(isOn: pinned == true) { showGlyph() }
    }

    func tapped() {
        guard isPinned != nil else { return }
        icon.tapped()
        onTap()
    }

    private func showGlyph() {
        item.image = BarItems.glyph(AppSymbol.bookmark.image(role: .control, isOn: isPinned == true))
    }

    /// The item is made before `self` may be captured.
    @MainActor private final class Relay { var fire: (() -> Void)? }

    /// Internal for tests: whether the pin is moving.
    var debugMoves: Bool { icon.isMoving }
}
