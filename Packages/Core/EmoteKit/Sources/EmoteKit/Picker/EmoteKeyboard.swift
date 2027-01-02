import CoreModels
import DesignSystem
import UIKit

/// Gives a composer's `UITextView` emotes: a panel that swaps in for the
/// keyboard, and inline `:query` suggestions above the keyboard.
///
/// ## Adopting it
///
/// Keep an `EmoteKeyboard` for the text view, and put `toggleButton` in the
/// composer. Nothing else: an insertion is reported through the text view's
/// own delegate (`textViewDidChange`), exactly as typing is, so a composer's
/// placeholder, send button and height follow without new wiring.
///
/// ## What the person gets
///
/// - **The panel** (`EmotePickerView`): the smiley swaps the keyboard for it,
///   the keyboard glyph swaps back. It is exactly as tall as the system
///   keyboard it replaces (`EmoteKeyboardHeight`), so a composer riding the
///   keyboard does not move. Recent first, then the house emotes, then
///   Noto's sections; a section bar to jump; delete that takes a whole
///   `:code:` or a whole emoji at once. The panel leaves when editing ends, so
///   the next focus opens the keyboard.
/// - **Search** is typing: `:` and two letters in the composer shows matching
///   emotes on a strip just above the field (`EmoteSuggestionStrip`) —
///   floating in the window, or riding in the composer that embeds it
///   (`embedSuggestions(in:leading:trailing:bottom:)`) — house codes first;
///   a tap replaces the `:query` with the emote. The panel's magnifier
///   switches to the keyboard and types the `:` for you.
/// - Every pick lands in `EmoteRecents`.
/// - **`@` and `#` complete too** (#524): a person's handle or a tag, from
///   the `TextCompletionProviding` up the field's responder chain (the shell
///   holds the app's), on a strip in the same place; a tap replaces the
///   token being typed with the whole one and a space.
///
/// ## What the field shows
///
/// ⚠️ **ANIMATED IN AN `EmoteTextView`, STATIC IN A PLAIN `UITextView`
/// (#699).** A plain text view draws its own text and offers no hook to
/// leave a glyph undrawn under an animation, so it shows emoji as the
/// system's still glyphs and house emotes as their `:code:`. An
/// `EmoteTextView` holds each emote as one attachment that plays in place;
/// this keyboard then reads and writes its PLAIN text (`plainText`,
/// `replacePlain`), so what is sent is the same `:code:`s and emoji either
/// way.
@MainActor
public final class EmoteKeyboard: NSObject {
    public let toggleButton = UIButton(type: .system)

    private weak var textView: UITextView?
    private let engine: EmoteEngine
    private let recents: EmoteRecents
    private lazy var picker: EmotePickerView = {
        let picker = EmotePickerView(engine: engine, heights: heights)
        picker.onSelect = { [weak self] emote in self?.pick(emote) }
        picker.onBackspace = { [weak self] in self?.deleteBackward() }
        picker.onSearch = { [weak self] in self?.startSearch() }
        return picker
    }()
    // `nonisolated(unsafe)`: read once more, on the main thread, by `deinit`.
    nonisolated(unsafe) private let strip: EmoteSuggestionStrip
    private let suggestsInline: Bool
    /// Where the panel's height comes from: the system keyboard it replaces.
    private let heights: EmoteKeyboardHeight

    /// The view the suggestion strip floats above — the composer's field.
    /// The text view itself when nil.
    ///
    /// ⚠️ **AN OVERLAY, NOT AN `inputAccessoryView`.** An accessory grows the
    /// keyboard's frame, and every composer here follows the keyboard its own
    /// way (a layout guide in one, a show-time notification in another), so
    /// the strip covered the feed's composer outright. Floating in the window
    /// above the field touches no one's layout.
    ///
    /// Floating, the strip is placed once per query and stays put: a field
    /// that then rides the keyboard up, or widens, leaves it behind. A
    /// composer that moves does better to lay the strips out in itself
    /// (`embedSuggestions(in:leading:trailing:bottom:)`, #960).
    public weak var suggestionAnchor: UIView?
    /// The composer the strips ride in (`embedSuggestions(in:…)`), nil while
    /// they float in the window above `suggestionAnchor`.
    private weak var suggestionContainer: UIView?
    /// The `:query` strip's width while it rides a composer: its matches'
    /// (`fittingWidth`), below the composer's trailing edge, which wins.
    private var embeddedStripWidth: NSLayoutConstraint?
    /// Rides inside the text view and reports when it leaves its window.
    /// `nonisolated(unsafe)` for the same `deinit` as the strips.
    ///
    /// ⚠️ IN THE TEXT VIEW, NEVER IN THE ANCHOR. The comments composer's
    /// anchor is a `UIVisualEffectView`, which forbids subviews of its own.
    /// In every host the text view sits inside the anchor, so the text view
    /// leaving the window means the anchor has left too.
    nonisolated(unsafe) private let windowWatch: WindowExitWatch

