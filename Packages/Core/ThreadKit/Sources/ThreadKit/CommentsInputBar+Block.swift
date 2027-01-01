import DesignSystem
import UIKit

// WRITING, ONE GLASS BLOCK OF TWO LINES (#3160, the owner 2026-12-26: « A. Deux
// lignes, envoi dans le bloc »):
//
//     ╭──────────────────────────────────────╮
//     │ So good, the light at the end|       │   the text, the whole width
//     │ (◉)                          ☺  (➤)  │   who speaks, the emotes, the send
//     ╰──────────────────────────────────────╯
//
// - The quick composer's, on the keys only (`QuickComposer`): in the bar, and for
//   a voice held there, the field is the one-line capsule it was.
// - ONE GLASS, AND ALL OF IT IS ITS CONTENT (the owner on the device,
//   2026-12-26): the face, the emotes, the microphone are IN the field, and
//   stretch with it under a finger. The send alone is a coloured disc
//   (`ComposerBlockEnd`).
// - A conversation's attachments stand there one by one (the owner, 2026-12-26),
//   where the row has its "+": a tap less. More than `maxAttachments`, and "+"
//   stays.
// - The tools keep the last line, the text grows over them.
// - A VOICE TAKE FOLDS IT TO ONE LINE, the tools' (the owner, 2026-12-26: « une
//   seule ligne »): nothing is written meanwhile. The microphone stays under the
//   finger, and the text's line comes back with the words.
//
//     ( 🗑  ● 7″  ▁▂▅▇▅▃▂▁▃▆  ❚❚  (➤) )
//
// - A conversation and the comments sheet open into it on the keys' own curve,
//   and fold back to the row as they go (`ComposerConfiguration.opensOnKeys`).
@MainActor
final class ComposerBlock {
    fileprivate(set) var isOn = false
    fileprivate var row: [NSLayoutConstraint] = []
    fileprivate var block: [NSLayoutConstraint] = []
    fileprivate(set) var textHeight: NSLayoutConstraint?
    /// The first line's middle, from the field's top.
    fileprivate(set) var firstLine: NSLayoutConstraint?
    fileprivate var endAcross: [NSLayoutConstraint] = []
    fileprivate var endDown: [NSLayoutConstraint] = []

    /// How far past the bar's own edges the block reaches, for its margin: a
    /// host's two margins differ (16 pt, then the column's 12).
    fileprivate(set) var overhang: (leading: CGFloat, trailing: CGFloat) = (0, 0)

    /// The microphone and the send, in the field.
    let end = ComposerBlockEnd()

    /// The transition the bar's screen is in (injected by the tests).
    var hostTransition: (UIView) -> UIViewControllerTransitionCoordinator? = { view in
        sequence(first: view as UIResponder, next: \.next).lazy
            .compactMap { $0 as? UIViewController }.first?.transitionCoordinator
    }

    static let maxAttachments = 3
    static let cornerRadius: CGFloat = 24
    /// The block's margin on the screen's sides.
    static let margin: CGFloat = Spacing.sm
    static let faceDiameter: CGFloat = 28
    /// ONE INNER MARGIN (#3274, the owner 2027-01-01): the text, both ends, and
    /// the first control, whatever it is, start on this line. Measured to what
    /// is drawn, never to a touch area.
    static let line: CGFloat = 16
    /// The send's disc, from the end and from the bottom: with its radius, the
    /// field's corner.
    static let discMargin: CGFloat = Spacing.sm
    /// From the field's edges to the tools' cells, whose middle is the disc's.
    @MainActor static var cellInset: CGFloat {
        discMargin - (CommentsInputBar.Metrics.controlSize - ComposerBlockEnd.discSide) / 2
    }
    /// Over the first line, past the row's.
    static let textHead: CGFloat = 2
    /// Between the last line and the tools' own.
    static let textFoot: CGFloat = 2
    /// The tools' line under the text, and alone during a take.
    @MainActor static var toolsHeight: CGFloat { CommentsInputBar.Metrics.controlSize + cellInset }
    @MainActor static var takeHeight: CGFloat { toolsHeight + cellInset }
    /// From one tool to the next: a finger's width each.
    @MainActor static var toolPitch: CGFloat { ComposerPlace.touchSide }
}

