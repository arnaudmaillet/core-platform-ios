import CoreStorage
import DesignSystem
import EmoteKit
import MediaCore
import MediaUI
import UIKit
import CoreModels
import CoreNavigation
import LaunchArguments

/// THE ONE COMPOSER (#2308): a post's comments and a conversation's
/// messages — and the text post's first message — in the app's native Liquid
/// Glass grammar, built from ONE contract (`configuration`,
/// `ComposerConfiguration`) where each host declares only what differs: its
/// voice, its attachments, its emote panel and its column. One layout, one
/// behaviour, every host: tap to type, hold to talk where the host's voice
/// records, the microphone or the send in the own bubble at the row's end.
///
/// AN INPUT ROW AND A TRAILING COLUMN, one view:
///
///     ——————————————————————————————╭stake╮
///     ——————————————————————————————╰─────╯
///     [avatar/+][field  ☺][🎙/↑][sound/pin]
///
/// The INPUT ROW — the leading bubble, the field and the own bubble — is the
/// bar's bottom edge at rest: a host rests the bar
/// `SnapActionColumn.inputRestingGap` above its footer line, which is
/// `SnapActionColumn.glassGap` above the toolbar's glass (asked 2026-10-01:
/// the field sat too far above the toolbar). The trailing COLUMN (a post's,
/// `ComposerConfiguration.Column.post`) — the rail slot and the stake
/// (boost) bubble over it — is the ACTION COLUMN's two bubbles
/// (`SnapActionColumn`): both the comment band's height, one md apart,
/// standing exactly on the media layout's like pill and sound bubble. The
/// slot rests on the field's line (#669), and the avatar, the field, the own
/// bubble and the slot are one row of `SnapActionColumn.bubbleSize` (#680).
/// The stake (a pill, #669) holds its station over the slot, and a growing
/// field rises BESIDE it. Everything is INSIDE the bar's bounds at rest, so
/// the bar's height (and `restingHeight(for:)`) include it and every host's
/// clearance follows; the empty run left of the column is NOT part of the bar
/// for touches (`point(inside:with:)`), so the stream behind it keeps its taps.
///
/// **THE KEYBOARD MOVES THE INPUT ROW, NEVER THE COLUMN** (asked 2026-10-02).
/// The host pins the BAR at its resting place for good and hands it the
/// keyboard's guide (`riseWithKeyboard(of:)`): only the row — the leading
/// bubble, the field and the own bubble — rides the keyboard's top, above
/// the bar's own bounds, and the column's bubbles stay on the media
/// layout's coordinates (the keyboard covers them). As the row rises clear
/// of the column it WIDENS into the column's width — a function of how far
/// it has risen (`riseProgress(lift:clearance:)`), read off the solved
/// layout on every pass, so it follows the keyboard's own animation and an
/// interactive dismissal frame by frame.
///
/// The slot wears the host's action — REPOST on a post, nothing on a post
/// that does not exist yet (`railFace`) — and nothing else: typing never
/// changes it.
///
/// A BUBBLE, THE FIELD, A BUBBLE (#3160), ONE LOOK ON EVERY HOST (#2913):
/// - the LEADING bubble is the viewer's avatar in comments, "+" and its menu in
///   a conversation (`CommentsInputBar+LeadingBubble`);
/// - the EMOTE button is in the field, at its trailing end, in every state
///   (`CommentsInputBar+EmoteButton`);
/// - the OWN BUBBLE, trailing, is the microphone over an empty field and the
///   send from the first character (`CommentsInputBar+TrailingBubble`).
/// Nothing in the row moves on focus or while the reader writes.
public final class CommentsInputBar: UIView {
    /// Fired with trimmed, non-empty text; the field clears itself first.
    public var onSend: ((String) -> Void)?
    /// Fired by the boost (star) button with what to spend — the tap's
    /// default amount, or a pick from the long-press menu (the default, or
    /// one ×100 shot). The spend itself is the host's affair (it owns the post
    /// identity and the wallet); the refusal comes back through
    /// `playBoostDenied`.
    public var onBoost: ((WalletStakeSpend) -> Void)?
    /// Fired by the boost menu's Undo entry — the host refunds the session
    /// spend (it owns the tally and the wallet; the bar only shows the door).
    public var onBoostUndo: (() -> Void)?

    // MARK: The contract (#2308)

    /// What this host declares — its voice, its attachments, its emote panel
    /// and its column — and nothing else: the row, its bubbles, tap to type and
    /// hold to talk are the composer's, the same for every host. A post's
    /// comments by default.
    public var configuration: ComposerConfiguration = .comments {
        didSet { applyConfiguration(from: oldValue) }
    }

    private func applyConfiguration(from old: ComposerConfiguration) {
        if !ComposerConfiguration.sameEntries(configuration.attachments, old.attachments) { applyAttachments() }
        if configuration.leadingBubble != old.leadingBubble { applyLeadingBubble() }
        if configuration.column != old.column { applyColumn() }
        if configuration.ground != old.ground { applyGround() }
        guard configuration.voice != old.voice else { return }
        // The hold exists only where the field records (a comment's keeps UIKit's long press).
        if speaksFromField {
            field.addGestureRecognizer(fieldVoiceHold)
        } else {
            field.removeGestureRecognizer(fieldVoiceHold)
        }
        updateFieldAction()
    }

    /// No column (a conversation, the comments sheet): no stake, no slot —
    /// whatever the column's faces were last set to.
    private func applyColumn() {
        guard configuration.column == .none else { return }
        showsStake = false
        railFace = .noSlot
    }

    /// The voice hold (#2102, #2183): the empty field's long press, wherever
    /// the host's voice records (`speaksFromField`).
    public enum VoiceHoldEvent: Equatable {
        /// The empty field's long press began.
        case began
        /// The finger's travel from touch-down: `leading` toward the leading
        /// edge (mirrored right-to-left), `up` upward.
        case moved(leading: CGFloat, up: CGFloat)
        case ended(leading: CGFloat)
        /// The system took the touch.
        case cancelled
        /// A tap on the microphone (#3160), or VoiceOver's double-tap: it
        /// records straight away, locked, no finger to hold.
        case handsFree
    }

    /// The recorder's ear (`VoiceComposer.attach`). The microphone shows only
    /// once one listens (`promisesVoice`).
    var onVoiceHold: ((VoiceHoldEvent) -> Void)? {
        didSet {
            guard (onVoiceHold == nil) != (oldValue == nil) else { return }
            updateFieldAction()
        }
    }

    /// Whether the row PROMISES a voice — the microphone, the field's hold,
    /// VoiceOver's record action: where the host's voice records and a
    /// recorder listens. A post's comments declare a voice comment (#2309),
    /// but a source that carries none attaches no recorder, and its row
    /// promises nothing: the own bubble is the send in every state.
    var promisesVoice: Bool { speaksFromField && onVoiceHold != nil }

    /// A comment's reply is armed with the keyboard up — a row's tap focuses
    /// the field — and goes with it (`onIdleDismiss`): so a voice reply
    /// (#2309) is held from the focused, empty field while a reply is armed.
    /// Elsewhere, focused, the field writes (2026-11-08) and the microphone
    /// beside it records (#3160).
    var recordsReplyWhileWriting: Bool { configuration.voice == .comment && replyName != nil }

    private var voiceHoldStart: CGPoint = .zero
    private var voiceHoldStartedAt: CFTimeInterval = 0

    /// THE FIELD'S HOLD (the owner, 2026-11-07): where the host's voice
    /// records (`speaksFromField`) a long press on the empty field records,
    /// as the microphone's — the own bubble grows into the mic — and a tap writes.
    /// Later than a tap (0.3 s); a draft keeps the field's native long press
    /// (the loupe, the selection).
    private lazy var fieldVoiceHold = makeVoiceHold()
    /// The microphone's own hold (#3160), the field's in every way: the same
    /// wait, the same slides. Focus or not, it records.
    private(set) lazy var microphoneHold = makeVoiceHold()