    /// Whom the field's `@handle`s name, as far as this field was told.
    private var mentions = MentionDraft()

    /// Whether `@` and `#` complete. On by default.
    public var completesTextEntities = true
    /// Where completions come from. Nil, the default: the
    /// `TextCompletionSource` up the field's responder chain, asked each time
    /// — a composer needs no wiring, and one off-screen completes nothing.
    public var textCompleter: (any TextCompletionProviding)?
    nonisolated(unsafe) private let completionStrip: TextCompletionStrip
    private var completionTask: Task<Void, Never>?
    /// A beat after the last keystroke, not one round trip per letter.
    var completionDebounce: Duration = .milliseconds(150)

    /// Whether the panel stands in for the keyboard right now.
    public var isShowingPanel: Bool {
        textView?.inputView is EmotePickerView
    }

    /// - Parameter suggestsInline: false turns the `:query` strip off.
    public convenience init(
        textView: UITextView,
        engine: EmoteEngine = .shared,
        recents: EmoteRecents = .shared,
        suggestsInline: Bool = true
    ) {
        self.init(textView: textView, engine: engine, recents: recents,
                  suggestsInline: suggestsInline, heights: .shared)
    }

    init(
        textView: UITextView,
        engine: EmoteEngine,
        recents: EmoteRecents,
        suggestsInline: Bool,
        heights: EmoteKeyboardHeight
    ) {
        self.heights = heights
        self.textView = textView
        self.engine = engine
        self.recents = recents
        self.strip = EmoteSuggestionStrip(engine: engine)
        self.completionStrip = TextCompletionStrip()
        self.windowWatch = WindowExitWatch()
        self.suggestsInline = suggestsInline
        super.init()

        strip.onSelect = { [weak self] emote in self?.acceptSuggestion(emote) }
        completionStrip.onSelect = { [weak self] completion in self?.acceptCompletion(completion) }
        heights.track(self)
        windowWatch.onLeaveWindow = { [weak self] in self?.fieldLeftWindow() }
        textView.addSubview(windowWatch)

        toggleButton.accessibilityIdentifier = "emote-toggle"
        toggleButton.addAction(UIAction { [weak self] _ in self?.toggle() }, for: .primaryActionTriggered)
        updateToggle()

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(textDidChange(_:)),
                           name: UITextView.textDidChangeNotification, object: textView)
        center.addObserver(self, selector: #selector(textDidEndEditing(_:)),
                           name: UITextView.textDidEndEditingNotification, object: textView)
    }

    // MARK: - Panel

    /// Swaps between the panel and the keyboard, focusing the field if needed.
    public func toggle() {
        guard let textView else { return }
        if isShowingPanel {
            textView.inputView = nil
        } else {
            let picker = self.picker
            picker.reload(recents: recents.emotes(in: engine.catalog))
            // Exactly the keyboard's height, settled BEFORE the swap: the
            // system reads it once, as it slides the panel in.
            picker.matchKeyboardHeight(in: textView.window)
            textView.inputView = picker
        }
        if textView.isFirstResponder {
            textView.reloadInputViews()
        } else {
            textView.becomeFirstResponder()
        }
        updateToggle()
    }

    private func updateToggle() {
        let panel = isShowingPanel
        toggleButton.setImage(UIImage.symbol(named: (panel ? AppSymbol.keyboardKeys : .emote).name(role: .control), configuration: UIImage.SymbolConfiguration(weight: .medium)), for: .normal)
        toggleButton.accessibilityLabel = panel ? "Keyboard" : "Emotes"
    }

    /// ⚠️ THE STRIPS GO WITH THE KEYBOARD (#785). They float in the WINDOW,
    /// above everything, and left only when the field stopped editing — an
    /// owner released without its field resigning (a recycled cell, a closed
    /// composer) left a strip floating over whatever came next.
    deinit {
        guard Thread.isMainThread else { return }
        MainActor.assumeIsolated { [strip, completionStrip, windowWatch] in
            strip.removeFromSuperview()
            completionStrip.removeFromSuperview()
            windowWatch.onLeaveWindow = nil
            windowWatch.removeFromSuperview()
        }
    }

    /// ⚠️ AND WHEN THE FIELD LEAVES THE WINDOW (#785). A composer can be
    /// taken off screen while its field is still editing, its keyboard kept
    /// alive by an owner that stays: a cell moved out of the window, a bar
    /// removed from its screen. The strips stayed behind in the window,
    /// over whatever came next. They go at once: there is no field left for
    /// them to shrink back into.
    ///
    /// Strips riding a composer stay in it, hidden: they left with it.
    private func fieldLeftWindow() {
        stripGeneration += 1
        strip.layer.removeAllAnimations()
        strip.transform = .identity
        if suggestionContainer == nil { strip.removeFromSuperview() }
        strip.show([])
        hideCompletions()
    }

    @objc private func textDidEndEditing(_ note: Notification) {
        showSuggestions([])
        completionTask?.cancel()
        showCompletions([])
        guard let textView, isShowingPanel else { return }
        textView.inputView = nil
        updateToggle()
    }

    // MARK: - Editing

    /// Inserts `emote` at the caret (replacing any selection) and remembers it.
    public func pick(_ emote: Emote) {
        guard textView != nil else { return }
        replace(plainSelection, with: emote.insertionText)
        recents.record(emote)
    }

    /// One backspace: a whole `:code:` or one whole emoji, or the selection.
    public func deleteBackward() {
        guard textView != nil else { return }
        let selection = plainSelection
        if selection.length > 0 {
            replace(selection, with: "")
        } else if let range = EmoteComposing.deletionRange(
            in: plainText, caret: selection.location, catalog: engine.catalog
        ) {
            replace(range, with: "")
        }
    }

    private func startSearch() { openWord(with: ":") }

    /// Types the `@` that names someone: their handles are then offered.
    public func startMention() {
        textView?.becomeFirstResponder()
        openWord(with: "@")
    }

    /// Types `mark` where it opens a word, on the keyboard.
    private func openWord(with mark: String) {
        guard textView != nil else { return }
        if isShowingPanel { toggle() }
        let text = plainText as NSString
        let caret = min(plainSelection.location, text.length)
        let before = caret > 0 ? text.substring(with: text.rangeOfComposedCharacterSequence(at: caret - 1)) : ""
        replace(plainSelection, with: EmoteComposing.opensWord(after: before) ? mark : " " + mark)
    }

    private func acceptSuggestion(_ emote: Emote) {
        guard textView != nil,
              let query = EmoteComposing.inlineQuery(in: plainText, caret: plainSelection.location)
        else { return }
        replace(query.range, with: emote.insertionText)
        recents.record(emote)
    }

    // MARK: - The field's text

    /// The field, when it animates its emotes (#699): its storage holds one
    /// attachment per emote, so everything here reads and writes its PLAIN
    /// text — the emoji and `:code:`s — and maps ranges through it.
    private var emoteField: EmoteTextView? { textView as? EmoteTextView }

    /// The text as sent: the emoji and `:code:`s, whatever the field draws.
    private var plainText: String {
        emoteField?.plainText ?? textView?.text ?? ""
    }

    /// The selection, in `plainText`'s coordinates.
    private var plainSelection: NSRange {
        emoteField?.plainSelectedRange ?? textView?.selectedRange ?? NSRange(location: 0, length: 0)
    }

    /// Replaces `range` of the plain text as typing would: through the
    /// delegate's veto, with the typing attributes, the caret after the
    /// insertion, and the delegate told.
    private func replace(_ range: NSRange, with text: String) {
        guard let textView else { return }
        if let emoteField {
            guard emoteField.replacePlain(range, with: text) else { return }
            refreshSuggestions()
            textView.scrollRangeToVisible(textView.selectedRange)
            return
        }
        let length = ((textView.text ?? "") as NSString).length
        let range = NSRange(location: min(range.location, length),
                            length: min(range.length, length - min(range.location, length)))
        if textView.delegate?.textView?(textView, shouldChangeTextIn: range, replacementText: text) == false {
            return
        }
        textView.textStorage.replaceCharacters(
            in: range, with: NSAttributedString(string: text, attributes: textView.typingAttributes)
        )
        textView.selectedRange = NSRange(location: range.location + (text as NSString).length, length: 0)
        textView.delegate?.textViewDidChange?(textView)
        refreshSuggestions()
        textView.scrollRangeToVisible(textView.selectedRange)
    }

    // MARK: - Inline search

    @objc private func textDidChange(_ note: Notification) {
        refreshSuggestions()
    }

    private func refreshSuggestions() {
        guard let textView, textView.isFirstResponder || textView.window == nil else {
            showSuggestions([])
            hideCompletions()
            return
        }
        let text = plainText
        let caret = plainSelection.location
        // One token is typed at a time: an emote query wins, then a handle
        // or a tag.
        if suggestsInline, let query = EmoteComposing.inlineQuery(in: text, caret: caret) {
            hideCompletions()
            showSuggestions(EmoteComposing.suggestions(for: query.query, catalog: engine.catalog))
            return
        }
        showSuggestions([])
        refreshCompletions(in: text, caret: caret)
    }

    /// How long the strip's resize — and its tiles coming and going — takes.
    static var suggestionSpring: TimeInterval { MotionPace.duration(of: .element, .arriving, today: 0.38) }

    /// Bumped by every show and hide, so a hide's completion does not take
    /// away a strip shown again in the meantime.
    private var stripGeneration = 0

    /// Floats the strip just above the anchor, in the anchor's window, or
    /// takes it away (#720): it arrives growing out of the field, resizes
    /// with its matches — its width and its tiles in one spring — and
    /// leaves shrinking back.
    private func showSuggestions(_ emotes: [Emote]) {
        let isShowing = strip.superview != nil && !strip.isHidden && strip.alpha > 0
        let animates = !UIAccessibility.isReduceMotionEnabled
        stripGeneration += 1
        let generation = stripGeneration
        if let container = suggestionContainer {
            showEmbedded(emotes, in: container, isShowing: isShowing,
                         animates: animates && container.window != nil, generation: generation)
            return
        }
        guard !emotes.isEmpty, let anchor = suggestionAnchor ?? textView, let window = anchor.window else {
            // Off-window (no field on screen): the matches are kept, nothing floats.
            if !emotes.isEmpty {
                strip.removeFromSuperview()
                strip.show(emotes)
                return
            }
            guard isShowing, animates, strip.window != nil else {
                strip.removeFromSuperview()
                strip.show([])
                return
            }
            UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState, .curveEaseIn]) {
                self.strip.alpha = 0
                self.strip.transform = Self.stripCollapsed
            } completion: { _ in
                guard self.stripGeneration == generation else { return }
                self.strip.removeFromSuperview()
                self.strip.transform = .identity
                self.strip.show([])
            }
            return
        }
        let frame = suggestionFrame(count: emotes.count, anchor: anchor, in: window)
        if strip.superview !== window { window.addSubview(strip) }
        window.bringSubviewToFront(strip)
        guard isShowing, strip.window != nil else {
            strip.layer.removeAllAnimations()
            strip.transform = .identity
            strip.frame = frame
            strip.show(emotes)
            strip.layoutIfNeeded()
            guard animates else {
                strip.alpha = 1
                return
            }
            strip.alpha = 0
            strip.transform = Self.stripCollapsed
            UIView.animate(withDuration: Self.suggestionSpring, delay: 0, usingSpringWithDamping: 0.82,
                           initialSpringVelocity: 0, options: [.allowUserInteraction]) {
                self.strip.alpha = 1
                self.strip.transform = .identity
            }
            return
        }
        strip.layer.removeAllAnimations()
        strip.alpha = 1
        strip.transform = .identity
        guard animates else {
            strip.frame = frame
            strip.show(emotes)
            return
        }
        // ONE spring for the capsule and its tiles: the batch updates inside
        // the block take its timing, so a tile shrinks out exactly as the
        // capsule closes over it.
        UIView.animate(withDuration: Self.suggestionSpring, delay: 0, usingSpringWithDamping: 0.86,
                       initialSpringVelocity: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.strip.frame = frame
            self.strip.show(emotes, animated: true)
            self.strip.layoutIfNeeded()
        }
    }

    /// Where a strip leaves to and arrives from: a little smaller, toward
    /// the field.
    private static let stripCollapsed = CGAffineTransform(translationX: 0, y: 8).scaledBy(x: 0.92, y: 0.92)

    /// The gap between a strip and the field under it.
    static let stripGap: CGFloat = 8
    /// The widest a strip grows, wherever it is.
    static let stripMaxWidth: CGFloat = 520

    /// Lays the strips out INSIDE the composer (#960), on its own layout: from
    /// `leading`, never past `trailing`, their bottom `stripGap` above
    /// `bottom` — the field's edges. They then move and widen in whatever
    /// pass moves the field: a keyboard's rise, an interactive dismissal one
    /// frame at a time, the field widening as side items give way, a line
    /// growing it — on that pass's own curve, with nothing to keep in step.
    ///
    /// ⚠️ **THEY DRAW IN THE CONTAINER, SO THEY TAKE ITS TOUCHES.** A strip
    /// stands over the field, often outside the container's bounds: a
    /// container that narrows `point(inside:with:)` to its own controls has
    /// to let `suggestionsContain(_:in:)` through, or a tile cannot be hit.
    ///
    /// The strips stop floating in the window (`suggestionAnchor` is no
    /// longer read). Each goes into the container the first time it shows,
    /// not before: a composer nobody types `:` in holds no strip.
    public func embedSuggestions(
        in container: UIView,
        leading: NSLayoutXAxisAnchor,
        trailing: NSLayoutXAxisAnchor,
        bottom: NSLayoutYAxisAnchor
    ) {
        stripGeneration += 1
        for overlay in [strip, completionStrip] as [UIView] {
            overlay.layer.removeAllAnimations()
            overlay.transform = .identity
            overlay.alpha = 1
            overlay.removeFromSuperview()
        }
        strip.show([])
        completionStrip.show([])
        suggestionContainer = container
        embeddedEdges = EmbeddedEdges(leading: leading, trailing: trailing, bottom: bottom)
    }

    /// Where the strips ride in the composer: the field's edges.
    private struct EmbeddedEdges {
        let leading: NSLayoutXAxisAnchor
        let trailing: NSLayoutXAxisAnchor
        let bottom: NSLayoutYAxisAnchor
    }

    private var embeddedEdges: EmbeddedEdges?

    /// Puts `overlay` in `container` on the field's edges, once: from
    /// `leading`, never past `trailing`, `stripGap` above `bottom`. The emote
    /// strip is as wide as its matches (`embeddedStripWidth`), the completion
    /// strip as wide as it may be; each yields to `trailing`, and scrolls.
    private func seat(_ overlay: UIView, in container: UIView) {
        guard overlay.superview !== container, let edges = embeddedEdges else { return }
        overlay.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(overlay)
        let width = overlay.widthAnchor.constraint(equalToConstant: Self.stripMaxWidth)
        width.priority = .defaultHigh
        if overlay === strip { embeddedStripWidth = width }
        NSLayoutConstraint.activate([
            width,
            overlay.leadingAnchor.constraint(equalTo: edges.leading),
            overlay.trailingAnchor.constraint(lessThanOrEqualTo: edges.trailing),
            overlay.bottomAnchor.constraint(equalTo: edges.bottom, constant: -Self.stripGap),
            overlay.heightAnchor.constraint(equalToConstant: EmoteSuggestionStrip.height),
            overlay.widthAnchor.constraint(lessThanOrEqualToConstant: Self.stripMaxWidth),
        ])
    }

    /// Whether `point`, in `view`'s coordinates, lands on a strip showing in
    /// the composer (`embedSuggestions(in:…)`). For the container's
    /// `point(inside:with:)`.
    public func suggestionsContain(_ point: CGPoint, in view: UIView) -> Bool {
        guard suggestionContainer != nil else { return false }
        return [strip, completionStrip].contains { (overlay: UIView) in
            guard overlay.superview != nil, !overlay.isHidden, overlay.alpha > 0.01 else { return false }
            return overlay.bounds.contains(overlay.convert(point, from: view))
        }
    }

    /// `showSuggestions` for a strip riding the composer: the same arrival,
    /// resize and departure, but the frame is the composer's layout — only
    /// the width (its matches) is set here, the edges and the gap above the
    /// field are constraints.
    ///
    /// ⚠️ **THE STRIP IS NEVER TAKEN OUT.** Once seated, it stays in the
    /// composer with its constraints, hidden between queries, so the next
    /// arrival is already in place.
    private func showEmbedded(
        _ emotes: [Emote], in container: UIView, isShowing: Bool, animates: Bool, generation: Int
    ) {
        guard !emotes.isEmpty else {
            guard isShowing, animates else {
                strip.layer.removeAllAnimations()
                strip.transform = .identity
                strip.show([])
                return
            }
            UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState, .curveEaseIn]) {
                self.strip.alpha = 0
                self.strip.transform = Self.stripCollapsed
            } completion: { _ in
                guard self.stripGeneration == generation else { return }
                self.strip.transform = .identity
                self.strip.show([])
            }
            return
        }
        let width = EmoteSuggestionStrip.fittingWidth(count: emotes.count)
        seat(strip, in: container)
        container.bringSubviewToFront(strip)
        guard isShowing else {
            strip.layer.removeAllAnimations()
            strip.transform = .identity
            embeddedStripWidth?.constant = width
            strip.show(emotes)
            // Placed at once, where it arrives: a later pass inside someone
            // else's animation would slide it in from where it last stood.
            UIView.performWithoutAnimation {
                container.layoutIfNeeded()
                strip.layoutIfNeeded()
            }
            guard animates else {
                strip.alpha = 1
                return
            }
            strip.alpha = 0
            strip.transform = Self.stripCollapsed
            UIView.animate(withDuration: Self.suggestionSpring, delay: 0, usingSpringWithDamping: 0.82,
                           initialSpringVelocity: 0, options: [.allowUserInteraction]) {
                self.strip.alpha = 1
                self.strip.transform = .identity
            }
            return
        }
        // Only a departure in flight is cut short. The strip's other
        // animations may be the field's own move — a keyboard still rising —
        // which it has to finish with the field.
        if strip.alpha < 1 || strip.transform != .identity {
            strip.layer.removeAllAnimations()
            strip.alpha = 1
            strip.transform = .identity
        }
        guard animates else {
            embeddedStripWidth?.constant = width
            strip.show(emotes)
            container.setNeedsLayout()
            return
        }
        // ONE spring for the capsule and its tiles, as when floating.
        UIView.animate(withDuration: Self.suggestionSpring, delay: 0, usingSpringWithDamping: 0.86,
                       initialSpringVelocity: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.embeddedStripWidth?.constant = width
            self.strip.show(emotes, animated: true)
            container.layoutIfNeeded()
            self.strip.layoutIfNeeded()
        }
    }

    /// Just above the anchor, starting at its leading edge, as wide as
    /// `count` matches (capped to the window, then scrolling).
    private func suggestionFrame(count: Int, anchor: UIView, in window: UIWindow) -> CGRect {
        let field = anchor.convert(anchor.bounds, to: window)
        let inset = Self.stripGap
        let width = min(EmoteSuggestionStrip.fittingWidth(count: count), window.bounds.width - inset * 2,
                        Self.stripMaxWidth)
        let x = min(max(field.minX, inset), window.bounds.width - inset - width)
        return CGRect(
            x: x, y: field.minY - EmoteSuggestionStrip.height - inset,
            width: width, height: EmoteSuggestionStrip.height
        )
    }

    /// Puts `overlay` just above the anchor, in the anchor's window, or takes
    /// it away.
    private func place(_ overlay: UIView, showing: Bool) {
        // Riding the composer: its layout places it, `show` hides it.
        if let container = suggestionContainer {
            guard showing else { return }
            seat(overlay, in: container)
            container.bringSubviewToFront(overlay)
            return
        }
        guard showing, let anchor = suggestionAnchor ?? textView, let window = anchor.window else {
            overlay.removeFromSuperview()
            return
        }
        if overlay.superview !== window { window.addSubview(overlay) }
        let field = anchor.convert(anchor.bounds, to: window)
        let inset = Self.stripGap
        let width = min(window.bounds.width - inset * 2, Self.stripMaxWidth)
        overlay.frame = CGRect(
            x: (window.bounds.width - width) / 2,
            y: field.minY - EmoteSuggestionStrip.height - inset,
            width: width,
            height: EmoteSuggestionStrip.height
        )
        window.bringSubviewToFront(overlay)
    }

    // MARK: - @ and # completions

    /// The handle or tag being typed, asked for a beat after the last
    /// keystroke. What is on the strip stays while the next answer comes;
    /// an answer for a token no longer being typed is dropped.
    private func refreshCompletions(in text: String, caret: Int) {
        guard completesTextEntities, let textView,
              let token = TextEntityScanner.partialToken(in: text, caret: caret),
              let provider = textCompleter ?? TextCompletions.provider(from: textView)
        else {
            hideCompletions()
            return
        }
        completionTask?.cancel()
        let debounce = completionDebounce
        completionTask = Task { [weak self] in
            try? await Task.sleep(for: debounce)
            guard !Task.isCancelled else { return }
            let found = await provider.completions(for: token.kind, prefix: token.query)
            guard !Task.isCancelled, let self, self.typedToken() == token else { return }
            self.showCompletions(found)
        }
    }

    private func typedToken() -> PartialTextEntity? {
        guard textView != nil else { return nil }
        return TextEntityScanner.partialToken(in: plainText, caret: plainSelection.location)
    }

    private func hideCompletions() {
        completionTask?.cancel()
        completionTask = nil
        showCompletions([])
    }

    private func showCompletions(_ completions: [TextCompletion]) {
        completionStrip.show(completions)
        place(completionStrip, showing: !completions.isEmpty)
    }

    /// The token being typed becomes the whole one, and a space.
    private func acceptCompletion(_ completion: TextCompletion) {
        guard let token = typedToken() else { return }
        hideCompletions()
        // Before the text changes: whoever hears of the change asks for the
        // caption, link included.
        if completion.kind == .mention, let id = completion.profileID {
            mentions.pick(handle: completion.value, profileID: ProfileID(id))
        }
        replace(token.range, with: completion.token + " ")
    }

    // MARK: - The caption

    /// The field's words as a post's caption is sent and kept: the people
    /// picked from the suggestions are the server's mention links (#3134).
    public var caption: String { mentions.caption(for: plainText) }

    /// Shows `caption` in the field, its links as `@handle`s, and keeps whom
    /// they name. A field that already reads so is left alone, caret and all.
    public func show(caption: String) {
        let shown = MentionText.shown(caption)
        guard shown != plainText else { return mentions.adopt(caption) }
        mentions = MentionDraft(caption: caption)
        if let emoteField { emoteField.plainText = shown } else { textView?.text = shown }
    }

    // MARK: - Test seams

    var suggestionIDs: [String] { strip.suggestions.map(\.id) }
    var suggestionStrip: EmoteSuggestionStrip { strip }
    var panel: EmotePickerView { picker }
    func selectSuggestion(at index: Int) {
        guard index < strip.suggestions.count else { return }
        acceptSuggestion(strip.suggestions[index])
    }
    func search() { startSearch() }
    var completionTokens: [String] { completionStrip.completions.map(\.token) }
    var isShowingCompletions: Bool { completionStrip.superview != nil && !completionStrip.isHidden }
    /// The `@`/`#` strip itself, so a test can hold it past its keyboard (#785).
    var textCompletionStrip: TextCompletionStrip { completionStrip }
    func selectCompletion(at index: Int) {
        guard index < completionStrip.completions.count else { return }
        acceptCompletion(completionStrip.completions[index])
    }
}

/// An invisible, empty view that says when the view it sits in leaves its
/// window. UIKit tells a view, not its observers, so the watch sits inside.
private final class WindowExitWatch: UIView {
    var onLeaveWindow: (() -> Void)?

    init() {
        super.init(frame: .zero)
        isHidden = true
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window == nil else { return }
        onLeaveWindow?()
    }
}