extension CommentsInputBar {
    /// The field's content as one line, or as the block: both sets are made
    /// once, one is active.
    func installFieldLayouts() {
        let content = field.contentView
        block.row = [
            textView.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            textView.trailingAnchor.constraint(equalTo: emoteButton.leadingAnchor),
            emoteButton.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            emoteButton.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            placeholderLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: placeholderStart),
            placeholderLabel.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            // "Comment as …" runs under it otherwise.
            placeholderLabel.trailingAnchor.constraint(lessThanOrEqualTo: emoteButton.leadingAnchor),
        ]
        let textHeight = textView.heightAnchor.constraint(equalToConstant: Metrics.controlSize)
        let firstLine = placeholderLabel.centerYAnchor.constraint(
            equalTo: content.topAnchor, constant: Metrics.controlSize / 2
        )
        (block.textHeight, block.firstLine) = (textHeight, firstLine)
        block.block = [
            textHeight, firstLine,
            textView.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -blockTextInset),
            emoteButton.trailingAnchor.constraint(
                equalTo: content.trailingAnchor, constant: -ComposerBlock.toolPitch - ComposerBlock.cellInset
            ),
            emoteButton.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -ComposerBlock.cellInset),
            placeholderLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: ComposerBlock.line),
            placeholderLabel.trailingAnchor.constraint(
                lessThanOrEqualTo: content.trailingAnchor, constant: -ComposerBlock.line
            ),
        ]
        NSLayoutConstraint.activate(block.row)
    }

    /// The block's last button, once the row and its bubble's slot are laid.
    func installBlockEnd() {
        let end = block.end
        end.onTap = { [weak self] in self?.trailingBubbleTapped() }
        end.translatesAutoresizingMaskIntoConstraints = false
        field.contentView.addSubview(end)
        // Where the row's bubble stands: the one takes the other's place there,
        // in from the field's corner once it writes (`placeTools`).
        block.endAcross = [
            end.leadingAnchor.constraint(equalTo: ownBubbleSlot.leadingAnchor),
            end.trailingAnchor.constraint(equalTo: ownBubbleSlot.trailingAnchor),
        ]
        block.endDown = [
            end.topAnchor.constraint(equalTo: ownBubbleSlot.topAnchor),
            end.bottomAnchor.constraint(equalTo: ownBubbleSlot.bottomAnchor),
        ]
        NSLayoutConstraint.activate(block.endAcross + block.endDown)
    }

    /// The tools in from the field's corners, in the block; in the row, in their
    /// own bubbles.
    func placeTools() {
        for constraint in block.endAcross + block.endDown { constraint.constant = -toolsInset }
        for (index, pin) in leadingContentPins.enumerated() { pin.constant = index == 0 ? leadingInset : -toolsInset }
    }

    /// 0 in the row.
    var toolsInset: CGFloat { block.isOn ? ComposerBlock.cellInset : 0 }

    /// The first control's cell, moved so that what it draws starts on the line:
    /// the face's own diameter, or its glyph's own width.
    var leadingInset: CGFloat {
        guard block.isOn else { return 0 }
        let glyph = [voiceDeleteButton, showsAttachmentsApart ? attachFirst.arrangedSubviews.first : attachButton]
            .compactMap { $0 as? UIButton }.first { !$0.isHidden }
        let drawn = avatarView.isHidden
            ? glyph?.configuration?.image?.size.width ?? Metrics.controlSize : ComposerBlock.faceDiameter
        return ComposerBlock.line - (Metrics.controlSize - drawn) / 2
    }

    /// The text view adds its own padding to what it is given.
    private var blockTextInset: CGFloat { ComposerBlock.line - textView.textContainer.lineFragmentPadding }

    /// The placeholder's start in the field, as it stands now.
    var placeholderStart: CGFloat {
        block.isOn ? ComposerBlock.line : Self.placeholderInset(padding: textView.textContainer.lineFragmentPadding)
    }

    var writesInBlock: Bool {
        get { block.isOn }
        set {
            guard newValue != block.isOn else { return }
            let tools = [attachFirst, attachRow, attachButton]
            let shown = tools.map(\.alpha)
            block.isOn = newValue
            block.overhang = newValue ? overhangOfHost : (0, 0)
            leadingEdge.constant = -block.overhang.leading
            fieldAtLeading.constant = -block.overhang.leading
            NSLayoutConstraint.deactivate(newValue ? block.row : block.block)
            NSLayoutConstraint.activate(newValue ? block.block : block.row)
            leadingBubble.effect = nil
            // On the way, what is in the field stands past its edges.
            field.clipsToBounds = !newValue
            placeLeadingContent()
            // A recogniser has one view: the hold is the one that shows.
            (newValue ? block.end : bubbleBar).addGestureRecognizer(microphoneHold)
            sizeRowAction(restingDiscSide)
            let scale = newValue ? ComposerBlock.faceDiameter / Metrics.avatarDiameter : 1
            avatarView.transform = CGAffineTransform(scaleX: scale, y: scale)
            updateTrailingBubble(animated: false)
            applyLeadingBubble()
            // Folding, the field's words come to where the attachments stood.
            for (tool, before) in zip(tools, shown) { fade(tool, from: before) }
            applyFieldGlass()
            applyEmoteFace(inPlace: true)
            field.cornerConfiguration = .capsule(maximumRadius: fieldCornerRadius)
            pinVoiceOverlay()
            updateFieldHeight()
            setNeedsLayout()
        }
    }

    /// The leading bubble's content in that bubble, or in the field's glass, at
    /// the same place on screen.
    private func placeLeadingContent() {
        // Over the field, whose glass covers it in the row's first frames.
        insertSubview(leadingBubble, aboveSubview: field)
        leadingBubble.isUserInteractionEnabled = !block.isOn
        let parent = block.isOn ? field.contentView : leadingBubble.contentView
        let shows = !block.isOn || docking.shown.contains(.leading)
        UIView.performWithoutAnimation {
            // Back where it stands, for the place on screen to be read.
            placePlusBubble(away: false)
            let place = parent.convert(leadingContent.bounds, from: leadingContent)
            leadingContent.transform = .identity
            leadingContent.alpha = shows ? 1 : 0
            parent.addSubview(leadingContent)
            leadingContent.frame = place
            NSLayoutConstraint.activate(leadingContentPins)
        }
    }

    /// Whether the attachments stand in the block one by one.
    var showsAttachmentsApart: Bool {
        writesInBlock && configuration.leadingBubble == .attachments
            && configuration.attachments.count <= ComposerBlock.maxAttachments
    }

    /// The attachments apart, or "+": gone while a take is in the field, whose
    /// bin has their place.
    func applyAttachmentsApart() {
        let apart = showsAttachmentsApart
        let shows = apart && voiceDeleteButton.isHidden && voiceOverlay == nil
        for stack in [attachFirst, attachRow] { stack.alpha = shows ? 1 : 0 }
        attachButton.alpha = apart ? 0 : 1
        let others = apart ? CGFloat(configuration.attachments.count - 1) : 0
        leadingContentWidth.constant = Metrics.controlSize + others * ComposerBlock.toolPitch
        // The first control may be another one, drawn wider or narrower.
        placeTools()
    }

    /// The tools of the block and a take's strip share one line: what leaves is
    /// gone before what comes shows.
    static let toolsGo: TimeInterval = 0.08
    static let toolsCome: TimeInterval = 0.2
    static let toolsWait: TimeInterval = 0.12

    func fadeTools(in shown: Bool, _ change: @escaping () -> Void) {
        UIView.animate(
            withDuration: shown ? Self.toolsCome : Self.toolsGo, delay: shown ? Self.toolsWait : 0,
            options: [.beginFromCurrentState, .allowUserInteraction, .overrideInheritedDuration], animations: change
        )
    }

    /// What was out of the block comes back in its place, after what leaves.
    /// ⚠️ NOT "FROM THE CURRENT STATE": hidden, they are still drawn at 1, and
    /// came back at once over the strip (filmed, 2026-12-26).
    func bringBack(_ tools: [UIView]) {
        for tool in tools { tool.alpha = 0 }
        UIView.animate(withDuration: Self.toolsCome, delay: Self.toolsWait, options: [.allowUserInteraction]) {
            for tool in tools { tool.alpha = 1 }
        }
    }

    /// `tool` to the alpha it was just given, on the tools' own time.
    func fade(_ tool: UIView, from before: CGFloat) {
        let after = tool.alpha
        guard after != before else { return }
        UIView.performWithoutAnimation { tool.alpha = before }
        fadeTools(in: after > before) { tool.alpha = after }
    }

    /// The block's tools as laid out, in the bar: none under a take's strip.
    var blockTools: [CGRect] {
        guard writesInBlock, voiceOverlay == nil else { return [] }
        let leading = showsAttachmentsApart ? attachFirst.arrangedSubviews + attachRow.arrangedSubviews : [leadingContent]
        return (leading + [emoteButton, block.end]).map { $0.convert($0.bounds, to: self) }
    }

    /// The hold's disc before it grows and once it is back: the bubble's size, or
    /// the send's in the block.
    var restingDiscSide: CGFloat { writesInBlock ? ComposerBlockEnd.discSide : Metrics.controlSize }

    /// UIKit says the keys leave.
    ///
    /// ⚠️ A PAGE SWIPED BACK SAYS SO AS THE SWIPE STARTS, the keys still whole
    /// and following the page (#3273): folding there broke the field for as long
    /// as the finger was down. It keeps its shape until the swipe ends: let go
    /// back in place, nothing has changed; the page gone, it folds unseen.
    func keysWillLeave() {
        guard let swipe = block.hostTransition(self), swipe.isInteractive else { return keysLeft() }
        swipe.animate(alongsideTransition: nil) { [weak self] context in
            guard let self else { return }
            guard context.isCancelled else { return UIView.performWithoutAnimation { self.keysLeft() } }
            if !textView.isFirstResponder { keysLeft() }
        }
    }

    private func keysLeft() {
        setKeyboardTop(endFrame: nil)
        setKeyboardOpen(false)
        followKeys(open: false)
    }

    /// The keys came for this field, or went. In their own animation, which
    /// UIKit posts their notification in.
    func followKeys(open: Bool) {
        guard configuration.opensOnKeys, open != writesInBlock, !open || textView.isFirstResponder else { return }
        layoutIfNeeded()
        writesInBlock = open
        superview?.layoutIfNeeded()
    }

    /// What the block takes of the host's margins to stand at its own.
    /// ⚠️ AS LAID OUT, never as drawn: the comments sheet draws itself smaller
    /// while it floats, and grows to the screen's width with the same keys.
    private var overhangOfHost: (leading: CGFloat, trailing: CGFloat) {
        guard configuration.opensOnKeys, let superview else { return (0, 0) }
        let (start, end) = (center.x - bounds.width / 2, center.x + bounds.width / 2)
        return (
            max(0, start - superview.bounds.minX - ComposerBlock.margin),
            max(0, superview.bounds.maxX - end - ComposerBlock.margin)
        )
    }

    /// Whether a take has the block down to its last line.
    var foldsForTake: Bool { writesInBlock && voiceOverlay != nil }

    /// The field's room at the text's end.
    var textTrailingRoom: CGFloat { block.isOn ? blockTextInset : Metrics.emoteSlotWidth }

    /// The text's insets: in the block, the tools stand right under it.
    var textInsets: UIEdgeInsets {
        var insets = Self.fieldInsets(for: textView.font)
        guard block.isOn else { return insets }
        insets.top += ComposerBlock.textHead
        insets.left = blockTextInset
        insets.bottom = ComposerBlock.textFoot
        return insets
    }

    /// The field on one line of text, as it writes.
    var oneLineHeight: CGFloat {
        guard block.isOn else { return Metrics.controlSize }
        let (inRow, inBlock) = (Self.fieldInsets(for: textView.font), textInsets)
        let text = Metrics.controlSize - inRow.top - inRow.bottom
        return text + inBlock.top + inBlock.bottom + ComposerBlock.toolsHeight
    }

    var fieldCornerRadius: CGFloat { block.isOn ? ComposerBlock.cornerRadius : Metrics.controlSize / 2 }
}
