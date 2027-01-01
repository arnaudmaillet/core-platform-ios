import DesignSystem
import UIKit

// THE ROW'S FIRST BUBBLE (#3160, the owner 2026-12-24), the one part of the row
// that differs between hosts (`ComposerConfiguration.leadingBubble`):
//
//     comments              (avatar)  who speaks; a tap switches the profile
//     a conversation        (+)       the menu of what the host can attach
//     nothing to attach     —         the field starts at the row's edge
//
// While writing, all of it is in the field's glass, and a conversation's
// attachments stand there one by one (`CommentsInputBar+Block`).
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
        installLeadingCell(attachButton)
        installLeadingCell(attachFirst)
        for stack in [attachFirst, attachRow] { stack.alpha = 0 }
        attachRow.translatesAutoresizingMaskIntoConstraints = false
        attachRow.spacing = ComposerBlock.toolPitch - Metrics.controlSize
        leadingContent.addSubview(attachRow)
        NSLayoutConstraint.activate([
            attachRow.leadingAnchor.constraint(equalTo: leadingCell.trailingAnchor, constant: attachRow.spacing),
            attachRow.topAnchor.constraint(equalTo: leadingContent.topAnchor),
            attachRow.bottomAnchor.constraint(equalTo: leadingContent.bottomAnchor),
        ])
    }

    /// What the bubble holds, in a view of its own: in the writing block it is the
    /// field's content (`placeLeadingContent`).
    func installLeadingContent() {
        leadingContent.translatesAutoresizingMaskIntoConstraints = false
        leadingBubble.contentView.addSubview(leadingContent)
        leadingContentWidth = leadingContent.widthAnchor.constraint(equalToConstant: Metrics.controlSize)
        leadingContentWidth.isActive = true
        leadingContentPins = [
            leadingContent.leadingAnchor.constraint(equalTo: leadingBubble.leadingAnchor),
            leadingContent.topAnchor.constraint(equalTo: leadingBubble.topAnchor),
            leadingContent.bottomAnchor.constraint(equalTo: leadingBubble.bottomAnchor),
        ]
        NSLayoutConstraint.activate(leadingContentPins)
        leadingCell.translatesAutoresizingMaskIntoConstraints = false
        leadingContent.addSubview(leadingCell)
        NSLayoutConstraint.activate([
            leadingCell.leadingAnchor.constraint(equalTo: leadingContent.leadingAnchor),
            leadingCell.topAnchor.constraint(equalTo: leadingContent.topAnchor),
            leadingCell.bottomAnchor.constraint(equalTo: leadingContent.bottomAnchor),
            leadingCell.widthAnchor.constraint(equalToConstant: Metrics.controlSize),
        ])
    }

    /// `view` over the bubble's own square.
    func installLeadingCell(_ view: UIView) { view.pin(to: leadingCell) }

    /// One attachment, a button of the block.
    private func attachmentButton(_ source: ComposerAttachmentSource) -> UIButton {
        let id = source.id
        let button = UIButton(configuration: .plain(), primaryAction: UIAction { [weak self] _ in
            self?.configuration.attachments.first { $0.id == id }?.action()
        })
        button.configuration?.image = UIImage.symbol(named: source.symbol, configuration: Self.toolGlyphConfiguration)?
            .withTintColor(Self.toolTint, renderingMode: .alwaysOriginal)
        button.configuration?.contentInsets = .zero
        button.maximumContentSizeCategory = .large
        button.accessibilityLabel = source.title
        button.showsLargeContentViewer = true
        button.largeContentTitle = source.title
        button.widthAnchor.constraint(equalToConstant: Metrics.controlSize).isActive = true
        return button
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
        (attachFirst.arrangedSubviews + attachRow.arrangedSubviews).forEach { $0.removeFromSuperview() }
        for (index, source) in configuration.attachments.enumerated() {
            (index == 0 ? attachFirst : attachRow).addArrangedSubview(attachmentButton(source))
        }
        applyAttachmentsApart()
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
        // Empty in the block, over its first tool.
        leadingBubble.isHidden = field.isHidden || !stands || writesInBlock
        // ⚠️ HIDDEN IS NOT ENOUGH: the glass of a menu still closing is UIKit's
        // own, and follows this view until it is done: a disc stood on the first
        // tool for 0.6 s (#3261). Out of the window's sight, it takes it along.
        placePlusBubble(away: writesInBlock && kind == .attachments)
        applyAttachmentsApart()
        // In the block, the face is in the field.
        let after = stands && !writesInBlock
        guard fieldAfterBubble.isActive != after else { return }
        // The one before the other: both at once conflict.
        (after ? fieldAtLeading : fieldAfterBubble).isActive = false
        (after ? fieldAfterBubble : fieldAtLeading).isActive = true
        setNeedsLayout()
    }

    /// "+"'s bubble far under the screen, or back. Another place it was given
    /// stays (the docked field's, `showSurroundings`).
    func placePlusBubble(away: Bool) {
        let out = CGAffineTransform(translationX: 0, y: 4_000)
        guard away != (leadingBubble.transform == out) else { return }
        UIView.performWithoutAnimation { leadingBubble.transform = away ? out : .identity }
    }

    #if DEBUG
    /// The menu "+" opens, nil without one.
    var debugAttachMenu: UIMenu? { attachButton.isHidden ? nil : attachButton.menu }
    /// A tap on the menu's row `id`.
    func debugAttach(_ id: String) { configuration.attachments.first { $0.id == id }?.action() }
    #endif
}