    private func makeVoiceHold() -> UILongPressGestureRecognizer {
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(voiceHeld(_:)))
        hold.minimumPressDuration = 0.3
        hold.delegate = self
        return hold
    }

    /// Where the mic and the lock stand while a hold records: the own bubble,
    /// which grows into the mic (#2102).
    var voiceHoldAnchor: UIView { rowActionButton }

    /// THE OWN BUBBLE (#2102, Telegram's; every host since #2308), at the row's
    /// end: the microphone, then the send (`CommentsInputBar+TrailingBubble`,
    /// #3160). It belongs to the INPUT ROW: it rides the keyboard with the
    /// field; a post's column stays down.
    /// At rest it is a bar's item; this one is its place, and a hold's disc.
    let bubbleBar = TrailingBubbleBar()
    let rowActionButton = UIButton(configuration: .plain())
    /// The disc's glass (`CapsuleGlassView`, `applyOwnBubbleGlass`).
    let ownBubbleGlass = CapsuleGlassView()

    /// Whether the empty field's long press records: the host's voice
    /// (`ComposerConfiguration.voice`) — a post's comments record a voice
    /// comment (#2309). Off, the field only writes, and nothing promises a
    /// voice.
    var speaksFromField: Bool { configuration.voice.records }
    /// THE EMOTE BUTTON, in the field at its trailing end in every state
    /// (#3160, `CommentsInputBar+EmoteButton`).
    let emoteButton = UIButton(configuration: .plain())
    /// Whether the bar has had a real layout: the first is never animated.
    var hasLaidOutOnce = false

    // MARK: The hold's bubble (#2102)

    /// How big the action bubble grows under a held finger — the bubble
    /// itself, not a disc laid over it (the owner, 2026-11-07).
    static let voiceHoldSide: CGFloat = 76
    var voiceHolding = false
    private var voiceHoldShift: CGFloat = 0
    private var voiceHoldSwell: CGFloat = 1
    private(set) var voiceHoldTrash = false
    private var rowActionWidth: NSLayoutConstraint!
    private var rowActionHeight: NSLayoutConstraint!
    private var rowActionTrailing: NSLayoutConstraint!
    private var rowActionBottom: NSLayoutConstraint!
    /// The held bubble's glyph — the mic, the bin — a view of the bar's own
    /// centred on the bubble by constraints: solved in the same pass as the
    /// bubble's size and place, it stays centred through every move. Drawn
    /// by the button, it lagged its glass and drifted off centre (filmed,
    /// 2026-11-07).
    private let holdGlyph = UIImageView()
    private static let holdGlyphConfiguration = UIImage.SymbolConfiguration(pointSize: 24, weight: .semibold)
    /// The hold is over and the bubble shrinks home: the bar's glyph carries
    /// the field action's symbol back, and the button takes it over once
    /// the bubble has landed (`landVoiceHold`).
    private(set) var voiceHoldReturning = false
    /// The bubble wears the hold's face, on its way home or out of the bar
    /// too, until the resting one is put on (`wearRestingFace`).
    private(set) var wearsHoldFace = false
    /// The held glyph fades away with a bubble stepping aside.
    private var holdGlyphLeaving = false

    /// The hold began: the bubble grows where it stands and wears the mic.
    /// Its glass is sized by its constraints, never a transform: it redraws
    /// at every size, as a system bubble swells.
    func beginVoiceHold() {
        guard !voiceHolding else { return }
        voiceHolding = true
        voiceHoldReturning = false
        if holdGlyphLeaving {
            holdGlyphLeaving = false
            holdGlyph.layer.removeAllAnimations()
            holdGlyph.alpha = 1
            holdGlyph.transform = .identity
        }
        voiceHoldShift = 0
        voiceHoldSwell = 1
        voiceHoldTrash = false
        // Under a finger the item's glass is swollen: the disc grows from there.
        let pressed = [.began, .changed].contains(microphoneHold.state)
        if pressed {
            sizeRowAction(TrailingBubbleBar.pressedSide)
            UIView.performWithoutAnimation { layoutIfNeeded() }
        }
        applyVoiceHoldFace()
        // ⚠️ A glass's capsule takes its radius when it is drawn: unflushed, the
        // disc grew from the corners of its resting size, a rounded square.
        if pressed, window != nil { CATransaction.flush() }
        layOutVoiceHold(spring: 0.42, bounce: 0.3)
    }

    /// The finger slides toward cancel: the bubble follows it, and wears
    /// the bin a little of the way in — the mic again if the finger comes
    /// back.
    func moveVoiceHold(cancel: CGFloat, travel: CGFloat) {
        guard voiceHolding else { return }
        voiceHoldShift = cancel * travel
        let trash = cancel > 0.15
        if trash != voiceHoldTrash {
            voiceHoldTrash = trash
            applyVoiceHoldFace()
        }
        layOutVoiceHold(spring: nil)
    }

    /// The voice's level, 0…1: the held bubble breathes with it.
    func setVoiceHoldLevel(_ level: Float) {
        guard voiceHolding, !MotionPreference.reducesMotion else { return }
        voiceHoldSwell = 1 + CGFloat(min(1, level * 2)) * 0.12
        layOutVoiceHold(spring: 0.15, bounce: 0)
    }

    /// The hold is over — locked, sent, cancelled: the bubble springs back
    /// to its place, its size and its face.
    func endVoiceHold() {
        guard voiceHolding else { return }
        voiceHolding = false
        voiceHoldShift = 0
        voiceHoldSwell = 1
        voiceHoldTrash = false
        // The resting face rides home on the glyph: the microphone, or the send
        // of a take now locked. In the bar (#3170) no microphone waits: it goes.
        voiceHoldReturning = keepsTake || !docking.isDocked
        if voiceHoldReturning { applyVoiceHoldFace() } else { carryHoldGlyphAway() }
        layOutVoiceHold(spring: 0.42, bounce: 0.15) { [weak self] in self?.landVoiceHold() }
    }

    /// The bubble goes under the held glyph: the glyph shrinks and fades with
    /// it, wearing what it wore.
    private func carryHoldGlyphAway() {
        guard !holdGlyph.isHidden else { return }
        holdGlyphLeaving = true
        let finish = { [weak self] in
            guard let self, self.holdGlyphLeaving else { return }
            self.holdGlyphLeaving = false
            self.holdGlyph.isHidden = true
            self.holdGlyph.alpha = 1
            self.holdGlyph.transform = .identity
        }
        guard window != nil, !MotionPreference.reducesMotion else { return finish() }
        // In the bar, before the item whose place it had shows its own glyph.
        UIView.animate(springDuration: 0.16, bounce: 0, options: [.beginFromCurrentState]) {
            self.holdGlyph.alpha = 0
            self.holdGlyph.transform = CGAffineTransform(scaleX: 0.5, y: 0.5)
        } completion: { _ in
            finish()
        }
    }

    /// The bubble is home: the button wears the field action's symbol
    /// again, where the bar's glyph has just brought it.
    private func landVoiceHold() {
        guard voiceHoldReturning, !voiceHolding else { return }
        voiceHoldReturning = false
        wearRestingFace(animated: false)
    }

    /// The bubble's resting face: the microphone, or the send. Put on in place
    /// where a disc has just brought it; else it comes in as a bar's item does.
    func wearRestingFace(animated: Bool = false) {
        applyVoiceHoldFace()
        updateTrailingBubble(animated: animated)
    }

    var isVoiceHolding: Bool { voiceHolding }

    private func sizeRowAction(_ side: CGFloat) {
        let grow = (side - Metrics.controlSize) / 2
        rowActionWidth.constant = side
        rowActionHeight.constant = side
        rowActionTrailing.constant = grow - voiceHoldShift
        rowActionBottom.constant = grow
    }

    /// The bubble's size and place for the hold as it stands, grown about
    /// its own centre, slid toward cancel.
    private func layOutVoiceHold(
        spring duration: TimeInterval?, bounce: CGFloat = 0, landed: (() -> Void)? = nil
    ) {
        sizeRowAction(voiceHolding ? Self.voiceHoldSide * voiceHoldSwell : Metrics.controlSize)
        guard let duration, window != nil, !MotionPreference.reducesMotion else {
            setNeedsLayout()
            landed?()
            return
        }
        UIView.animate(
            springDuration: duration, bounce: bounce, options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            self.layoutIfNeeded()
        } completion: { _ in
            landed?()
        }
    }

    /// The held disc's face: the mic on the brand's glass, the bin on red past
    /// the cancel's start (`applyOwnBubbleGlass`) — each change the symbol's own
    /// Replace, quick enough to keep up with the glass's colour — then, on its
    /// way home, the resting microphone, or a locked take's send. At rest it shows
    /// nothing: the bubble is a bar's item (`bubbleBar`).
    ///
    /// ⚠️ THE GLYPH IS THE BAR'S (`holdGlyph`), on the way back too: drawn by a
    /// button in the disc, it slid to the centre from the disc's top-left corner
    /// (filmed, 2026-11-07). Each symbol carries its own size, so a Replace never
    /// resizes the outgoing one first, and the last is the size the item draws.
    func applyVoiceHoldFace() {
        wearsHoldFace = voiceHolding || voiceHoldReturning
        if voiceHolding { bubbleBar.wear(nil, animated: false) }
        let glyph = voiceHolding
            ? (voiceHoldTrash ? AppSymbol.trash : .mic).image(role: .primary, Self.holdGlyphConfiguration)
            : (keepsTake ? Self.sendArrowImage : Self.microphoneImage)
        if !wearsHoldFace {
            if !holdGlyphLeaving { holdGlyph.isHidden = true }
        } else if holdGlyph.isHidden {
            holdGlyph.image = glyph
            holdGlyph.isHidden = false
        } else if let glyph, holdGlyph.image != glyph {
            holdGlyph.setSymbolImage(glyph, contentTransition: .replace.offUp, options: .speed(2))
        }
        applyOwnBubbleGlass()
    }

    /// The own bubble's room at the row's end: its side and the gap before
    /// it — none while there is no input row (a guest's sign-up, a post that
    /// takes no comments).
    private var ownBubbleInset: CGFloat {
        field.isHidden ? 0 : Metrics.controlSize + Spacing.sm
    }

    /// Where the own bubble RESTS: at the row's end, short of a post's slot
    /// by the slot's room as the rise leaves it (`applyRise`) — so the
    /// bubble rides the keyboard with the row and stands beside the column
    /// at rest. The bubble's hold grows and slides it about this place.
    let ownBubbleSlot = UILayoutGuide()
    private var ownBubbleSlotTrailing: NSLayoutConstraint!

    #if DEBUG
    /// The input row — the leading bubble and the field — shows (#2216).
    var debugShowsInputRow: Bool { !field.isHidden && !leadingBubble.isHidden }
    var debugRowActionButton: UIButton { rowActionButton }
    var debugHoldGlyph: UIImageView { holdGlyph }
    var debugShowsRowAction: Bool { !rowActionButton.isHidden }
    /// Whether the own bubble is the send, or on its way to it.
    var debugShowsSend: Bool { bubbleBar.worn?.face == .send }
    /// The emote panel stands in for the keyboard.
    var debugShowsEmotePanel: Bool { emotes.isShowingPanel }
    /// The placeholder's words.
    var debugPlaceholder: String? { placeholderLabel.text }
    /// The placeholder's frame and the field's, in the field's space.
    var debugPlaceholderFrame: CGRect { placeholderLabel.frame }
    var debugPlaceholderAlignment: NSTextAlignment { placeholderLabel.textAlignment }
    var debugFieldBounds: CGRect { field.contentView.bounds }
    /// Whether the field's long press would begin now.
    var debugFieldHoldBegins: Bool { gestureRecognizerShouldBegin(fieldVoiceHold) }
    /// Whether the microphone's would.
    var debugMicrophoneHoldBegins: Bool { gestureRecognizerShouldBegin(microphoneHold) }
    /// The field's text view, for its VoiceOver actions.
    var debugTextView: UITextView { textView }
    /// The field's trailing edge from the bar's, as last laid out.
    var debugFieldTrailingInset: CGFloat { -fieldTrailing.constant }
    #endif

    #if DEBUG
    var debugShowsVoiceDelete: Bool { !voiceDeleteButton.isHidden }
    func debugTapVoiceDelete() { voiceDeleteButton.sendActions(for: .primaryActionTriggered) }
    #endif

    /// Shows a recording strip or bar in the field's place (#2102): the text
    /// and the emote button go. `onSend` is given for a take that is kept, locked
    /// or paused: the row's last bubble is its send (the owner, 2026-12-26: the
    /// send always in the same place). Nil gives the field back.
    ///
    /// In the row the field's content changes as a bar's item does
    /// (`ContentMorphBar`). Where the field itself moves meanwhile — in the
    /// bar's capsule, or making room for the bin — its parts fade and slide.
    /// `restyle` puts the strip in its next state, sprung or, in a morph, at once.
    func showVoiceOverlay(
        _ overlay: UIView?, onSend: (() -> Void)? = nil, restyle: ((_ animated: Bool) -> Void)? = nil
    ) {
        let previous = voiceOverlay
        let animated = window != nil && !MotionPreference.reducesMotion
        let kept = overlay != nil && onSend != nil
        let morphs = animated && !docking.isDocked && configuration.leadingBubble != .none
            && (previous !== overlay || kept != keepsTake)
        voiceOverlay = overlay
        let showing = overlay != nil
        sendKeptTake = overlay == nil ? nil : onSend
        // Its disc still on its way home takes the face it lands with.
        if voiceHoldReturning { applyVoiceHoldFace() }
        updateFieldAction()
        onVoiceOverlayChange?(showing)
        guard morphs else {
            fieldMorph.finish()
            restyle?(true)
            return placeVoiceOverlay(overlay, after: previous, animated: animated)
        }
        fieldMorph.play(in: field.contentView) {
            restyle?(false)
            self.placeVoiceOverlay(overlay, after: previous, animated: false)
            self.field.contentView.layoutIfNeeded()
            if let strip = overlay as? VoiceRecordingStrip, strip.mode == .locked { strip.drawLiveLevels() }
        } then: { [weak self] in
            (self?.voiceOverlay as? VoiceRecordingStrip)?.blinkAfresh()
        }
    }

    private func placeVoiceOverlay(_ overlay: UIView?, after previous: UIView?, animated: Bool) {
        setFieldWordsShown(overlay == nil, animated: animated)
        if let previous, previous !== overlay { retireVoiceOverlay(previous, animated: animated) }
        guard let overlay else { return }
        if previous === overlay {
            // The same strip, another bar (locked, paused): only its end moves.
            voiceOverlayTrailing?.isActive = false
            voiceOverlayTrailing = voiceOverlayTrailingConstraint(for: overlay)
            voiceOverlayTrailing?.isActive = true
            if animated {
                UIView.animate(springDuration: 0.45, bounce: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                    self.field.contentView.layoutIfNeeded()
                }
            }
            return
        }
        // A strip still leaving (cancelled, then held again) starts over.
        overlay.layer.removeAllAnimations()
        overlay.removeFromSuperview()
        overlay.translatesAutoresizingMaskIntoConstraints = false
        field.contentView.addSubview(overlay)
        let trailing = voiceOverlayTrailingConstraint(for: overlay)
        voiceOverlayTrailing = trailing
        NSLayoutConstraint.activate([
            overlay.leadingAnchor.constraint(equalTo: field.contentView.leadingAnchor, constant: Spacing.md),
            trailing,
            overlay.topAnchor.constraint(equalTo: field.contentView.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: field.contentView.bottomAnchor),
        ])
        // ⚠️ LAID OUT AT ONCE, OUTSIDE ANY ANIMATION (the owner, 2026-11-07):
        // left to the next pass, the strip was laid out inside the bubble's
        // grow spring, and its parts flew in from the field's top-left
        // corner the first time it showed.
        UIView.performWithoutAnimation {
            field.contentView.layoutIfNeeded()
            overlay.layoutIfNeeded()
        }
        overlay.alpha = 1
        overlay.transform = .identity
        guard animated else { return }
        // In: it fades in sliding a little from the end it comes from.
        overlay.alpha = 0
        overlay.transform = CGAffineTransform(translationX: Self.voiceOverlaySlide * layoutDirectionSign, y: 0)
        UIView.animate(springDuration: 0.4, bounce: 0.1, options: [.allowUserInteraction, .beginFromCurrentState]) {
            overlay.alpha = 1
            overlay.transform = .identity
        }
    }

    /// How far a take's strip slides as it comes in or leaves.
    static let voiceOverlaySlide: CGFloat = 16

    private var layoutDirectionSign: CGFloat { effectiveUserInterfaceLayoutDirection == .rightToLeft ? -1 : 1 }

    private var voiceOverlayTrailing: NSLayoutConstraint?

    private func voiceOverlayTrailingConstraint(for overlay: UIView) -> NSLayoutConstraint {
        overlay.trailingAnchor.constraint(
            equalTo: field.contentView.trailingAnchor, constant: keepsTake ? -Spacing.sm : 0
        )
    }

    /// The strip leaves — sent, cancelled: it fades out sliding toward the
    /// cancel's side, unless it is shown again meanwhile.
    private func retireVoiceOverlay(_ overlay: UIView, animated: Bool) {
        guard animated else {
            overlay.removeFromSuperview()
            return
        }
        UIView.animate(withDuration: docking.isDocked ? 0.1 : 0.22, delay: 0, options: [.beginFromCurrentState]) {
            overlay.alpha = 0
            overlay.transform = CGAffineTransform(translationX: -Self.voiceOverlaySlide * self.layoutDirectionSign, y: 0)
        } completion: { _ in
            // Shown again meanwhile, or gone on in another bar (`VoiceComposer.standIn`).
            guard self.voiceOverlay !== overlay, overlay.superview === self.field.contentView else { return }
            overlay.removeFromSuperview()
            overlay.alpha = 1
            overlay.transform = .identity
        }
    }

    private(set) var voiceOverlay: UIView?
    /// Sends the take shown, once it is kept: locked or paused.
    private(set) var sendKeptTake: (() -> Void)?
    var keepsTake: Bool { sendKeptTake != nil }
    /// A take shows in the field's place, or the field is back: hosts clear
    /// what floats over the composer's end (the lock rises there).
    public var onVoiceOverlayChange: ((Bool) -> Void)?

    /// The bin in the leading bubble while a voice take can be thrown away
    /// (#2102): `onDelete` nil gives the avatar or the "+" back. One changes
    /// into the other as a bar's item does. A row with no leading bubble makes room for it.
    func showVoiceDelete(_ onDelete: (() -> Void)?) {
        onVoiceDelete = onDelete
        let showing = onDelete != nil
        guard voiceDeleteButton.isHidden == showing else { return }
        let swap = {
            self.voiceDeleteButton.isHidden = !showing
            self.applyLeadingBubble()
        }
        // In the bar the bin comes and goes with its bubble, no face before
        // or after it (#3170): it is taken off once the bubble is gone.
        if docking.isDocked { leadingMorph.finish() }
        if docking.isDocked, !showing { return }
        guard window != nil, !docking.isDocked, !MotionPreference.reducesMotion else { return swap() }
        guard configuration.leadingBubble != .none else {
            // The bubble comes, or goes, with the strip's own spring.
            UIView.animate(
                springDuration: 0.45, bounce: 0, options: [.allowUserInteraction, .beginFromCurrentState]
            ) {
                swap()
                self.layoutIfNeeded()
            }
            return
        }
        leadingMorph.play(in: leadingBubble.contentView, swap)
    }

    @objc private func voiceHeld(_ hold: UILongPressGestureRecognizer) {
        let point = hold.location(in: self)
        let rightToLeft = effectiveUserInterfaceLayoutDirection == .rightToLeft
        let leading = rightToLeft ? point.x - voiceHoldStart.x : voiceHoldStart.x - point.x
        let up = voiceHoldStart.y - point.y
        switch hold.state {
        case .began:
            voiceHoldStart = point
            voiceHoldStartedAt = CACurrentMediaTime()
            onVoiceHold?(.began)
        case .changed:
            onVoiceHold?(.moved(leading: leading, up: up))
        case .ended:
            // ⚠️ THE MICROPHONE LET GO OF BEFORE THE TAKE SHOWS IS A TAP
            // (#3160), a slow one: it goes on hands-free. As the field's, it
            // began a take and threw it away.
            let heldFor = CACurrentMediaTime() - voiceHoldStartedAt
            let isTap = hold === microphoneHold
                && VoiceHoldGesture.release(heldFor: heldFor, leading: leading) == .tap
            onVoiceHold?(isTap ? .handsFree : .ended(leading: leading))
        default:
            onVoiceHold?(.cancelled)
        }
    }
    /// One phase of an interactive vertical page-swipe born on the bar.
    public enum PageSwipePhase { case began, changed, ended }
    /// A vertical drag anywhere on the bar (field, buttons, gaps) drives the
    /// feed pager INTERACTIVELY — the bar forwards the raw translation and
    /// velocity, and the host offsets the parent scroll view in real time
    /// (the finger-linked page drag), settling on release. The bar OWNS the
    /// pan because the feed pager cannot wrest a drag from the text-input
    /// stack (empirically: neither cancellation opt-in nor arbitration
    /// passthrough starts the pager's own pan here) — so the bar detects it
    /// and the host drives `contentOffset` directly. `translation`/
    /// `velocity` are the pan's vertical components; up (negative) pages to
    /// the next post. Hosts that leave it nil (the pushed comments screen,
    /// the conversation) have no page-swipe.
    public var onPageSwipe: ((PageSwipePhase, _ translation: CGFloat, _ velocity: CGFloat) -> Void)?

    /// Disables sending while a comment is in flight (the send's spinner).
    public var isSending = false {
        didSet { updateFieldAction() }
    }

    /// What the rail slot wears — see `railFace`.
    public enum RailFace: Equatable {
        /// No bubble in the slot: a draft post, which has nothing to repost
        /// yet. The slot keeps its station (the stake's stands on it).
        case empty
        /// The post's repost — drawn without an action today, like the
        /// toolbar's (`onRailAction` is the host's to wire).
        case repost
        /// This conversation pinned to the top of the inbox, or not.
        case pin(isPinned: Bool)
        /// The post's sound (#671): the snap feed's sound bubble's cover, on
        /// that bubble's frame.
        case sound(SnapSoundFace)
        /// No slot at all (#1790): a text post, which has no sound (#1999). Unlike `.empty`,
        /// the field widens into the slot's place.
        case noSlot
        /// The post's Share (#1999): a pushed text page's slot, in the
        /// sound's old place. The toolbar's glyph, label and identifier.
        case share
        /// The way back to the stream's start (#1929): scrolled away from the
        /// newest message (`down`), or from a post's text. The slot's own
        /// action moves to a hold (`HoldToArmPresenter`).
        case returnTo(down: Bool)
    }

    /// Whether the slot has a place in the row: the field stops short of it.
    var keepsRailSlot: Bool { railFace != .noSlot }

    /// The slot's face: ONE glass button wearing the host's action. It is the
    /// action and only the action — a draft never turns it into send (asked
    /// 2026-10-02: the send is the own bubble's, and the column's bubbles never
    /// change meaning under the thumb).
    public var railFace: RailFace = .empty {
        didSet {
            // No column (`ComposerConfiguration.Column.none`): no slot,
            // whatever a host's page state asks.
            if configuration.column == .none, railFace != .noSlot { railFace = .noSlot }
            guard railFace != oldValue else { return }
            applyRailFace()
            // The slot came or went (#1790): the field's edge moves with the
            // next layout pass, which the page change carries.
            if (railFace == .noSlot) != (oldValue == .noSlot) { setNeedsLayout() }
        }
    }

    /// Whether the rail face can act — a conversation that does not exist
    /// yet has nothing to pin. Send is never held back by it.
    var isRailFaceEnabled = true {
        didSet { applyRailFace() }
    }

    /// The rail face was tapped (repost, pin, the sound's mute), whatever the
    /// field holds.
    public var onRailAction: (() -> Void)?
    /// The SOUND face was held: the host toggles the sound (#683). Other
    /// faces, and a post with no sound, ignore a hold.
    public var onRailLongPress: (() -> Void)?

    @objc private func railHeld(_ recogniser: UILongPressGestureRecognizer) {
        guard recogniser.state == .began else { return }
        holdRail()
    }

    private func holdRail() {
        guard case .sound(let face) = railFace, face.isAvailable else { return }
        onRailLongPress?()
    }

    /// The slot's button, for a host that hangs its own hold on it (#1929,
    /// `HoldToArmPresenter`).
    public var railHoldTarget: UIView { railButton }
    /// The sound face's cover as drawn now — the way back's hold carries it
    /// on its disc (#1929).
    public var railCoverImage: UIImage? { railCoverView.image }

    /// A recognised hold on the slot, for tests (`railHeld`'s `.began`).
    func debugHoldRail() { holdRail() }

    /// Whether the bar DRAWS its trailing column (the stake and the rail
    /// slot), or only RESERVES its room for a column drawn above it — the
    /// snap feed's page, whose like pill and sound bubble stay on screen
    /// when the comments take the page (#695). Reserved, the two buttons
    /// keep their stations — the resting height, the field's trailing inset
    /// and the keyboard's rise read the same frames — but draw nothing and
    /// take no touch.
    public var hostsActionColumn = true {
        didSet {
            guard hostsActionColumn != oldValue else { return }
            railButton.isUserInteractionEnabled = hostsActionColumn
            boostButton.isUserInteractionEnabled = hostsActionColumn
            if hostsActionColumn {
                boostButton.alpha = 1
                redrawRailFace()
            } else {
                applyReservedColumn()
            }
        }
    }

    private func applyReservedColumn() {
        guard !hostsActionColumn else { return }
        railButton.alpha = 0
        boostButton.alpha = 0
        railRecord.setSpinning(false)
    }

    /// Whether the column carries the stake bubble. A conversation's does not:
    /// there is nothing there to like. The slot stays where it was.
    public var showsStake = true {
        didSet {
            if configuration.column == .none, showsStake { showsStake = false }
            guard showsStake != oldValue else { return }
            applyStakeStation()
        }
    }

    /// The bar's height at rest in `category`: the trailing column (the slot
    /// on the bottom line, the stake over it), or one
    /// empty line never less than the field's floor when a large text size
    /// makes the field the taller. For a host that places something against
    /// the resting bar before it is laid out.
    ///
    /// ⚠️ NOT A CONSTANT. The field grows with the text size — 38pt up to the
    /// large sizes, about 80pt at the largest accessibility size — so this
    /// asks a text view set up like the bar's own (`updateFieldHeight`), and
    /// gets the answer the bar will reach. Cached per size.
    ///
    /// The column is the slot, the stake and their gap (the slot alone
    /// without the stake) — the stake the like pill with the like face, a
    /// bubble without — and the field grows beside the stake rather than
    /// under it.
    public static func restingHeight(
        for category: UIContentSizeCategory, showsStake: Bool = true, likeFace: Bool = true
    ) -> CGFloat {
        let bubble = SnapActionColumn.bubbleSize
        let column = bubble + (showsStake ? stakeSide(likeFace: likeFace) + SnapActionColumn.gap : 0)
        return max(column, restingInputRowHeight(for: category))
    }

    /// The INPUT ROW's height at rest in `category`: one empty line of the
    /// field, never less than its floor. What a host clears above a keyboard,
    /// where the row rides alone — the column stays at rest, under it.
    public static func restingInputRowHeight(for category: UIContentSizeCategory) -> CGFloat {
        if let cached = restingFieldHeights[category] { return cached }
        let probe = UITextView()
        probe.font = .preferredFont(
            forTextStyle: .body,
            compatibleWith: UITraitCollection(preferredContentSizeCategory: category)
        )
        probe.textContainerInset = fieldInsets(for: probe.font)
        let fitting = probe.sizeThatFits(CGSize(width: 320, height: CGFloat.greatestFiniteMagnitude)).height
        let field = max(ceil(fitting), Metrics.controlSize)
        restingFieldHeights[category] = field
        return field
    }

    /// How far the input row has risen with the keyboard, 0…1: its LIFT over
    /// the distance it takes to clear the column (`clearance`, from the row's
    /// resting bottom to the column's top). The field's width follows it —
    /// rest width at 0, the column's width taken at 1 — so the row widens
    /// exactly as it leaves the bubbles beside it behind, whatever the
    /// keyboard's height, and an interactive dismissal walks it back. Pure,
    /// for tests.
    static func riseProgress(lift: CGFloat, clearance: CGFloat) -> CGFloat {
        guard lift > 0 else { return 0 }
        guard clearance > 0 else { return 1 }
        return min(1, lift / clearance)
    }

    /// The SLOT'S ROOM at the row's end at `progress` — what the own bubble
    /// (and the field after it) stands short of: the column's width and the
    /// gap before it at rest (0), nothing at 1. Pure, for tests. With no slot
    /// (#1790), the own bubble reaches the bar's trailing margin.
    @MainActor static func fieldTrailingInset(progress: CGFloat, keepsSlot: Bool = true) -> CGFloat {
        guard keepsSlot else { return 0 }
        let rest = SnapActionColumn.bubbleSize + Spacing.sm
        return rest * (1 - min(max(progress, 0), 1))
    }

    private static var restingFieldHeights: [UIContentSizeCategory: CGFloat] = [:]

    /// The text's insets in the field: `sm` at its start, none at its end —
    /// the emote button's slot is its margin there — and above and below
    /// whatever centres ONE line in the field's resting height (#683) — with
    /// `sm` the line sat high in the bubble-tall field, under a placeholder
    /// centred on it. Never less than `sm`, so a large text size still grows
    /// the field as before.
    ///
    /// The line is MEASURED, not read off the font: a text view lays one line
    /// out a little taller than `lineHeight`, and a field centred on the
    /// font's figure came out two points taller than the bubbles.
    @MainActor static func fieldInsets(for font: UIFont?) -> UIEdgeInsets {
        let font = font ?? .appFont(forTextStyle: .body)
        let line: CGFloat
        if let cached = measuredLines[font.pointSize] {
            line = cached
        } else {
            let probe = UITextView()
            probe.font = font
            probe.isScrollEnabled = false
            probe.textContainerInset = .zero
            line = probe.sizeThatFits(CGSize(width: 320, height: CGFloat.greatestFiniteMagnitude)).height
            measuredLines[font.pointSize] = line
        }
        let vertical = max(Spacing.sm, floor((Metrics.controlSize - line) / 2 * 2) / 2)
        return UIEdgeInsets(top: vertical, left: Spacing.sm, bottom: vertical, right: 0)
    }

    private static var measuredLines: [CGFloat: CGFloat] = [:]

    enum Metrics {
        /// About five lines, then the field scrolls inside (#2913).
        static let maxLines: CGFloat = 5
        /// The field's resting line, the avatar's side and the field's
        /// trailing cap: the column's bubble (#680) — the avatar, the field
        /// and the rail slot are ONE row, the comment band's height, so the
        /// row reads as the media layout's sound bubble's line.
        @MainActor static var controlSize: CGFloat { SnapActionColumn.bubbleSize }
        /// The emote button's slot inside the field (#3160): the field's
        /// trailing cap, a line-high square — more than UIKit's 44 pt target.
        @MainActor static var emoteSlotWidth: CGFloat { controlSize }
        /// The face sits INSET in its glass bubble, a ring of glass around it
        /// — the sound bubble's cover, at the cover's size, so the row's two
        /// ends read as one family of controls (the owner, 2026-10-08, #692):
        /// the one bubble face size (`AvatarImageView.bubbleDiameter`).
        @MainActor static var avatarDiameter: CGFloat { AvatarImageView.bubbleDiameter }
    }

    /// The viewer's face, leading the bar where comments are written — the
    /// composer's answer to the question every comment row already answers.
    /// Same contract as those rows: the monogram is the RENDERED identity, drawn immediately; the
    /// picture layers over it and never replaces it, so there is no empty
    /// disc and no third loading state.
    /// The app's avatar (#943) does exactly that.
    let avatarView = AvatarView(diameter: Metrics.avatarDiameter, size: .avatar)
    /// THE LEADING BUBBLE (`CommentsInputBar+LeadingBubble`): the glass the
    /// avatar sits in — or the "+", or a take's bin — and the button that owns
    /// the avatar's touches. The bubble matches the input row's other glass
    /// controls — the composer reads as one row of glass controls with a face at its head — and the
    /// button carries the profile switcher menu.
    ///
    /// Effect deferred to window attach, like every other glass surface
    /// here: materializing one in `init` contacts the render server and
    /// stalls headless CI simulators.
    let leadingBubble = UIVisualEffectView(effect: nil)
    let avatarButton = UIButton(type: .system)
    /// "+" in a conversation (#3160): the menu of what the host can attach.
    let attachButton = UIButton(configuration: .plain())
    /// A voice take's delete, in the leading bubble while a take is locked
    /// or paused (#2102; the owner, 2026-11-06, Telegram's bin on the left).
    let voiceDeleteButton: UIButton = {
        var configuration = UIButton.Configuration.plain()
        configuration.image = AppSymbol.trash.image()
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
        configuration.baseForegroundColor = .label
        let button = UIButton(configuration: configuration)
        button.accessibilityLabel = "Delete recording"
        button.isHidden = true
        return button
    }()
    private var onVoiceDelete: (() -> Void)?
    /// How the leading bubble's content and the field's change.
    private let leadingMorph = ContentMorphBar()
    private let fieldMorph = ContentMorphBar()

    // Effect set on window attach: materializing one in init contacts the
    // render server and stalls headless CI simulators (see ci memory).
    let field = UIVisualEffectView(effect: nil)
    /// Plays its emotes in place while composing (#699); read and written
    /// through `plainText`, the emoji and `:code:`s that are sent.
    let textView = EmoteTextView()
    /// At the text's start in every state (#2913): the host's words.
    let placeholderLabel = UILabel()
    /// The field in the bar's capsule, before the keys (#3170).
    let docking = FieldDocking()
    /// The placeholder's words, as last resolved.
    var placeholderWords = "Add a comment…"
    /// The emote panel and the inline `:query` strip for this field; the
    /// emote button opens it.
    lazy var emotes = EmoteKeyboard(textView: textView)
    private let boostButton = UIButton(configuration: .glass())
    /// The boost's slot, on a post that does not exist yet: who will see it.
    /// See `visibilityMenu`.
    private let visibilityButton = UIButton(configuration: .glass())
    /// The slot: ONE glass button wearing the host's action (`railFace`) —
    /// repost, pin, or hidden on a draft. It is the column's lower bubble and
    /// the station the stake stands on, so it is laid out even while hidden.
    private let railButton = UIButton(configuration: .glass())
    /// The SOUND face's cover, over the slot's glass rather than as its
    /// image: a record that turns while the song plays (#692) — and the mute
    /// badge beside it, which does not.
    /// The sound face's record in its own glass (#1150), the column bubble's
    /// component: while it shows, the rail button's glass steps aside.
    private let railRecord = SoundRecordGlass()
    private var railCoverView: UIImageView { railRecord.cover }
    /// The rail's sound cover on the media slot (#1772), the bubble's.
    private lazy var railCoverSlot: CoverSlot = {
        let slot = CoverSlot(view: railRecord.cover, size: SnapSoundFace.coverBucket)
        slot.bone?.fill = Surface.skeletonOnDark
        return slot
    }()
    /// The rail button's glass, put back when the face leaves the sound.
    private var railGlassConfiguration: UIButton.Configuration?
    /// A guest's whole input row: one glass button over the avatar's and the
    /// field's span, in their place — a guest has no one to post as and
    /// nothing to type until they sign up (`applyGuestFace`). Built only for
    /// a guest, so a member's bar holds exactly what it always did.
    private var signUpButton: UIButton?
    /// Whether the keyboard is up, driven by the keyboardWillShow/Hide
    /// notifications (the engaged bar is the screen's only text input, so
    /// the global signal is unambiguous). It gates the page-swipe drive, the
    /// hosts' pull-to-close and the idle-dismiss seam — never a face. Internal
    /// setter for tests: all of them are unit-tested without a real keyboard.
    public private(set) var isKeyboardOpen = false
    /// Removes the keyboard observers on release — a nonisolated deinit
    /// cannot touch main-actor state, so the tokens live in a bag whose
    /// own deinit does the unregistering (the VC-side pattern).
    private let keyboardObservers = NotificationTokens()
    private var fieldHeight: NSLayoutConstraint!
    /// The field on ONE line whatever the draft, its last line and the
    /// caret in view, the rest scrolling inside — while a host's accessory
    /// row unfolds over a long draft (`QuickComposer`, #2913).
    public var holdsOneLine = false {
        didSet { if holdsOneLine != oldValue { applyHoldsOneLine() } }
    }
    /// The stake's claim on the bar's top — off while `showsStake` is false.
    private var stakeStationConstraints: [NSLayoutConstraint] = []
    /// Where the input row RESTS: the bar's bottom, the field's height. The
    /// bar's height is measured from it, never from the field itself, so a
    /// field lifted by the keyboard leaves the bar — and the column — exactly
    /// where they were.
    private let restingInputRow = UILayoutGuide()
    /// The field's edge inside the column's width: `fieldTrailingInset`, set
    /// from the rise on every layout pass.
    private var fieldTrailing: NSLayoutConstraint!
    /// The field's bottom held `Spacing.sm` over the keyboard's top — the
    /// host's guide (`riseWithKeyboard(of:)`), active while `tracksKeyboard`.
    private var keyboardCeiling: NSLayoutConstraint?

    /// The column's glyphs: the like anchor's size, so the crossfade between
    /// the two layouts reads as ONE bubble.
    static let glyphConfiguration = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)

    /// The emote button's faces: the emote's outline (#3034), or the keyboard
    /// while the panel is up.
    static let emoteSymbol = AppSymbol.emote.name(role: .control)
    static let keyboardSymbol = AppSymbol.keyboardKeys.rawValue
    /// The row's glyphs — "+", the emotes, the microphone — at ONE POINT SIZE,
    /// the same at every text size, as a bar's. A step up, as the row's
    /// buttons draw theirs (a glass button scales its symbols to the large
    /// scale) (the owner, 2026-11-07); 20 pt since 2026-11-08 (the owner:
    /// larger).
    static let rowGlyphConfiguration = UIImage.SymbolConfiguration(pointSize: rowGlyphPointSize, weight: .medium, scale: .large)
    static let rowGlyphPointSize: CGFloat = 20
    /// The send's colour, on every host: the brand's (#1124), NAMED rather
    /// than inherited. It was `.tintColor`, which resolves against the
    /// button's ancestors — and came out grey in a conversation while the
    /// post's was coloured (asked 2026-10-02: one colour for every composer).
    static let sendTint: UIColor = Palette.tint
    /// The emote button's quiet ink, inside the field.
    static let restingTint: UIColor = .secondaryLabel
    /// The bubbles' ink: "+" and the microphone (#3160).
    static let bubbleTint: UIColor = .label

    /// The emote ↔ keyboard swap, both ways: the old glyph shrinks away and
    /// the new one grows into its place, at 2.5× the system's speed — about
    /// 0.13 s end to end, filmed at 60 fps (asked 2026-10-02: at the default
    /// speed, about 0.3 s, it trailed). `.offUp` was filmed too and
    /// rejected: the old glyph vanished at once but the new one took 4–7
    /// frames to show, an EMPTY bubble blinking between the two faces.
    static let fieldActionTransition = UISymbolContentTransition(
        .replace.downUp, options: .speed(fieldActionTransitionSpeed)
    )
    static let fieldActionTransitionSpeed: Double = 2.5

    public override init(frame: CGRect) {
        super.init(frame: frame)

        textView.font = .appFont(forTextStyle: .body)
        textView.adjustsFontForContentSizeCategory = true
        textView.backgroundColor = .clear
        textView.isScrollEnabled = false
        textView.textContainerInset = Self.fieldInsets(for: textView.font)
        textView.delegate = self
        // The field's trailing end holds the emote button (#3160); the text
        // stops short of it, and it holds the last line's station as the
        // field grows (bottom-anchored, like the round controls around it).
        installEmoteButton()
        // The row's buttons hold one size at every text size, as a bar's do;
        // the large content viewer is the accessibility answer (a long press
        // at the accessibility sizes shows the glyph big).
        for button in [emoteButton, attachButton] {
            button.maximumContentSizeCategory = .large
            button.showsLargeContentViewer = true
            button.scalesLargeContentImage = true
        }
        addInteraction(UILargeContentViewerInteraction())
        installPlaceholder()

        // The native bubble-glass token (the chat bar's exact contract):
        // the corner configuration drives the glass shape itself, so the
        // caps stay circular at one line, hold that radius as the field
        // grows, and keep the effect's own crisp boundary refraction.
        field.clipsToBounds = true
        field.cornerConfiguration = .capsule(maximumRadius: Metrics.controlSize / 2)

        // The boost (stake) control, the column's upper bubble: a tap
        // spends the default denomination. Its long press opens nothing
        // since #3076 (the like-points leave it, for now): no stake menu.
        boostButton.configuration?.image = LikesSymbol.glyphImage(Self.glyphConfiguration)
        boostButton.configuration?.cornerStyle = .capsule
        boostButton.accessibilityLabel = "Boost post"
        boostButton.addAction(
            UIAction { [weak self] _ in self?.onBoost?(.likes(WalletStore.Policy.defaultStakeAmount)) },
            for: .primaryActionTriggered
        )

        visibilityButton.configuration?.image = AppSymbol.globe.image(role: .control, Self.glyphConfiguration)
        visibilityButton.configuration?.cornerStyle = .capsule
        visibilityButton.accessibilityLabel = "Post visibility"
        visibilityButton.showsMenuAsPrimaryAction = true
        visibilityButton.isHidden = true


        railButton.configuration?.cornerStyle = .capsule
        railButton.configuration?.symbolContentTransition = UISymbolContentTransition(.replace)
        railButton.addAction(UIAction { [weak self] _ in self?.onRailAction?() }, for: .primaryActionTriggered)
        railButton.isHidden = true
        // A hold on the SOUND face opens the sound sheet (#680); a recognised
        // hold cancels the button's touch, so it never also counts as the tap.
        let railHold = UILongPressGestureRecognizer(target: self, action: #selector(railHeld(_:)))
        railHold.minimumPressDuration = 0.4
        railButton.addGestureRecognizer(railHold)
        installRailCover()

        // The keyboard axis: the page-swipe gate, the idle-dismiss seam and
        // the ceiling through transforms (`refreshKeyboardCeiling`).
        keyboardObservers.replace(with: [
            NotificationCenter.default.addObserver(
                forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main
            ) { [weak self] note in
                let frame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
                let scope = KeyboardNotificationScope.window(of: note)
                MainActor.assumeIsolated {
                    guard let self, self.hearsKeyboard(aimedAt: scope) else { return }
                    self.setKeyboardTop(endFrame: frame)
                    self.setKeyboardOpen(true)
                }
            },
            NotificationCenter.default.addObserver(
                forName: UIResponder.keyboardWillChangeFrameNotification, object: nil, queue: .main
            ) { [weak self] note in
                let frame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
                let scope = KeyboardNotificationScope.window(of: note)
                MainActor.assumeIsolated {
                    guard let self, self.hearsKeyboard(aimedAt: scope) else { return }
                    self.setKeyboardTop(endFrame: frame)
                }
            },
            NotificationCenter.default.addObserver(
                forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main
            ) { [weak self] note in
                let scope = KeyboardNotificationScope.window(of: note)
                MainActor.assumeIsolated {
                    guard let self, self.hearsKeyboard(aimedAt: scope) else { return }
                    self.setKeyboardTop(endFrame: nil)
                    self.setKeyboardOpen(false)
                }
            },
        ])

        // The avatar stack, outside in: glass bubble → face (monogram with
        // the picture layered over it) → a transparent button spanning the
        // whole bubble, which owns the touches and carries the menu.
        //
        // The button is LAST and full-bleed over the bubble, so the whole
        // bubble — the glass ring included — is the tap target and owns the
        // menu.
        leadingBubble.cornerConfiguration = .capsule(maximumRadius: Metrics.controlSize / 2)
        leadingBubble.clipsToBounds = false // its press swells past its bounds (#2913)
        avatarView.translatesAutoresizingMaskIntoConstraints = false
        leadingBubble.contentView.addSubview(avatarView)
        NSLayoutConstraint.activate([
            avatarView.centerXAnchor.constraint(equalTo: leadingBubble.contentView.centerXAnchor),
            avatarView.centerYAnchor.constraint(equalTo: leadingBubble.contentView.centerYAnchor),
        ])
        // Into the CONTENT VIEW, never the effect view itself — UIKit raises
        // on a direct subview. Added after the face, so it lies over it.
        avatarButton.pin(to: leadingBubble.contentView)
        avatarButton.accessibilityLabel = "Switch profile"
        // A tap opens the app's one switcher (#2034), anchored to the face.
        avatarButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.onProfileSwitch?(self.avatarButton)
        }, for: .primaryActionTriggered)
        // Nothing to open until a host wires a switcher; without this the
        // button would swallow taps.
        avatarButton.isEnabled = false
        voiceDeleteButton.pin(to: leadingBubble.contentView)
        // Under the face's button: the two never show together, and the face
        // stays the bubble's top view.
        leadingBubble.contentView.sendSubviewToBack(voiceDeleteButton)
        installAttachButton()
        voiceDeleteButton.addAction(UIAction { [weak self] _ in self?.onVoiceDelete?() }, for: .primaryActionTriggered)

        addSubview(leadingBubble)
        addSubview(field)
        addSubview(railButton)
        addLayoutGuide(ownBubbleSlot)
        installBubbleBar()
        installOwnBubbleGlass()
        ownBubbleSlotTrailing = ownBubbleSlot.trailingAnchor.constraint(
            equalTo: trailingAnchor, constant: -Self.fieldTrailingInset(progress: 0)
        )
        NSLayoutConstraint.activate([
            ownBubbleSlotTrailing,
            ownBubbleSlot.bottomAnchor.constraint(equalTo: field.bottomAnchor),
            ownBubbleSlot.widthAnchor.constraint(equalToConstant: Metrics.controlSize),
            ownBubbleSlot.heightAnchor.constraint(equalToConstant: Metrics.controlSize),
        ])
        rowActionTrailing = rowActionButton.trailingAnchor.constraint(equalTo: ownBubbleSlot.trailingAnchor)
        rowActionBottom = rowActionButton.bottomAnchor.constraint(equalTo: field.bottomAnchor)
        rowActionWidth = rowActionButton.widthAnchor.constraint(equalToConstant: Metrics.controlSize)
        rowActionHeight = rowActionButton.heightAnchor.constraint(equalToConstant: Metrics.controlSize)
        holdGlyph.translatesAutoresizingMaskIntoConstraints = false
        holdGlyph.isUserInteractionEnabled = false
        holdGlyph.contentMode = .center
        holdGlyph.tintColor = .white
        holdGlyph.isHidden = true
        addSubview(holdGlyph)
        NSLayoutConstraint.activate([
            holdGlyph.centerXAnchor.constraint(equalTo: rowActionButton.centerXAnchor),
            holdGlyph.centerYAnchor.constraint(equalTo: rowActionButton.centerYAnchor),
        ])
        addSubview(boostButton)
        addSubview(visibilityButton)
        // The like face's count, under its heart in the stake pill (#669).
        addLayoutGuide(restingInputRow)
        leadingBubble.translatesAutoresizingMaskIntoConstraints = false
        boostButton.translatesAutoresizingMaskIntoConstraints = false
        visibilityButton.translatesAutoresizingMaskIntoConstraints = false
        field.translatesAutoresizingMaskIntoConstraints = false
        railButton.translatesAutoresizingMaskIntoConstraints = false
        fieldHeight = field.heightAnchor.constraint(equalToConstant: Metrics.controlSize)
        stakeHeight = boostButton.heightAnchor.constraint(equalToConstant: Self.stakeSide(likeFace: usesLikeFace))
        // The INPUT row, leading to trailing: the viewer's AVATAR, then the
        // field, which owns all the flexible width and, at rest, ends `sm`
        // short of the trailing COLUMN (`fieldTrailing`, which the rise
        // widens). The row RESTS on the bar's bottom edge — the host rests
        // that edge on the toolbar — and the field grows upward from it; the
        // keyboard's ceiling (`riseWithKeyboard(of:)`) outranks the rest and
        // lifts the row clear of the bar.
        //
        // The column: the slot (the rail button) rests on the bar's bottom —
        // the field's line — on the media layout's sound bubble; the stake
        // pill stands one `gap` over it, on the like pill. Both are the comment
        // band's height (`SnapActionColumn.bubbleSize`) — read once, here,
        // like the band reads its own at init. The stake holds its station
        // over the slot: a growing field rises beside it, not under it. The
        // leading bubble opens the row — a comment says who is speaking before
        // it offers anything else — and rides with the field.
        let bubble = SnapActionColumn.bubbleSize
        fieldTrailing = field.trailingAnchor.constraint(
            equalTo: trailingAnchor, constant: -(Self.fieldTrailingInset(progress: 0) + Metrics.controlSize + Spacing.sm)
        )
        let fieldAtRest = field.bottomAnchor.constraint(equalTo: restingInputRow.bottomAnchor)
        fieldAtRest.priority = .defaultHigh
        fieldAfterBubble = field.leadingAnchor.constraint(equalTo: leadingBubble.trailingAnchor, constant: Spacing.sm)
        fieldAtLeading = field.leadingAnchor.constraint(equalTo: leadingAnchor)
        NSLayoutConstraint.activate([
            fieldHeight,
            restingInputRow.leadingAnchor.constraint(equalTo: field.leadingAnchor),
            restingInputRow.trailingAnchor.constraint(equalTo: trailingAnchor),
            restingInputRow.bottomAnchor.constraint(equalTo: bottomAnchor),
            restingInputRow.heightAnchor.constraint(equalTo: field.heightAnchor),
            restingInputRow.topAnchor.constraint(greaterThanOrEqualTo: topAnchor),
            leadingBubble.leadingAnchor.constraint(equalTo: leadingAnchor),
            leadingBubble.bottomAnchor.constraint(equalTo: field.bottomAnchor),
            leadingBubble.widthAnchor.constraint(equalToConstant: Metrics.controlSize),
            leadingBubble.heightAnchor.constraint(equalToConstant: Metrics.controlSize),
            fieldAfterBubble,
            fieldAtRest,
            fieldTrailing,
            rowActionTrailing,
            rowActionBottom,
            rowActionWidth,
            rowActionHeight,
            railButton.trailingAnchor.constraint(equalTo: trailingAnchor),
            railButton.bottomAnchor.constraint(equalTo: bottomAnchor),
            railButton.widthAnchor.constraint(equalToConstant: bubble),
            railButton.heightAnchor.constraint(equalToConstant: bubble),
            railButton.topAnchor.constraint(greaterThanOrEqualTo: topAnchor),
            boostButton.trailingAnchor.constraint(equalTo: trailingAnchor),
            boostButton.bottomAnchor.constraint(equalTo: railButton.topAnchor, constant: -SnapActionColumn.gap),
            boostButton.widthAnchor.constraint(equalToConstant: bubble),
            stakeHeight,
            // The boost's own station: the two never show at once.
            visibilityButton.centerXAnchor.constraint(equalTo: boostButton.centerXAnchor),
            visibilityButton.centerYAnchor.constraint(equalTo: boostButton.centerYAnchor),
            visibilityButton.widthAnchor.constraint(equalTo: boostButton.widthAnchor),
            visibilityButton.heightAnchor.constraint(equalTo: boostButton.heightAnchor),
        ])
        // The bar's TOP is the highest of what it holds AT REST: required
        // floors above, and hugs at DISTINCT priorities (equal ones would
        // leave the solver a choice it could make differently pass to pass) —
        // the stake's first (`stakeStationConstraints`), then the resting
        // input row's, then the slot's. The row's, not the field's: a field
        // the keyboard lifts must not drag the bar's top — or the column on
        // it — along.
        let rowHug = restingInputRow.topAnchor.constraint(equalTo: topAnchor)
        rowHug.priority = UILayoutPriority(250)
        let slotHug = railButton.topAnchor.constraint(equalTo: topAnchor)
        slotHug.priority = UILayoutPriority(249)
        NSLayoutConstraint.activate([rowHug, slotHug])
        let stakeHug = boostButton.topAnchor.constraint(equalTo: topAnchor)
        stakeHug.priority = UILayoutPriority(251)
        stakeStationConstraints = [
            boostButton.topAnchor.constraint(greaterThanOrEqualTo: topAnchor),
            stakeHug,
        ]
        NSLayoutConstraint.activate(stakeStationConstraints)
        // The `:query` and `@`/`#` strips RIDE THE INPUT ROW (#960): laid out
        // in the bar, from the avatar's leading edge to the field's trailing
        // one, a fixed 8pt above the field. They floated in the window, placed once
        // per query: the keyboard lifted the field away from them, and the
        // field widened under a strip that kept its width. On the bar's own
        // layout they move in the same pass as the field — the keyboard's
        // rise, an interactive dismissal frame by frame, the widening as the
        // column is cleared (`applyRise`), a line growing the field. Each
        // joins the bar the first time it shows, in front of the bar's other
        // subviews.
        emotes.embedSuggestions(
            in: self, leading: leadingBubble.leadingAnchor,
            trailing: field.trailingAnchor, bottom: field.topAnchor
        )
        // The disc is NEVER empty. Before an identity resolves the bar shows
        // the unknown-viewer placeholder, not a blank circle — the same
        // "monogram is the rendered state" rule the comment rows follow,
        // applied to the frame before anyone has told us who you are.
        avatarView.setMonogram(Self.monogram(nil))
        applyRailFace()
        // The contract the bar starts with is a post's comments, whose field
        // records a voice comment (#2309): its hold is there from the start —
        // `configuration`'s observer only runs on a change.
        if speaksFromField { field.addGestureRecognizer(fieldVoiceHold) }
        updateFieldAction()
        updateFieldHeight()

        // Vertical-intent pan for the swipe exit (the rail's begin rule:
        // vertical wins, horizontal/taps pass through untouched).
        swipeRecognizer = UIPanGestureRecognizer(target: self, action: #selector(handleSwipe(_:)))
        addGestureRecognizer(swipeRecognizer!)
    }

    private var swipeRecognizer: UIPanGestureRecognizer?

    /// Vertical-intent gate for the swipe-exit pan only; every other
    /// recognizer keeps UIKit's default answer.
    public override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        // A voice hold (#2183): over an empty field, nothing on its way. On the
        // field, at rest only — focused, it writes (2026-11-08) — on the
        // microphone, the keys up too (#3160).
        if gestureRecognizer === microphoneHold { return recordsNow }
        if gestureRecognizer === fieldVoiceHold {
            return recordsNow && (!textView.isFirstResponder || recordsReplyWhileWriting)
        }
        guard gestureRecognizer === swipeRecognizer,
              let pan = gestureRecognizer as? UIPanGestureRecognizer else {
            return super.gestureRecognizerShouldBegin(gestureRecognizer)
        }
        let velocity = pan.velocity(in: self)
        return abs(velocity.y) > abs(velocity.x)
    }

    /// The bar owns its input row and its column's bubbles — not the empty
    /// run to the column's left. That run is inside the bar's bounds only
    /// because the column is; the stream glides behind it, and a tap or a drag
    /// there belongs to the rows it shows.
    ///
    /// The input row is the bar's WHEREVER it is: risen with the keyboard it
    /// stands above the bar's own bounds, and its touches are still the bar's.
    ///
    /// So are the emote and completion strips riding over it (#960).
    public override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if emotes.suggestionsContain(point, in: self) { return true }
        if point.y >= field.frame.minY, point.y <= field.frame.maxY,
           point.x >= bounds.minX, point.x <= bounds.maxX {
            return true
        }
        guard super.point(inside: point, with: event) else { return false }
        // A reserved column is the page's, drawn above: not the bar's touch.
        guard hostsActionColumn else { return false }
        if !railButton.isHidden, railButton.frame.contains(point) { return true }
        guard showsStake else { return false }
        let station = visibilityMenu == nil ? boostButton : visibilityButton
        return station.frame.contains(point)
    }

    /// The stake's station on or off the column (`showsStake`): its claim on
    /// the bar's top, and both of its faces.
    private func applyStakeStation() {
        if showsStake {
            NSLayoutConstraint.activate(stakeStationConstraints)
        } else {
            NSLayoutConstraint.deactivate(stakeStationConstraints)
        }
        boostButton.isHidden = !showsStake || visibilityMenu != nil
        visibilityButton.isHidden = !showsStake || visibilityMenu == nil
        applyLikeBadge(animated: false)
        applyReservedColumn()
        setNeedsLayout()
    }

    // MARK: - The keyboard

    /// Hands the bar the keyboard its INPUT ROW rises with: the host's
    /// `keyboardLayoutGuide` — its root view's, measured from the screen's
    /// edge (`usesBottomSafeArea = false` on the engaged surfaces), so its top
    /// is the screen's bottom while no keyboard is up. The field's bottom is
    /// held `sm` over the guide's top (required) and rests on the bar's
    /// bottom otherwise; the BAR stays where the host put it, and so does the
    /// column on it.
    ///
    /// The guide's owner must be an ancestor of the bar.
    public func riseWithKeyboard(of guide: UILayoutGuide) {
        keyboardCeiling?.isActive = false
        let ceiling = field.bottomAnchor.constraint(lessThanOrEqualTo: guide.topAnchor, constant: -Spacing.sm)
        keyboardCeiling = ceiling
        ceiling.isActive = tracksKeyboard
        refreshKeyboardCeiling()
        setNeedsLayout()
    }

    /// How far the host has moved the bar down with the page (#1730: the
    /// side list's overlay offset), drawn as a transform.
    private(set) var overlayOffset: CGFloat = 0

    /// The keyboard's resting top in window space, from the will-show /
    /// will-change-frame notifications; nil while it is down.
    private var keyboardTopInWindow: CGFloat?

    public func setOverlayOffset(_ offset: CGFloat) {
        overlayOffset = offset
        transform = offset == 0 ? .identity : CGAffineTransform(translationX: 0, y: offset)
        refreshKeyboardCeiling()
        setNeedsLayout()
    }

    /// Re-solves the keyboard ceiling's constant for the bar's offset and
    /// its ancestors' transforms (the host calls `setOverlayOffset` at every
    /// step of the side list's pose).
    ///
    /// ⚠️ THE KEYBOARD GUIDE IGNORES TRANSFORMS — the bar's own AND the
    /// page's (measured on the SE, 2026-10-25, the owner's video): with the
    /// side list open the page is a card scaled ×0.82, yet the guide's top
    /// in the page's space read 407, the keyboard's top on SCREEN, as though
    /// nothing were scaled; the risen row was drawn 9 pt into the keyboard.
    /// Taking back only the bar's offset (42 pt) overshot to 17 pt too high.
    /// So the constant puts the field's DRAWN bottom `sm` over the keyboard's
    /// real top, through the transforms as they are drawn
    /// (`keyboardCeilingConstant`). With no offset it is `-sm`, the plain
    /// ceiling.
    private func refreshKeyboardCeiling() {
        guard let ceiling = keyboardCeiling else { return }
        var constant = -Spacing.sm - overlayOffset
        // Only while the host moves the bar (the side list's pose, whose
        // every step calls `setOverlayOffset`): elsewhere a transform is a
        // transition in flight, and a constant read off it would outlive it.
        if overlayOffset != 0, let keyboardTop = keyboardTopInWindow,
           let owner = (ceiling.secondItem as? UILayoutGuide)?.owningView {
            let origin = owner.convert(CGPoint.zero, to: nil).y
            let scale = owner.convert(CGPoint(x: 0, y: 1), to: nil).y - origin
            constant = Self.keyboardCeilingConstant(
                keyboardTop: keyboardTop, ownerDrawnOrigin: origin, ownerScale: scale,
                ownerLaidOutOrigin: Self.laidOutMinY(of: owner), barOffset: overlayOffset
            )
        }
        guard abs(ceiling.constant - constant) > 0.01 else { return }
        ceiling.constant = constant
    }

    /// The ceiling's constant that draws the field's bottom `sm` over the
    /// keyboard's top (window space): the guide reads that top as if nothing
    /// were transformed — `keyboardTop - ownerLaidOutOrigin` in the owner's
    /// space — while the owner is drawn at `ownerDrawnOrigin + ownerScale ·
    /// y`, and the bar `barOffset` lower in it. Pure, for tests.
    static func keyboardCeilingConstant(
        keyboardTop: CGFloat, ownerDrawnOrigin: CGFloat, ownerScale: CGFloat,
        ownerLaidOutOrigin: CGFloat, barOffset: CGFloat
    ) -> CGFloat {
        guard ownerScale > 0.01 else { return -Spacing.sm - barOffset }
        let guideTop = keyboardTop - ownerLaidOutOrigin
        let drawnTarget = (keyboardTop - Spacing.sm - ownerDrawnOrigin) / ownerScale
        return drawnTarget - barOffset - guideTop
    }

    /// `view`'s top in its window's space as laid out — every ancestor's
    /// frame and scroll offset, no transform.
    static func laidOutMinY(of view: UIView) -> CGFloat {
        var y: CGFloat = 0
        var current = view
        while let parent = current.superview {
            y += current.center.y - current.bounds.height * current.layer.anchorPoint.y - parent.bounds.origin.y
            current = parent
        }
        return y + current.frame.minY
    }

    /// The keyboard's resting top from a notification's end frame (screen
    /// space). Internal for tests, which raise no keyboard.
    func setKeyboardTop(endFrame: CGRect?) {
        if let endFrame, let window {
            let top = window.convert(endFrame, from: window.screen.coordinateSpace).minY
            keyboardTopInWindow = top < window.bounds.maxY ? top : nil
        } else {
            keyboardTopInWindow = nil
        }
        refreshKeyboardCeiling()
    }

    func debugSetKeyboardTop(inWindow top: CGFloat?) {
        keyboardTopInWindow = top
        refreshKeyboardCeiling()
    }

    /// Whether the input row may rise with the keyboard at all.
    ///
    /// ⚠️ THE GUIDE IS ANCHORED TO THE SCREEN. With no keyboard up its top is
    /// the screen's bottom, and the ceiling is required — so a bar whose page
    /// is only partly on screen (a page scrolling in) would have its field
    /// pinned at the screen's edge instead of travelling with the page. The
    /// host grants it to the page a viewer can type on (see
    /// `PostDetailViewController.setComposerTracksKeyboard`).
    public var tracksKeyboard = true {
        didSet {
            guard tracksKeyboard != oldValue else { return }
            keyboardCeiling?.isActive = tracksKeyboard
            setNeedsLayout()
        }
    }

    /// How far the input row has risen clear of the column, 0…1 — see
    /// `riseProgress(lift:clearance:)`. Read off the last layout pass.
    private(set) var riseProgress: CGFloat = 0

    /// The top of what the bar shows, in its superview's coordinates: the
    /// bar's own top at rest, the risen field's while the keyboard holds the
    /// row above the bar. For a host clearing its stream above the composer.
    /// Lays the bar out first: the field is the bar's subview, laid out after
    /// a host's `viewDidLayoutSubviews` asks.
    public var occupiedMinY: CGFloat {
        layoutIfNeeded()
        return frame.minY + min(0, field.frame.minY)
    }

    /// Reads the input row's lift off the solved layout — the keyboard's
    /// ceiling has already placed the field — and widens the row by it: the
    /// own bubble moves into the slot's room, the field after it.
    /// Returns whether the width moved, so the caller lays out again in the
    /// SAME pass: a keyboard animating in lays out once, inside its own
    /// animation, and the width has to land in that block to ride the
    /// keyboard's curve rather than snap after it.
    private func applyRise() -> Bool {
        let rest = restingInputRow.layoutFrame.maxY
        let lift = max(0, rest - field.frame.maxY)
        let columnTop = showsStake ? boostButton.frame.minY : railButton.frame.minY
        let progress = Self.riseProgress(lift: lift, clearance: rest - columnTop)
        #if DEBUG
        if Self.logsRise, abs(progress - riseProgress) > 0.0001 {
            FileHandle.standardError.write(Data(String(
                format: "[composer-rise] %.3f lift=%.1f progress=%.3f\n", CACurrentMediaTime(), lift, progress
            ).utf8))
        }
        #endif
        riseProgress = progress
        // The slot's room, as the rise leaves it: the own bubble stands
        // short of it, and the field short of the bubble.
        let slot = Self.fieldTrailingInset(progress: progress, keepsSlot: keepsRailSlot)
        let inset = slot + ownBubbleInset
        var moved = false
        if abs(ownBubbleSlotTrailing.constant + slot) > 0.01 {
            ownBubbleSlotTrailing.constant = -slot
            moved = true
        }
        if abs(fieldTrailing.constant + inset) > 0.01 {
            fieldTrailing.constant = -inset
            moved = true
        }
        return moved
    }

    /// The input row's top — the field's top edge, which rises as it grows
    /// and with the keyboard. For a host whose chrome belongs to the input
    /// row rather than to the whole bar (the footer band, whose ramp the
    /// stake bubble floats in, and which rides the keyboard with the row).
    public var inputRowTopAnchor: NSLayoutYAxisAnchor { field.topAnchor }

    /// The stake station's top — the heart, or the Text Post page's globe,
    /// floating over the input row's trailing end while the keyboard is
    /// down. For a host that stacks something above the row and must clear
    /// it too (a showcase's card, #2216). Valid while the station shows.
    public var stakeStationTopAnchor: NSLayoutYAxisAnchor { boostButton.topAnchor }

    /// The view whose top is `inputRowTopAnchor`: what a toast stands on over
    /// the composer (`Feedback`'s `above:`, #729).
    var inputRowView: UIView { field }

    /// Whether the field holds the keyboard. A row tap on the stream then
    /// retires it instead of doing the row's own work — see the hosts'
    /// reply taps.
    public var isEditingDraft: Bool { textView.isFirstResponder }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The nudge's damped, saturating displacement: near-1:1 for the first
    /// few points, asymptotic to ±40 — the bar feels physically attached
    /// to the finger without ever leaving its band. Pure, for tests.
    static func nudgeOffset(for translation: CGFloat) -> CGFloat {
        40 * CGFloat(tanh(Double(translation) / 80))
    }

    @objc private func handleSwipe(_ pan: UIPanGestureRecognizer) {
        // No drive on the pushed screen (no page-swipe), and NOT while the
        // keyboard is up — a downward drag there is a keyboard dismissal,
        // not a page change (the list's interactive dismiss handles that).
        guard onPageSwipe != nil, !isKeyboardOpen else { return }
        let dy = pan.translation(in: self).y
        let vy = pan.velocity(in: self).y
        switch pan.state {
        case .began:
            // The whole engaged layer (media card, comments, THIS bar — all
            // in the leaving cell) rides the pager's contentOffset from
            // here on; the bar no longer self-nudges (that would double the
            // motion).
            onPageSwipe?(.began, 0, 0)
        case .changed:
            onPageSwipe?(.changed, dy, vy)
        case .ended:
            #if DEBUG
            if LaunchArgument.gestureLog.isPassed() {
                print("GESTURELOG: bar page-swipe ended dy=\(dy) vy=\(vy)")
            }
            #endif
            onPageSwipe?(.ended, dy, vy)
        case .cancelled, .failed:
            onPageSwipe?(.ended, dy, vy) // release: the host settles back
        default:
            break
        }
    }

    #if DEBUG
    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if LaunchArgument.gestureLog.isPassed(), let touch = touches.first {
            print("GESTURELOG: bar touchesBegan at \(touch.location(in: self))")
        }
        super.touchesBegan(touches, with: event)
    }
    #endif

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        applyPlaceholder()
        applyGuestFace()
        #if DEBUG
        runEmoteKeyboardQAIfAsked()
        runComposerDraftQAIfAsked()
        runComposerKeyboardQAIfAsked()
        #endif
        applyFieldGlass()
    }

    public override func layoutSubviews() {
        // ⚠️ THE FIRST LAYOUT IS NEVER ANIMATED (the owner, 2026-11-08: the
        // emote button came in from the top-left corner). A conversation's
        // bar is laid out for the first time inside the push's animation, or
        // the keyboard's: every button and glyph then grew from a zero frame
        // at the corner. The first pass lays the whole bar out at once.
        guard hasLaidOutOnce || UIView.inheritedAnimationDuration == 0 else {
            UIView.performWithoutAnimation {
                layOutBar()
                for subview in subviews { subview.layoutIfNeeded() }
            }
            return
        }
        layOutBar()
    }

    private func layOutBar() {
        super.layoutSubviews()
        // The keyboard has placed the field by now; its width follows, in
        // this same pass (see `applyRise`).
        if applyRise() { super.layoutSubviews() }
        // The field is placed: its height for the draft lands in this same
        // pass too (see `updateFieldHeight`).
        if updateFieldHeight() { super.layoutSubviews() }
        applyOwnBubbleGlass()
        if bounds.width > 0 { hasLaidOutOnce = true }
    }

    func sendTapped() {
        let text = written.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSending else { return }
        textView.plainText = ""
        textViewDidChange(textView)
        #if DEBUG
        if Self.logsRise { debugLogKeyboardStep("sent \"\(text)\"") }
        #endif
        onSend?(text)
    }

    /// The field's current draft. Internal for tests (the trailing state
    /// machine is exercised without a real keyboard) and any future draft
    /// restoration; routes through the delegate path so the toggle and
    /// the field height stay honest.
    public var draftText: String {
        get { written }
        set {
            written = newValue
            textViewDidChange(textView)
        }
    }

    /// The prompt when nobody is being replied to, overriding the comment
    /// wording ("Comment as …") — a conversation's field says "Message…".
    public var defaultPlaceholder: String? {
        didSet { applyPlaceholder() }
    }

    /// The send arrow's spoken name. Nil is "Send comment"; the Text Post
    /// page's first send publishes the post, and says so.
    public var sendAccessibilityLabel: String? {
        didSet { updateFieldAction() }
    }

    /// The stake row's other face. A boost needs a post to land on; a post
    /// that does not exist yet has a different question for that station —
    /// who will see it. Non-nil swaps the heart for a globe that opens this
    /// menu; nil puts the heart back.
    public var visibilityMenu: UIMenu? {
        didSet {
            visibilityButton.menu = visibilityMenu
            applyStakeStation()
        }
    }

    /// Every change to the draft, typed or set — for a host that keeps it (the
    /// Text Post page's drafts, and its guard against a swipe throwing it away).
    public var onTextChange: ((String) -> Void)?

    #if DEBUG
    /// Types `text` and sends it, exactly as a tap on send would — for the
    /// simulator hooks, which cannot type into a field.
    public func debugSend(_ text: String) {
        draftText = text
        sendTapped()
    }
    #endif

    /// Puts `text` into the draft — at the caret while the field is being
    /// edited, at the end otherwise — without sending. The emote strip's tap.
    func insertIntoComposer(_ text: String) {
        if textView.isFirstResponder {
            textView.insertText(text)
        } else {
            textView.plainText += text
        }
        textViewDidChange(textView)
    }

    /// Whether the field holds something to send.
    var hasDraft: Bool {
        !textView.plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The keyboard seam behind the notification observers. Internal (not
    /// private) so what hangs on it is unit-testable without driving a real
    /// keyboard.
    func setKeyboardOpen(_ open: Bool) {
        guard open != isKeyboardOpen else { return }
        isKeyboardOpen = open
        // An idle dismissal (keyboard retired over an empty field) resets
        // any armed reply state — the host clears its target so a later
        // composition starts top-level, not silently bound to a thread.
        if !open, textView.plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            onIdleDismiss?()
        }
    }

    /// Fired when the keyboard retires over an EMPTY field — the reply
    /// state's natural exit (a draft in progress keeps its target).
    public var onIdleDismiss: (() -> Void)?

    /// Renders the viewer into the avatar: the monogram lands on
    /// this frame, the picture arrives behind it whenever the fetch
    /// resolves. A nil identity (nobody signed in, no profile) leaves the
    /// neutral placeholder disc — never someone else's face.
    public func setViewerIdentity(_ identity: ViewerIdentity?, imagePipeline: ImagePipeline?) {
        viewerIdentity = identity
        viewerImagePipeline = imagePipeline
        avatarView.setMonogram(Self.monogram(identity?.name))
        // The placeholder names the viewer, so a profile switch rewrites it
        // on the same beat as the face — one setter, both surfaces.
        viewerName = identity?.name
        applyPlaceholder()
        // The face over the initials; another viewer's late face lands
        // nowhere (the avatar's own rule).
        avatarView.setPicture(identity?.avatarURL, pipeline: imagePipeline)
    }

    /// What a tap on the avatar bubble opens: the profile switcher (#2034),
    /// handed the face to anchor to. Nil disables it — an account with
    /// nothing to switch to must not offer one, and a host that wires no
    /// switcher at all (the pushed comments screen) gets a plain, inert face.
    public func setProfileSwitch(_ open: ((UIView) -> Void)?) {
        onProfileSwitch = open
        avatarButton.isEnabled = open != nil
    }
    private var onProfileSwitch: ((UIView) -> Void)?

    /// The composer's initials, by the app's one rule (#811): first letters
    /// of the first two words. The placeholder for an unknown viewer is the
    /// same "?" a nameless comment author gets.
    public static func monogram(_ name: String?) -> String {
        MonogramAvatarView.monogram(name: name ?? "", handle: "")
    }

    /// The reply state's face: a non-nil name switches the placeholder to
    /// "Reply to NAME…"; nil restores the default prompt. Pure placeholder
    /// — the reply payload (the thread parent's id) is the HOST's state.
    public func setReplyPlaceholder(name: String?) {
        replyName = name
        applyPlaceholder()
        // A comment's reply may be a voice (`recordsReplyWhileWriting`).
        updateFieldAction()
    }

    /// The armed reply target's name, and the viewer's — the two inputs the
    /// placeholder is a function of.
    var replyName: String?
    var viewerName: String?
    /// The viewer as last set, for a bar that mirrors this one.
    var viewerIdentity: ViewerIdentity?
    var viewerImagePipeline: ImagePipeline?

    // MARK: - Guest

    /// The guest's button, built the first time a guest is seen: from the
    /// avatar's leading edge to the field's trailing one, on the field's
    /// resting row.
    private func makeSignUpButton() -> UIButton {
        let button = UIButton(configuration: .glass())
        button.configuration?.cornerStyle = .capsule
        var title = AttributedString("Sign up to comment")
        title.font = .appFont(forTextStyle: .headline)
        button.configuration?.attributedTitle = title
        button.configuration?.baseForegroundColor = .label
        button.accessibilityIdentifier = "comments.sign-up"
        button.addAction(UIAction { [weak self] _ in self?.signUpTapped() }, for: .primaryActionTriggered)
        button.translatesAutoresizingMaskIntoConstraints = false
        addSubview(button)
        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: leadingBubble.leadingAnchor),
            button.trailingAnchor.constraint(equalTo: field.trailingAnchor),
            button.bottomAnchor.constraint(equalTo: restingInputRow.bottomAnchor),
            button.heightAnchor.constraint(equalToConstant: Metrics.controlSize),
        ])
        return button
    }

    /// A guest sees the sign-up button where the avatar and the field stand;
    /// a member, the composer. Decided from the member gate, which is only
    /// reachable in a window — so this runs on the way in, and again once a
    /// guest has signed up from the button.
    private func applyGuestFace() {
        let isGuest = MemberGates.gate(from: self)?.isMember == false
        if isGuest, signUpButton == nil { signUpButton = makeSignUpButton() }
        signUpButton?.isHidden = !isGuest
        field.isHidden = isGuest
        applyLeadingBubble()
        // The own bubble is the input row's: it goes with the field.
        rowActionButton.isHidden = field.isHidden
        updateTrailingBubble(animated: false)
        setNeedsLayout()
    }

    /// The sheet titled for commenting; once signed up, the composer takes
    /// the button's place with the keyboard up — the comment they came for.
    private func signUpTapped() {
        guard let gate = MemberGates.gate(from: self), !gate.isMember else {
            applyGuestFace()
            return
        }
        Task { @MainActor [weak self] in
            guard await gate.requireMember(for: .comment), let self else { return }
            applyGuestFace()
            applyPlaceholder()
            textView.becomeFirstResponder()
        }
    }

    /// Raises the keyboard into the composer — the row-tap reply trigger.
    public func focusComposer() {
        textView.becomeFirstResponder()
    }

    /// The field after the leading bubble, or from the bar's leading edge in a
    /// row that has none (`applyLeadingBubble`).
    var fieldAfterBubble: NSLayoutConstraint!
    var fieldAtLeading: NSLayoutConstraint!

    /// Asked as the field is about to edit, for a member: false keeps the
    /// keyboard away — a host that edits in another bar instead (#2087's
    /// detached composer, `SnapCommentsDetachedComposer`).
    public var shouldBeginEditing: (() -> Bool)?

    /// Sends the draft, as a tap on send does.
    public func send() {
        sendTapped()
    }

    /// Wears `other`'s look — its contract, its viewer, its prompt (a
    /// reply's included), its column — for a bar that stands in for it
    /// (`SnapCommentsDetachedComposer`). Its microphone records once `other`'s
    /// recorder has come with it (`VoiceComposer.standIn`).
    public func mirrorLook(of other: CommentsInputBar) {
        configuration = other.configuration
        hostsActionColumn = other.hostsActionColumn
        showsStake = other.showsStake
        railFace = other.railFace
        usesLikeFace = other.usesLikeFace
        sendAccessibilityLabel = other.sendAccessibilityLabel
        defaultPlaceholder = other.defaultPlaceholder
        setViewerIdentity(other.viewerIdentity, imagePipeline: other.viewerImagePipeline)
        replyName = other.replyName
        applyPlaceholder()
    }

    #if DEBUG
    private var ranComposerDraftQA = false

    /// `-composer-draft <text>` (DEBUG): puts `<text>` in the draft ~2 s after
    /// the bar is SHOWN (on screen, every ancestor opaque — an engagement's
    /// bar waits offstage at alpha 0), then empties it ~6 s later: the
    /// own bubble's two faces (the send over a draft, the microphone over an
    /// empty field) and the rail's one, without a keyboard, which the simulator does
    /// not show. Prints `[composer-draft] <epoch s> <step>` with the faces at
    /// each step.
    private func runComposerDraftQAIfAsked() {
        let arguments = ProcessInfo.processInfo.arguments
        guard !ranComposerDraftQA, let text = LaunchArgument.composerDraft.value(in: arguments) else { return }
        ranComposerDraftQA = true
        let report: @MainActor (String) -> Void = { [weak self] step in
            guard let self else { return }
            let face = "rail=\(self.debugRailSymbol ?? "-") bubble=\(self.trailingFace)"
                + " label=\(self.bubbleBar.worn?.label ?? "-")"
            let frame = self.window.map { self.convert(self.bounds, to: $0) } ?? .zero
            // stderr: unbuffered, so a detached `--stderr=` sink is live.
            FileHandle.standardError.write(Data(
                "[composer-draft] \(Int(Date().timeIntervalSince1970)) \(step) draft=\"\(self.draftText)\" \(face) frame=\(frame)\n".utf8
            ))
        }
        QAWait.until("-composer-draft", timeout: 30, { [weak self] in self?.debugIsShown == true }) {
            report("shown")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                self?.draftText = text
                report("typed")
            }
            // `-composer-draft-keep`: the draft stays, to be looked at.
            guard !LaunchArgument.composerDraftKeep.isPassed(in: arguments) else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 8.0) { [weak self] in
                self?.draftText = ""
                report("cleared")
            }
        }
    }

    /// SHOWN means on screen: every ancestor visible and opaque (a panel is
    /// mounted on pages that are not the one showing), and the bar inside the
    /// window's bounds.
    private var debugIsShown: Bool {
        guard let window, bounds.height > 0 else { return false }
        let ancestorsShown = sequence(first: self as UIView, next: \.superview)
            .allSatisfy { !$0.isHidden && $0.alpha > 0.99 }
        return ancestorsShown && window.bounds.contains(convert(bounds, to: window))
    }

    private var ranComposerKeyboardQA = false
    /// Read once: `applyRise` runs on every layout pass.
    private static let logsRise = LaunchArgument.composerKeyboardQa.isPassed()

    /// One `[composer-kbd]` line: the rise, and the field's and the column's
    /// window frames. stderr: unbuffered, so a detached `--stderr=` sink is
    /// live.
    private func debugLogKeyboardStep(_ step: String) {
        guard let window else { return }
        func rect(_ view: UIView) -> String {
            let r = view.convert(view.bounds, to: window)
            return String(format: "(%.1f %.1f %.1f %.1f)", r.minX, r.minY, r.width, r.height)
        }
        let line = String(
            format: "[composer-kbd] %.3f %@ rise=%.3f field=%@ rail=%@ stake=%@ bar=%@ face=%@ rail.face=%@\n",
            CACurrentMediaTime(), step, riseProgress, rect(field), rect(railButton),
            rect(boostButton), rect(self), "\(trailingFace)", debugRailSymbol ?? "-"
        )
        FileHandle.standardError.write(Data(line.utf8))
    }

    /// `-composer-keyboard-qa` (DEBUG): focuses the field ~1.5 s after the bar
    /// is SHOWN, types a draft 3 s later, breaks it onto a second, third and
    /// fourth line one a second, takes them back one a second, and empties
    /// it 8 s after the first (time for a real tap on send, which logs
    /// `sent`), the keyboard up throughout, and leaves the keyboard up for a manual
    /// (interactive) dismissal. Logs `[composer-kbd]` at each step and on
    /// every keyboard notification, and `[composer-rise]` whenever a layout
    /// pass moves the rise — so a keyboard animating in or a finger dragging
    /// it down prints the walk, frame by frame.
    private func runComposerKeyboardQAIfAsked() {
        guard !ranComposerKeyboardQA, Self.logsRise else { return }
        ranComposerKeyboardQA = true
        let center = NotificationCenter.default
        for name in [UIResponder.keyboardWillShowNotification, UIResponder.keyboardDidShowNotification,
                     UIResponder.keyboardWillHideNotification, UIResponder.keyboardDidHideNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let end = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue ?? .zero
                let step = "\(note.name.rawValue.replacingOccurrences(of: "UIKeyboard", with: "")) end.minY=\(end.minY)"
                MainActor.assumeIsolated { self?.debugLogKeyboardStep(step) }
            }
        }
        QAWait.until("-composer-keyboard-qa", timeout: 30, { [weak self] in self?.debugIsShown == true }) { [weak self] in
            self?.debugLogKeyboardStep("shown")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                self?.focusComposer()
                self?.debugLogKeyboardStep("focused")
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.5) { [weak self] in
                self?.draftText = "Typed with the keyboard up"
                self?.debugLogKeyboardStep("typed")
            }
            // Line breaks, one a second, then taken back one a second: the
            // field's growth and shrink on camera (`grow` lines).
            let lines = ["Typed with the keyboard up", "a second line", "a third", "and a fourth"]
            for count in 2...lines.count {
                DispatchQueue.main.asyncAfter(deadline: .now() + 4.5 + Double(count - 1)) { [weak self] in
                    self?.insertIntoComposer("\n" + lines[count - 1])
                    self?.debugLogKeyboardStep("line \(count)")
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 11.5 - Double(count - 1)) { [weak self] in
                    self?.draftText = lines.prefix(count - 1).joined(separator: "\n")
                    self?.debugLogKeyboardStep("back to \(count - 1) line(s)")
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 12.5) { [weak self] in
                self?.draftText = ""
                self?.debugLogKeyboardStep("cleared")
            }
        }
    }

    private var ranEmoteKeyboardQA = false

    /// `-emote-keyboard-qa` (DEBUG): focuses the composer ~1 s after the bar
    /// reaches a window, then swaps keyboard → emote panel → keyboard →
    /// panel every 2.5 s, printing the bar's window y and the keyboard's
    /// frame at each settled stage (`[emote-kbd] …`). Taps cannot be
    /// scripted on the simulator, and "does the bar jump" is a question
    /// about two numbers; this prints them.
    private func runEmoteKeyboardQAIfAsked() {
        guard !ranEmoteKeyboardQA, LaunchArgument.emoteKeyboardQa.isPassed() else { return }
        ranEmoteKeyboardQA = true
        let report: @MainActor (String) -> Void = { [weak self] stage in
            guard let self, let window = self.window else { return }
            let bar = self.convert(self.bounds, to: window)
            let input = self.textView.inputView.map { String(describing: type(of: $0)) } ?? "system keyboard"
            print(String(format: "[emote-kbd] %.3f %@ input=%@ bar.minY=%.1f bar.maxY=%.1f panel.h=%.1f",
                         CACurrentMediaTime(), stage, input, bar.minY, bar.maxY,
                         self.textView.inputView?.bounds.height ?? -1))
        }
        NotificationCenter.default.addObserver(
            forName: UIResponder.keyboardDidChangeFrameNotification, object: nil, queue: .main
        ) { note in
            let end = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue ?? .zero
            MainActor.assumeIsolated {
                print(String(format: "[emote-kbd] %.3f keyboard end=(%.1f %.1f %.1f %.1f)",
                             CACurrentMediaTime(), end.minX, end.minY, end.width, end.height))
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.focusComposer()
        }
        for stage in 0..<5 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 + 2.5 * Double(stage + 1)) { [weak self] in
                report("stage\(stage)")
                if stage < 4 { self?.emotes.toggle() }
            }
        }
    }
    #endif

    // MARK: - Boost feedback

    /// The snap feed's LIKE face on the stake bubble (#668), off by default:
    /// a heart white at rest and red once the viewer has staked, the post's
    /// like count on its corner, and the viewer's stake in the long-press
    /// menu — the rail button's exact face, so switching between the media
    /// and comments layouts stays a crossfade between two identical bubbles.
    /// The snap feed's comments panel turns it on; elsewhere the bubble keeps
    /// its receipt face (the spend as a number).
    public var usesLikeFace = false {
        didSet {
            guard usesLikeFace != oldValue else { return }
            stakeHeight?.constant = Self.stakeSide(likeFace: usesLikeFace)
            applyBoostFace()
            applyLikeBadge(animated: false)
        }
    }

    /// The post's live like count, the viewer's stake already in it
    /// (`WalletStakeLikes`, #896) — the bar draws it as given, as the rail's
    /// chrome does. Nil when the author hides it (#397). Read only by the
    /// like face.
    public func setLikeCount(_ count: Int64?) {
        guard count != boostPostLikeCount else { return }
        boostPostLikeCount = count
        applyBoostFace()
        applyLikeBadge(animated: false)
    }


    /// The stake's height: the like PILL with the like face (#669), the
    /// square bubble with the receipt face.
    private var stakeHeight: NSLayoutConstraint!

    private static func stakeSide(likeFace: Bool) -> CGFloat {
        likeFace ? SnapActionColumn.likePillHeight : SnapActionColumn.bubbleSize
    }
    private var boostPostLikeCount: Int64?

    /// The like face's count is the pill's own title (#692): redrawn with it.
    private func applyLikeBadge(animated: Bool) {
        applyBoostFace()
    }

    #if DEBUG
    /// The count under the like face's heart — nil while it is not showing.
    public var debugLikeBadgeText: String? {
        usesLikeFace && !boostButton.isHidden ? boostButton.configuration?.title : nil
    }
    #endif

    /// The viewer's cumulative spend on the represented post. With the like
    /// face it only turns the heart red and moves the badge (`animated` for
    /// the viewer's own stake or undo); otherwise it flips the bubble between
    /// its glyph face (0, an invitation) and the number itself (a receipt),
    /// the rail's former contract. Owned by the host, which owns the post
    /// identity and the wallet.
    public func setBoostTotal(_ total: Int, animated: Bool = false) {
        guard total != boostSpentTotal else { return }
        boostSpentTotal = total
        applyBoostFace()
        applyLikeBadge(animated: animated)
    }

    private func applyBoostFace() {
        let total = boostSpentTotal
        if usesLikeFace {
            // An outline in the page's ink at rest — the text's colour, black
            // on the light panel, white over dimmed media — and the points'
            // red fill once staked (#680), over the count, one even gap apart
            // (#692: the count is the pill's own title).
            let count = boostPostLikeCount
            let shows = showsStake && visibilityMenu == nil
            if let base = boostButton.configuration {
                boostButton.configuration = SnapActionColumn.likeConfiguration(
                    base, staked: total > 0, count: shows ? count : nil, ink: .label
                )
            }
            SnapActionColumn.readLike(boostButton, count: boostPostLikeCount, staked: total, chargesLikes: chargesLikes)
            return
        }
        boostButton.accessibilityLabel = "Boost post"
        if total > 0 {
            var title = AttributedString(total.formattedCompact())
            // Fixed size (#482): the count replaces the glyph inside the
            // 36 pt circle, which holds one or the other at any text size.
            title.font = .monospacedDigitSystemFont(ofSize: 13, weight: .bold)
            title.foregroundColor = LikesSymbol.tint
            boostButton.configuration?.attributedTitle = title
            boostButton.configuration?.image = nil
            // `.glass()`'s default content insets leave a 38pt circle ~10pt
            // of text width, so "100" WRAPPED into a vertical digit stack
            // (measured in-sim). The number face zeroes them — the rail
            // anchor's recipe, whose circle never wrapped.
            boostButton.configuration?.contentInsets = .zero
        } else {
            boostButton.configuration?.attributedTitle = nil
            boostButton.configuration?.image = LikesSymbol.glyphImage(Self.glyphConfiguration)
        }
        boostButton.accessibilityValue = total > 0 ? "\(total) likes staked" : nil
    }

    /// The number face's current value, so `setBoostTotal` is cheap to call
    /// from every refresh path without re-rendering an unchanged button.
    private var boostSpentTotal = 0
    /// The wallet context the host pushes (`setBoostContext`): what the
    /// balance can still afford, and how much of this post's spend is
    /// session-undoable — the menu's contents. `Int.max` at rest, so an
    /// unwired host's menu offers every amount.
    private var boostBalance = Int.max
    private var boostUndoableAmount = 0
    /// Shots left in the viewer's ×100 cartridge pack — the menu's loaded face.
    private var boostStakeShots = 0
    /// A like costs a point (`StakeMenu.State.chargesLikes`, #3095): what VoiceOver says of it.
    var chargesLikes = true { didSet { if chargesLikes != oldValue { applyBoostFace() } } }

    /// The menu's state, pushed on configure and on every wallet change.
    ///
    /// ⚠️ IT NEVER DISABLES THE BUBBLE (#2554): an empty wallet or a full
    /// post leaves it live, as a card's like chip is. A tap the wallet
    /// refuses shakes it (`playBoostDenied`).
    public func setBoostContext(balance: Int, undoableAmount: Int, stakeShots: Int = 0) {
        boostBalance = balance
        boostUndoableAmount = undoableAmount
        boostStakeShots = stakeShots
    }

    /// The stake menu this bubble's long press raised until #3076, which
    /// took the entry away (the like-points leave the long press, for now).
    /// The builder stays, with its tests, for the parked likes review.
    ///
    /// `StakeMenu`'s — the rail's and every card's like chip's, one menu for
    /// one spend.
    func currentBoostMenuActions() -> [UIMenuElement] {
        StakeMenu.elements(
            for: StakeMenu.State(
                balance: boostBalance,
                stakedOnTarget: boostSpentTotal,
                undoable: boostUndoableAmount,
                perTargetCap: WalletStore.Policy.perTargetBoostCap,
                tapAmount: WalletStore.Policy.defaultStakeAmount,
                shotsLeft: boostStakeShots,
                shotAmount: WalletStore.Policy.StakePack.likesPerShot
            ),
            stake: { [weak self] amount in self?.onBoost?(.likes(amount)) },
            shoot: { [weak self] in self?.onBoost?(.shot) },
            undo: { [weak self] in self?.onBoostUndo?() },
            // The empty pack's row opens the Shop, found up the bar's
            // responder chain (`StakeShopOpening`).
            openShop: StakeShop.openAction(from: self),
            // The like face shows no spend, so the menu says it (#668).
            showsStake: usesLikeFace
        )
    }

    /// The boost bubble's receipts (#2529), on the page's ground (#2553): the
    /// bubble shows only where the bar hosts its column, on a plain page; over
    /// media the page's column plays its own. The bar does not clip.
    private lazy var boostReceipts = StakeReceipt(anchor: boostButton, host: self, style: .regular, ground: .page)
    public func playBoostConfirmation(amount: Int) { boostReceipts.spend(amount) }
    public func playBoostRefund(amount: Int) { boostReceipts.refund(amount) }
    public func playBoostDenied() { boostReceipts.refuse() }

    /// The row's faces as the field, its focus and the emote panel stand: the
    /// emote button's, the own bubble's and what VoiceOver offers.
    func updateFieldAction() {
        applyEmoteFace()
        updateTrailingBubble()
        applyRecordAction()
    }

    /// The rail button's face: the host's action, never anything the draft
    /// says. Hidden on a draft post (`.empty`), whose slot holds no bubble.
    private func applyRailFace() {
        let symbol: String?
        switch railFace {
        case .empty, .noSlot:
            symbol = nil
            railButton.accessibilityLabel = nil
        case .repost:
            symbol = PostActionSymbol.repost
            railButton.accessibilityLabel = "Repost"
        case .pin(let isPinned):
            // The owner's bookmark: a conversation's pin (#2459); the map's pins stay `pin`.
            symbol = AppSymbol.bookmark.name(role: .control, isOn: isPinned)
            railButton.accessibilityLabel = isPinned ? "Unpin conversation" : "Pin conversation"
        case .returnTo(let down):
            symbol = down ? "core.chevron.down" : "core.chevron.up"
            railButton.accessibilityLabel = down ? "Scroll to latest message" : "Back to top"
        case .share:
            symbol = Self.shareRailSymbol
            railButton.accessibilityLabel = "Share"
        case .sound(let face):
            // The cover as a disc, the bubble's size less the sound bubble's
            // inset, so the two read as one (#671). Not a symbol: no replace.
            railButton.isHidden = false
            if railGlassConfiguration == nil {
                railGlassConfiguration = railButton.configuration
                var clear = UIButton.Configuration.plain()
                clear.contentInsets = .zero
                clear.background.backgroundColor = .clear
                railButton.configuration = clear
            }
            if railRecord.isHidden || railFaceSymbol != Self.soundRailSymbol || railCoverSlot.image == nil {
                face.draw(into: railCoverSlot)
            }
            railRecord.isHidden = false
            railButton.accessibilityLabel = "Sound"
            railButton.alpha = face.isAvailable ? 1 : 0.45
            railFaceSymbol = Self.soundRailSymbol
            railButton.isEnabled = isRailFaceEnabled && face.isAvailable
            applyReservedColumn()
            return
        }
        railButton.alpha = 1
        railButton.isHidden = symbol == nil
        // Share answers to the toolbar's identifier, which the page no longer
        // shows (#1999); every other face, none.
        railButton.accessibilityIdentifier = railFace == .share ? SnapFooterToolbar.ID.share : nil
        railRecord.isHidden = true
        railRecord.setSpinning(false)
        if let glass = railGlassConfiguration {
            // Back to the button's own glass; its glyph is drawn afresh.
            railButton.configuration = glass
            railGlassConfiguration = nil
            railFaceSymbol = nil
        }
        if let symbol, railFaceSymbol != symbol {
            railButton.configuration = Self.railGlyph(symbol, of: railButton)
        }
        railFaceSymbol = symbol
        // The way back always answers, even on a draft with nothing to pin
        // (#1929); the hold is what a draft refuses.
        if case .returnTo = railFace {
            railButton.isEnabled = true
            applyReservedColumn()
            return
        }
        railButton.isEnabled = isRailFaceEnabled
        applyReservedColumn()
    }

    /// Redraws the rail face as it stands.
    func redrawRailFace() {
        railFaceSymbol = nil
        railCoverSlot.reset()
        applyRailFace()
    }

    /// Turns the sound face's cover like a record while the post plays aloud
    /// (#692) — the page's sound bubble's rule: play, pause and mute, and
    /// Reduce Motion, never the idle calm. Other faces never turn.
    public func setRailSpinning(_ spinning: Bool) {
        guard hostsActionColumn, case .sound(let face) = railFace, face.isAvailable else {
            railCoverView.layer.setRecordSpinning(false)
            return
        }
        railCoverView.layer.setRecordSpinning(spinning, reducesMotion: MotionPreference.reducesMotion)
    }

    private func installRailCover() {
        railRecord.isHidden = true
        railRecord.translatesAutoresizingMaskIntoConstraints = false
        railButton.addSubview(railRecord)
        NSLayoutConstraint.activate([
            railRecord.centerXAnchor.constraint(equalTo: railButton.centerXAnchor),
            railRecord.centerYAnchor.constraint(equalTo: railButton.centerYAnchor),
            railRecord.widthAnchor.constraint(equalTo: railButton.widthAnchor),
            railRecord.heightAnchor.constraint(equalTo: railButton.heightAnchor),
        ])
        // The button's highlight presses the record with its glass.
        railButton.configurationUpdateHandler = { [weak self] button in
            self?.railRecord.setPressed(button.isHighlighted && !(self?.railRecord.isHidden ?? true))
        }
    }

    /// The share face's glyph: the toolbar's Share (`SnapFooterToolbar`) —
    /// the one share glyph, the owner's send (#2416).
    public static let shareRailSymbol = PostActionSymbol.share

    /// What `debugRailSymbol` reads while the slot wears the sound's cover.
    static let soundRailSymbol = "sound.cover"

    /// The symbol the rail button wears, so an unchanged face is not
    /// re-applied (a re-applied image would replay the replace).
    private var railFaceSymbol: String?

    #if DEBUG
    /// The rail button, for the specs that read its face and tap it.
    var debugRailButton: UIButton { railButton }
    /// The sound face's cover and whether it is turning now (#692).
    var debugRailCover: SoundRecordGlass { railRecord }
    var debugRailIsSpinning: Bool { railRecord.isSpinning }
    /// The symbol the rail button wears.
    var debugRailSymbol: String? { railButton.isHidden ? nil : railFaceSymbol }
    /// The field, for the specs that measure it.
    var debugField: UIView { field }
    /// The leading bubble, in the bar's space.
    var debugLeadingFrame: CGRect { leadingBubble.frame }
    #endif

    /// Grows the field with its content up to `maxLines`, then hands the
    /// overflow to the text view's own scrolling.
    ///
    /// `animated` (a line typed, pasted, sent or deleted): the new height
    /// lands in ONE spring with the host's whole layout — the field, the bar
    /// (and the column standing on it), the footer band riding the input row,
    /// and the stream's clearance and offset — so nothing jumps a line ahead
    /// of the rest, growing or shrinking (asked 2026-10-02: a line break grew
    /// the field abruptly). A layout pass (`layoutSubviews`: a width change
    /// rewrapping the draft, the keyboard's rise) passes false: it already
    /// runs inside whatever animation moved the width.
    ///
    /// ⚠️ MEASURED AT THE FIELD'S WIDTH, not the text view's. The text view
    /// sits in the field's content view, which lays out AFTER the bar's own
    /// pass: on the bar's first pass the text view has no width yet (and a
    /// widening rise leaves it a pass behind). Measuring its bounds skipped
    /// that first pass, and nothing asked again — a draft set before the bar
    /// was laid out (a shared link's prefill) stayed one line tall until some
    /// unrelated layout came along (iOS 26 test host: for good). The text's
    /// width is the field's less the emote button's slot, known as soon as the
    /// field is placed. Returns whether the height moved without an
    /// animation, for `layoutSubviews` to apply it in the same pass.
    ///
    /// `holdsOneLine` (#2913): one line whatever the draft, the rest
    /// scrolling inside.
    @discardableResult
    func updateFieldHeight(animated: Bool = false) -> Bool {
        let textWidth = field.bounds.width - Metrics.emoteSlotWidth
        guard textWidth > 0 else { return false }
        // The text size may have moved the line's height.
        let centred = Self.fieldInsets(for: textView.font)
        if textView.textContainerInset != centred { textView.textContainerInset = centred }
        let insets = textView.textContainerInset
        let lineHeight = textView.font?.lineHeight ?? UIFont.appFont(forTextStyle: .body).lineHeight
        let maxHeight = ceil(lineHeight * Metrics.maxLines) + insets.top + insets.bottom
        let fitting = textView.sizeThatFits(
            CGSize(width: textWidth, height: .greatestFiniteMagnitude)
        ).height
        let ceiling = holdsOneLine ? Metrics.controlSize : maxHeight
        let target = docking.height ?? min(max(ceil(fitting), Metrics.controlSize), ceiling)

        let scrolls = fitting > ceiling
        if textView.isScrollEnabled != scrolls { textView.isScrollEnabled = scrolls }
        guard fieldHeight.constant != target else { return false }
        guard animated, window != nil, UIView.areAnimationsEnabled, let root = layoutRoot else {
            fieldHeight.constant = target
            return true
        }
        #if DEBUG
        if Self.logsRise {
            debugLogKeyboardStep(String(format: "grow %.1f->%.1f", fieldHeight.constant, target))
        }
        #endif
        UIView.animate(
            springDuration: Self.growthSpringDuration, bounce: 0, initialSpringVelocity: 0,
            delay: 0, options: [.allowUserInteraction]
        ) {
            self.fieldHeight.constant = target
            root.layoutIfNeeded()
        }
        return false
    }

    /// The line-growth spring: critically damped, as UIKit's own layout
    /// springs are, and about as long as the keyboard's curve — the 0.5 s
    /// default of `UIView.animate(springDuration:)` trails a typed line.
    static let growthSpringDuration: TimeInterval = 0.35

    /// The view whose layout the field's growth runs in: the host
    /// controller's root view — the nearest ancestor a view controller owns —
    /// so the host's `viewDidLayoutSubviews` (its stream's clearance and
    /// offset) runs inside the same animation. The bar's superview at worst.
    private var layoutRoot: UIView? {
        var candidate = superview
        while let view = candidate {
            if view.next is UIViewController { return view }
            candidate = view.superview
        }
        return superview
    }
}

