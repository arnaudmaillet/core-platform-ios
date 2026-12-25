import DesignSystem
import UIKit

// THE ROW'S FIRST BUBBLE (#3160, the owner 2026-12-24), the one part of the row
// that differs between hosts (`ComposerConfiguration.leadingBubble`):
//
//     comments              (avatar)  who speaks; a tap switches the profile
//     a conversation        (+)       the menu of what the host can attach
//     nothing to attach     —         the field starts at the row's edge
//
// A locked or paused take's bin takes its place meanwhile (#2102), and makes one
// where there is none.
extension CommentsInputBar {
    /// "+", plain: the coloured bubble is the send.
    ///
    /// ⚠️ THE GLYPH IS THE GLASS'S OWN CONTENT: the menu grows out of the glass
    /// element and takes what is in it along (PLATFORM_TRAPS.md).
    func installAttachButton() {
        attachButton.configuration?.image = AppSymbol.plus.image(role: .control, Self.rowGlyphConfiguration)
        attachButton.configuration?.baseForegroundColor = Self.bubbleTint
        attachButton.configuration?.contentInsets = .zero
        attachButton.accessibilityLabel = "Add attachment"
        attachButton.showsMenuAsPrimaryAction = true
        attachButton.isHidden = true
        attachButton.pin(to: leadingBubble.contentView)
    }

    /// The host's list, one row each, top to bottom in its order. A row reads
    /// its action off the list as it is tapped: a list that only changed its
    /// actions keeps its menu.
    func applyAttachments() {
        let rows = configuration.attachments.map { source in
            UIAction(
                title: source.title, image: UIImage.symbol(named: source.symbol), identifier: .init(source.id)
            ) { [weak self] action in
                self?.configuration.attachments.first { $0.id == action.identifier.rawValue }?.action()
            }
        }
        attachButton.menu = rows.isEmpty ? nil : UIMenu(children: rows)
        attachButton.preferredMenuElementOrder = .fixed
    }

    /// The bubble as the host's contract, a take's bin and a guest's row ask;
    /// the field after it, or at the row's edge. In the caller's animation.
    func applyLeadingBubble() {
        let showsBin = !voiceDeleteButton.isHidden
        let kind = configuration.leadingBubble
        avatarView.isHidden = showsBin || kind != .avatar
        avatarButton.isHidden = avatarView.isHidden
        attachButton.isHidden = showsBin || kind != .attachments
        let stands = showsBin || kind != .none
        leadingBubble.isHidden = field.isHidden || !stands
        guard fieldAfterBubble.isActive != stands else { return }
        // The one before the other: both at once conflict.
        (stands ? fieldAtLeading : fieldAfterBubble).isActive = false
        (stands ? fieldAfterBubble : fieldAtLeading).isActive = true
        setNeedsLayout()
    }

    #if DEBUG
    /// The menu "+" opens, nil without one.
    var debugAttachMenu: UIMenu? { attachButton.isHidden ? nil : attachButton.menu }
    /// A tap on the menu's row `id`.
    func debugAttach(_ id: String) { configuration.attachments.first { $0.id == id }?.action() }
    #endif
}