/// The field's voice hold asks the bar whether it may begin (#2102).
extension CommentsInputBar: UIGestureRecognizerDelegate {
    /// Holding the emote button, in the field, is not holding the field.
    public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        gestureRecognizer !== fieldVoiceHold || touch.view?.isDescendant(of: emoteButton) != true
    }
}

extension CommentsInputBar: UITextViewDelegate {
    /// A guest cannot write: the field opens the sign-up sheet instead of the
    /// keyboard, and takes focus after they sign up — the comment they were
    /// about to write. Every entry into editing passes here (a tap, a reply
    /// row, the emote panel), so this one check covers them all.
    public func textViewShouldBeginEditing(_ textView: UITextView) -> Bool {
        guard let gate = MemberGates.gate(from: self), !gate.isMember else {
            return shouldBeginEditing?() ?? true
        }
        Task { @MainActor [weak self] in
            guard await gate.requireMember(for: .comment) else { return }
            self?.textView.becomeFirstResponder()
        }
        return false
    }

    /// Focused, the field writes: its voice action follows (2026-11-08).
    public func textViewDidBeginEditing(_ textView: UITextView) {
        updateFieldAction()
    }

    /// The emote panel goes with the keyboard: the emote button's glyph
    /// follows, once the panel has left (after this turn). The field speaks
    /// again.
    public func textViewDidEndEditing(_ textView: UITextView) {
        DispatchQueue.main.async { [weak self] in self?.updateFieldAction() }
    }

    /// The keys stay up under a take recorded from the microphone (#3160):
    /// they write nothing in the field it covers.
    public func textView(
        _ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String
    ) -> Bool {
        voiceOverlay == nil
    }

    public func textViewDidChange(_ textView: UITextView) {
        placeholderLabel.isHidden = textView.hasText
        updateFieldAction()
        updateFieldHeight(animated: true)
        onTextChange?(written)
    }
}
