import DesignSystem
import MediaCore
import MediaUI
import UIKit

/// A `UILabel` whose emotes animate — the one building block a text surface
/// adopts.
///
/// ## Adopting it
///
/// Swap the class. Plain `text` is marked on the way in (in the label's font,
/// colour and alignment); an `attributedText` should be built with
/// `EmoteText.attributedString` / `EmoteText.marked`. Everything else — font,
/// colour, lines, truncation, alignment, Dynamic Type — is the label's own.
///
/// ## What it does
///
/// Text with no emotes takes `UILabel`'s own path, untouched. Text with emotes
/// is drawn through `EmoteTextLayout`, which also says where each emote's glyph
/// landed. Over each visible glyph the label places an `AnimatedIconView` —
/// the map's sprite-sheet player.
///
/// ⚠️ **AN ANIMATED EMOTE HAS NO STATIC EQUIVALENT (#1504, the owner
/// 2026-10-21).** The label never draws the system glyph of an emote it
/// animates, not for a frame: the square shows the emote's own art (moving,
/// or one still frame under Reduce Motion), its skeleton while the art is on
/// its way (`EmoteSkeleton`, #987), a still skeleton when no art can be had,
/// the frame it was on while a flight is in the air (#922) — its art's poster
/// frame, or its skeleton, for a label that arrives with the flight (#2580) —
/// and a still while the label cannot be seen (`EmoteStandIns`: the poster
/// frame of art in memory, else a still skeleton), so the frame it comes into
/// view in is never a hole (2026-12-12). Only `animatesEmotes` off draws the
/// glyphs.
///
/// ## What it costs
///
/// - **Nothing off screen.** Not EFFECTIVELY visible (`EmoteVisibility`: in a
///   window, no hidden or transparent ancestor, inside every clipping
///   ancestor's bounds — read from the presentation while Core Animation
///   moves or fades something above it): no players, no slots, no bakes — and
///   a request still baking is cancelled. Only the stills, which ask nothing. Nothing tells a label its cell was
///   hidden or its page scrolled away, so `EmoteVisibilityMonitor` re-checks a
///   few times a second and the label gives back what it held.
/// - **Nothing per frame.** Playback is a `CAKeyframeAnimation` on the render
///   server; scrolling moves the label, which re-lays nothing out.
/// - **Bounded.** At most `EmoteEngine.maxAnimatedEmotes` animate at once,
///   app-wide; the rest hold their art's poster frame until a slot frees.
/// - **Reduce Motion** (and serious thermal pressure): no animation at all.
///   Every emote shows one still frame of its own art (#1504).
@MainActor
open class EmoteLabel: UILabel {
    /// The engine art comes from. The app's shared one unless a test says
    /// otherwise.
    /// The bucket this label's emotes last used — what a prefetch of the
    /// next text in the same place asks for (`EmotePrefetch`, #1504).
    private var lastEmotePixelSide: Int?

    /// The bucket an emote in this label is drawn at: the one its emotes last
    /// used, else the label's font's (an emoji's ink is about 1.2 em).
    public var emotePixelSide: Int {
        lastEmotePixelSide ?? Self.emotePixelSide(for: font, scale: traitCollection.displayScale)
    }

    /// The bucket an emote set in `font` is drawn at on a `scale` screen,
    /// before any label has laid one out: an emoji's ink is about 1.2 em. For
    /// a prefetch made before the label that will draw the text exists (a
    /// flight's caption at take-off, #2580). A scale of 0 (no screen yet)
    /// reads as 3.
    public static func emotePixelSide(for font: UIFont, scale: CGFloat) -> Int {
        EmoteEngine.pixelSide(forPoints: font.pointSize * 1.2, scale: scale > 0 ? scale : 3)
    }

    public var engine: EmoteEngine = .shared {
        didSet {
            standIns.removeAll()
            resetPlayers()
        }
    }

    /// Off switch for a surface that wants the static glyphs only — the one
    /// case the label draws them (#1504).
    public var animatesEmotes = true {
        didSet {
            guard animatesEmotes != oldValue else { return }
            standIns.removeAll()
            resetPlayers()
            updateCoveredMarks()
            updateVisibilityMonitoring()
        }
    }

    /// The marked emotes of the current text, in string order.
    private var marks: [(range: NSRange, id: String)] = []
    private let textLayout = EmoteTextLayout()
    /// Per mark index.
    private var players: [Int: EmotePlayer] = [:]
    /// The squares' stills while the label cannot be seen (`EmoteStandIns`).
    private let standIns = EmoteStandIns()
    /// Mark indices whose glyph is NOT drawn: every emote's, whatever its
    /// square holds (#1504), unless the label does not animate emotes.
    private var coveredMarks: Set<Int> = []
    /// The visibility the last layout or monitor tick saw — what a tick
    /// compares against, so it acts only on a CHANGE.
    private var lastSeenVisible = false

    override public init(frame: CGRect) {
        super.init(frame: frame)
        observeEnvironment()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        observeEnvironment()
    }

    // MARK: - Text

    /// `@handle`s and `#tag`s in plain `text` are marked and styled (#524).
    /// Nil, the default: they stay plain text.
    public var textEntityStyle: TextEntityStyle? {
        didSet {
            guard textEntityStyle != oldValue, let current = entitySource ?? super.text else { return }
            text = current
        }
    }

    /// A tap on a `@handle` or `#tag` opens it, through the
    /// `TextEntityOpening` up the responder chain (#524). Off by default:
    /// turning it on makes the label take touches, which it then hands on —
    /// a tap anywhere but on a token is refused, so it reaches the cell, the
    /// row or the page under the label as before.
    public var opensTextEntities = false {
        didSet {
            guard opensTextEntities != oldValue else { return }
            if opensTextEntities {
                addGestureRecognizer(entityTap)
                isUserInteractionEnabled = true
            } else {
                removeGestureRecognizer(entityTap)
            }
        }
    }

    private lazy var entityTap = UITapGestureRecognizer(target: self, action: #selector(entityTapped(_:)))

    override open func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard gesture === entityTap else { return super.gestureRecognizerShouldBegin(gesture) }
        guard let token = TextEntityLinks.token(at: gesture.location(in: self), in: self),
              let opener = TextEntityLinks.opener(from: self) else { return false }
        return opener.opensTextEntities(of: TextEntityLinks.kind(of: token))
    }

    @objc private func entityTapped(_ gesture: UITapGestureRecognizer) {
        guard let token = TextEntityLinks.token(at: gesture.location(in: self), in: self) else { return }
        TextEntityLinks.opener(from: self)?.openTextEntity(token, from: self)
    }

    /// The plain text behind attributed text this label built for its
    /// entities: rebuilt when the font or the colour changes, which `UILabel`
    /// would otherwise apply over the whole string, entities included.
    private var entitySource: String?

    /// Sets plain `text`, drawn in the label's current font, colour and
    /// alignment, with its emotes marked (`:code:`s replaced) and, with a
    /// `textEntityStyle`, its `@handle`s and `#tag`s styled.
    public func setEmoteText(_ text: String?) {
        guard let text else {
            attributedText = nil
            return
        }
        // Alignment only. A TRUNCATING paragraph mode would make every
        // paragraph a single line — the well-known attributed-`UILabel` trap;
        // the label's own `lineBreakMode` already governs its last line.
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = textAlignment
        let built = EmoteText.attributedString(text, attributes: [
            .font: font ?? UIFont.appFont(forTextStyle: .body),
            .foregroundColor: textColor ?? UIColor.label,
            .paragraphStyle: paragraph
        ], catalog: engine.catalog)
        guard let textEntityStyle else {
            attributedText = built
            return
        }
        let styled = NSMutableAttributedString(attributedString: built)
        styled.applyTextEntityStyle(textEntityStyle)
        attributedText = styled
        entitySource = text
    }

    override open var attributedText: NSAttributedString? {
        get { super.attributedText }
        set {
            entitySource = nil
            super.attributedText = newValue
            textDidChange()
        }
    }

    /// Plain text with emotes is marked on the way in, so swapping the class
    /// is the whole adoption for a label fed through `text`. Text without
    /// emotes stays on `UILabel`'s own path.
    override open var text: String? {
        get { super.text }
        set {
            if let newValue, EmoteParser.mayContainEmotes(newValue),
               !EmoteParser.matches(in: newValue, catalog: engine.catalog).isEmpty {
                setEmoteText(newValue)
                return
            }
            if let newValue, textEntityStyle != nil, TextEntityScanner.hasStyledRanges(in: newValue) {
                setEmoteText(newValue)
                return
            }
            entitySource = nil
            super.text = newValue
            textDidChange()
        }
    }

    /// `UILabel` re-applies a new font (Dynamic Type included) across its
    /// attributed text; the marks survive, the layout does not.
    override open var font: UIFont! {
        didSet {
            if let entitySource {
                setEmoteText(entitySource)
            }
            layoutDidChange()
        }
    }

    override open var textColor: UIColor! {
        didSet {
            if let entitySource {
                setEmoteText(entitySource)
            }
        }
    }

    override open var numberOfLines: Int {
        didSet { layoutDidChange() }
    }

    override open var lineBreakMode: NSLineBreakMode {
        didSet { layoutDidChange() }
    }

    override open var isHidden: Bool {
        didSet { if isHidden != oldValue { layoutDidChange() } }
    }

    /// Whether the current text holds emotes the label draws itself.
    public var hasEmotes: Bool { !marks.isEmpty && !adjustsFontSizeToFitWidth }

    private func textDidChange() {
        standIns.removeAll()
        resetPlayers()
        marks = EmoteText.marks(in: super.attributedText)
        if !marks.isEmpty { setNeedsLayout() }
        updateCoveredMarks()
        updateVisibilityMonitoring()
    }

    private func layoutDidChange() {
        guard !marks.isEmpty else { return }
        setNeedsLayout()
        setNeedsDisplay()
    }

    // MARK: - Layout and drawing

    /// The box the text is laid out in for `rect`: the label's own width and
    /// height, a hair taller so a rounding never drops the last line.
    private func configureLayout(for rect: CGRect, lines: Int) -> Bool {
        guard let text = super.attributedText, text.length > 0, rect.width > 0 else { return false }
        textLayout.configure(
            text: text,
            size: CGSize(width: rect.width, height: rect.height + 1),
            numberOfLines: lines,
            lineBreakMode: lastLineBreakMode
        )
        return true
    }

    /// How the last line ends when the text runs past it (#2197).
    ///
    /// ⚠️ **NOT `lineBreakMode` AS READ.** Once attributed text is set,
    /// `UILabel` reports its paragraph style's mode, and `setEmoteText` gives
    /// that paragraph the default word wrapping (a truncating one would make
    /// every paragraph a single line). Handed to the text container as is,
    /// the last line just stopped at a word, with no "…", where `UILabel`'s
    /// own drawing puts an ellipsis on a cut last line. So a wrapping mode
    /// ends its last line like `UILabel` does, with the tail truncated; an
    /// explicit clip, head or middle truncation is kept.
    var lastLineBreakMode: NSLineBreakMode {
        switch lineBreakMode {
        case .byWordWrapping, .byCharWrapping: .byTruncatingTail
        default: lineBreakMode
        }
    }

    /// Where the text container's origin sits in `rect`: vertically centred,
    /// like `UILabel`, on a device pixel.
    private func textOrigin(in rect: CGRect) -> CGPoint {
        let used = textLayout.usedSize
        let scale = max(traitCollection.displayScale, 1)
        let y = rect.minY + max(0, (rect.height - used.height) / 2)
        return CGPoint(x: rect.minX, y: (y * scale).rounded() / scale)
    }

    override open func textRect(forBounds bounds: CGRect, limitedToNumberOfLines numberOfLines: Int) -> CGRect {
        guard hasEmotes else { return super.textRect(forBounds: bounds, limitedToNumberOfLines: numberOfLines) }
        guard let text = super.attributedText, text.length > 0, bounds.width > 0 else {
            return super.textRect(forBounds: bounds, limitedToNumberOfLines: numberOfLines)
        }
        textLayout.configure(text: text, size: bounds.size, numberOfLines: numberOfLines, lineBreakMode: lastLineBreakMode)
        let used = textLayout.usedSize
        let scale = max(traitCollection.displayScale, 1)
        return CGRect(
            x: bounds.minX, y: bounds.minY,
            width: (used.width * scale).rounded(.up) / scale,
            height: (used.height * scale).rounded(.up) / scale
        )
    }

    override open func drawText(in rect: CGRect) {
        guard hasEmotes, configureLayout(for: rect, lines: numberOfLines) else {
            super.drawText(in: rect)
            return
        }
        let origin = textOrigin(in: rect)
        var cleared: [CGRect] = []
        if !coveredMarks.isEmpty {
            let placements = textLayout.placements(for: marks)
            for index in coveredMarks where index < placements.count {
                if let placement = placements[index] { cleared.append(placement.glyphBox) }
            }
        }
        textLayout.draw(at: origin, clearing: cleared, scale: traitCollection.displayScale)
    }

    /// The rect this label's `drawText(in:)` ends up drawing into, for a
    /// given bounds — `bounds` itself unless a subclass insets or moves its
    /// text (a padded pill). Emotes are placed in it, so a subclass that
    /// changes where it draws must say so here, or its emotes land beside
    /// their glyphs.
    open func emoteTextRect(forBounds bounds: CGRect) -> CGRect {
        bounds
    }

    override open func layoutSubviews() {
        super.layoutSubviews()
        placeEmotes()
    }

    override open func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            standIns.removeAll()
            resetPlayers()
        } else if !marks.isEmpty {
            setNeedsLayout()
            // ⚠️ JOINING A WINDOW IS A FIRST DISPLAY (#1504): asked again on
            // the next turn, when the hierarchy it joined has settled, rather
            // than on the monitor's next tick a quarter of a second later.
            recheckNextTurn()
        }
        updateVisibilityMonitoring()
    }

    // MARK: - Visibility

    /// Whether this label can be seen right now (`EmoteVisibility`).
    var isEffectivelyVisible: Bool { EmoteVisibility.isEffectivelyVisible(self) }

    private func updateVisibilityMonitoring() {
        if window != nil, !marks.isEmpty, animatesEmotes {
            EmoteVisibilityMonitor.shared.register(self)
        } else {
            EmoteVisibilityMonitor.shared.unregister(self)
        }
    }

    /// Called by `EmoteVisibilityMonitor`: gives everything back the moment
    /// the label stops being visible, and lays out again the moment it
    /// becomes visible. Acts only on a change, so a label at rest costs one
    /// hierarchy walk a tick and no layout.
    func reevaluateVisibility() {
        guard hasEmotes, animatesEmotes else { return }
        let visible = isEffectivelyVisible
        guard visible != lastSeenVisible else { return }
        lastSeenVisible = visible
        if visible {
            setNeedsLayout()
        } else {
            resetPlayers()
        }
    }

    /// Asks every label in a window, NOW, whether it can be seen — for a
    /// surface that just showed again a view it had hidden, in the same turn.
    ///
    /// ⚠️ **A HIDDEN ANCESTOR COMING BACK TELLS THE LABEL NOTHING.** A flight
    /// hides the cell it took off from (`setConcealed`, `isHidden`); the
    /// monitor sees it and the label gives its players back, as it must. At
    /// the landing the cell is shown again and the flight's card is removed
    /// in one transaction — but the label only learned it was visible on the
    /// monitor's next tick, up to a quarter of a second later, and drew its
    /// still system glyphs until then: the emotes froze on the last frame of
    /// every close (#922). Called right after un-hiding, the label lays out
    /// in that same transaction and, from a warm cache, is playing — on the
    /// shared clock, so on the frame the flight's card was showing — in the
    /// frame the card leaves.
    public static func recheckVisibility() {
        EmoteVisibilityMonitor.shared.recheckNow()
    }

    /// Whether a next-turn re-check is already queued.
    private var recheckQueued = false

    /// A label laid out in the same turn its flight or fade was added — a
    /// danmaku bubble spawning, a subtitle cue arriving — has no presentation
    /// to read yet, and the model alone may call it invisible. The render tree
    /// has one the next turn, so ask again then rather than waiting on the
    /// monitor's next tick.
    private func recheckNextTurn() {
        guard !recheckQueued else { return }
        recheckQueued = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.recheckQueued = false
            self.reevaluateVisibility()
        }
    }

    /// Places, starts, moves and removes the players for the current layout.
    private func placeEmotes() {
        let textBox = emoteTextRect(forBounds: bounds)
        let inFlight = hasEmotes && animatesEmotes && FlightActivity.isActive(for: self)
        // ⚠️ A LABEL ALREADY PLACED SITS A FLIGHT OUT (`FlightActivity`): what
        // is placed holds the frame it was on (#922) — never the glyph
        // (#1504) — is not moved, and plays on when the flight lands.
        if inFlight, !players.isEmpty {
            players.values.forEach { $0.view.pause() }
            updateCoveredMarks()
            return
        }
        // ⚠️ ONE THAT ARRIVES WITH THE FLIGHT PLACES ITS EMOTES (#2580): the
        // post page a hero brings in (the flight's replica of its caption, a
        // revealed thread) has no player yet, and its squares stayed empty
        // until the landing — a label that can be seen, drawing nothing, which
        // the charter forbids (#1504). It places them as on any first display,
        // only paused: the art on its poster frame (`present`), or its
        // skeleton while the art is on its way, and they play at the landing.
        let verdict: EmoteVisibility.Verdict = hasEmotes && animatesEmotes
            ? EmoteVisibility.verdict(for: self) : .invisible
        lastSeenVisible = verdict == .visible
        if verdict == .awaitingPresentation { recheckNextTurn() }
        // A label laid out in a window and judged unseen — under a fade, a
        // presentation not yet rendered — asks again next turn, rather than
        // waiting on the monitor's tick (#1504). Its squares hold stills.
        if verdict == .invisible, window != nil, hasEmotes, animatesEmotes { recheckNextTurn() }
        guard lastSeenVisible, configureLayout(for: textBox, lines: numberOfLines) else {
            resetPlayers()
            placeStandIns(in: textBox)
            return
        }
        // Seen: the players take the squares in this pass.
        standIns.removeAll()
        let origin = textOrigin(in: textBox)
        let placements = textLayout.placements(for: marks)
        let policy = EmoteMotion.policy
        let motion: EmoteEngine.Motion = policy == .still ? .still : .loop
        let scale = traitCollection.displayScale
        var live = Set<Int>()

        for (index, mark) in marks.enumerated() {
            guard let placement = placements[index], let emote = engine.catalog.emote(id: mark.id) else { continue }
            // Under `.still` an emoji is its own art on one frame, never the
            // system glyph (#1504).
            let square = placement.square.offsetBy(dx: origin.x, dy: origin.y)
            let side = EmoteEngine.pixelSide(forPoints: square.width, scale: scale)
            lastEmotePixelSide = side
            live.insert(index)
            let player: EmotePlayer
            if let existing = players[index], existing.matches(emote: emote, side: side, motion: motion) {
                player = existing
            } else {
                if let replaced = players[index] { release(replaced) }
                player = EmotePlayer(emote: emote, side: side, motion: motion)
                // The emotes' own policy, not the device's default: it is the
                // one a test can set, and the one every emote surface shares.
                player.view.playbackPolicy = policy
                players[index] = player
                // ⚠️ PLACED BEFORE IT IS SHOWN, OUTSIDE ANY ANIMATION: a
                // player added at .zero and framed in a layout pass that ran
                // inside an animation block (a flight poses its cards in one)
                // flew in from the label's corner.
                UIView.performWithoutAnimation {
                    player.view.frame = square
                    player.skeleton.frame = square
                    addSubview(player.view)
                }
                start(player, index: index)
            }
            player.view.frame = square
            player.skeleton.frame = square
            // Nothing plays through a flight: what was just placed holds.
            guard !inFlight else { continue }
            if player.awaitsSlot, let art = player.art {
                // Art that arrived while every playback slot was taken.
                present(art, in: player, index: index)
            } else if player.view.isPaused, !player.awaitsSlot, player.isShowing {
                // Held through a flight: plays on from that very frame.
                player.view.resume()
            }
        }
        for index in Array(players.keys) where !live.contains(index) {
            if let player = players.removeValue(forKey: index) { release(player) }
        }
        updateCoveredMarks()
    }

    /// ⚠️ AN UNSEEN LABEL'S SQUARES ARE NEVER EMPTY (the owner's device,
    /// 2026-12-12): a page swiped in showed its caption with holes where the
    /// emotes go until the monitor's tick. Each square holds a still — the
    /// art's poster frame from memory, else a still skeleton — and nothing is
    /// asked, played or held (`EmoteStandIns`).
    private func placeStandIns(in textBox: CGRect) {
        guard window != nil, hasEmotes, animatesEmotes, configureLayout(for: textBox, lines: numberOfLines) else {
            standIns.removeAll()
            return
        }
        let origin = textOrigin(in: textBox)
        let placements = textLayout.placements(for: marks)
        let scale = traitCollection.displayScale
        let places = marks.enumerated().compactMap { index, mark -> EmoteStandIns.Place? in
            guard let placement = placements[index], let emote = engine.catalog.emote(id: mark.id) else { return nil }
            let square = placement.square.offsetBy(dx: origin.x, dy: origin.y)
            let side = EmoteEngine.pixelSide(forPoints: square.width, scale: scale)
            return EmoteStandIns.Place(index: index, emote: emote, square: square, side: side)
        }
        let motion: EmoteEngine.Motion = EmoteMotion.policy == .still ? .still : .loop
        standIns.place(places, motion: motion, engine: engine, in: self)
    }

    private func start(_ player: EmotePlayer, index: Int) {
        if let art = engine.cachedArt(for: player.emote, pixelSide: player.side, motion: player.motion) {
            present(art, in: player, index: index)
            return
        }
        var answered = false
        // Urgent: a label only asks for what is on screen (#1504).
        let request = engine.requestArt(
            for: player.emote, pixelSide: player.side, motion: player.motion, urgent: true
        ) { [weak self, weak player] art in
            answered = true
            guard let self, let player, self.players[index] === player else { return }
            player.request = nil
            if let art {
                self.present(art, in: player, index: index)
            } else {
                // No art to be had: a still skeleton, while the emote stays
                // on screen — never the glyph (#1504).
                player.skeleton.showFailed(in: self, below: player.view, engine: self.engine)
            }
            self.updateCoveredMarks()
        }
        guard !answered else { return }
        player.request = request
        // The glyph goes (`updateCoveredMarks`) and the skeleton holds the
        // square from this pass, a read's art taking it straight (#987).
        player.skeleton.show(
            in: self, below: player.view,
            quietFor: engine.quietArrival(for: player.emote, pixelSide: player.side, motion: player.motion),
            engine: engine
        )
    }

    private func present(_ art: AnimatedIconArt, in player: EmotePlayer, index: Int) {
        player.art = art
        engine.noteShown(player.emote, pixelSide: player.side, motion: player.motion)
        let animates = player.motion == .loop && art.frameCount > 1
        if animates, !player.holdsSlot {
            guard engine.acquirePlaybackSlot(waiter: self) else {
                // No slot to play in: the art itself, held on its poster
                // frame — not the glyph — until one frees, as the composer
                // does (#731). A skeleton never gives way to the glyph.
                if !player.awaitsSlot {
                    player.view.setArt(art, phase: art.posterFrame(), paused: true)
                    player.view.isHidden = false
                    player.awaitsSlot = true
                    player.isShowing = true
                    player.skeleton.reveal(player.view)
                }
                return
            }
            player.holdsSlot = true
        }
        player.awaitsSlot = false
        if FlightActivity.isActive(for: self) {
            // Art placed or landing while a flight is in the air holds its
            // POSTER frame — never a blank first frame (`posterFrame`) — and
            // plays on from it at the landing, on the shared clock (#2580).
            player.view.setArt(art, phase: art.posterFrame(), paused: true)
        } else {
            player.view.setArt(art)
        }
        player.view.isHidden = false
        player.isShowing = true
        // Over a skeleton, the arrival every emote place plays (#1071).
        player.skeleton.reveal(player.view)
    }

    private func release(_ player: EmotePlayer) {
        player.request?.cancel()
        player.request = nil
        player.skeleton.hide()
        player.view.setArt(nil)
        player.view.removeFromSuperview()
        player.isShowing = false
        player.awaitsSlot = false
        if player.holdsSlot {
            player.holdsSlot = false
            engine.releasePlaybackSlot()
        }
    }

    private func resetPlayers() {
        // ⚠️ ON PLAYERS ONLY: every emote's glyph stays covered (#1504), so a
        // guard on the covered marks too re-laid an unseen label out on every
        // pass — a layout loop.
        guard !players.isEmpty else { return }
        let dropped = players.values
        players.removeAll()
        dropped.forEach(release)
        updateCoveredMarks()
        setNeedsLayout()
    }

    /// Redraws the text only when the set of covered glyphs changed — a label
    /// whose emotes are all already playing is not redrawn by a layout pass.
    /// Every emote's glyph is covered, whatever its square holds — art, a
    /// skeleton, a still one, nothing while unseen (#1504); only a label that
    /// does not animate emotes draws them.
    private func updateCoveredMarks() {
        let covered: Set<Int> = hasEmotes && animatesEmotes ? Set(marks.indices) : []
        guard covered != coveredMarks else { return }
        coveredMarks = covered
        setNeedsDisplay()
    }

    // MARK: - Environment

    private func observeEnvironment() {
        // A sheet's bucket is a function of the screen's scale.
        registerForTraitChanges([UITraitDisplayScale.self]) { (self: EmoteLabel, _) in
            self.layoutDidChange()
        }
        let center = NotificationCenter.default
        // Selector observers are dropped with the label: nothing to remove.
        // Not idle calm: an emote plays through it (#1072).
        for name in EmoteMotion.policyNotifications {
            center.addObserver(self, selector: #selector(motionPolicyChanged), name: name, object: nil)
        }
        center.addObserver(self, selector: #selector(willEnterForeground),
                           name: UIApplication.willEnterForegroundNotification, object: nil)
        center.addObserver(self, selector: #selector(flightActivityChanged(_:)),
                           name: FlightActivity.didChangeNotification, object: nil)
    }

    /// A flight took off — the emotes hold the frame they were on — or the
    /// last one landed, and they play on from it (`FlightActivity`).
    @objc private func flightActivityChanged(_ note: Notification) {
        guard hasEmotes, let window, note.object as? UIWindow === window else { return }
        if FlightActivity.isActive(for: self) {
            // Held on the frame they were on (#922), never the glyph (#1504).
            players.values.forEach { $0.view.pause() }
        } else {
            lastSeenVisible = false
            setNeedsLayout()
        }
    }

    /// The policy is read when a player starts, so a change restarts them all
    /// — a demotion to still as much as a promotion back.
    ///
    /// ⚠️ NONISOLATED: the power-state notification is posted off the main
    /// thread, and a main-actor selector would trap on the isolation check.
    @objc nonisolated private func motionPolicyChanged() {
        Task { @MainActor [weak self] in self?.resetPlayers() }
    }

    /// A trip to the background can strip layer animations.
    @objc nonisolated private func willEnterForeground() {
        Task { @MainActor [weak self] in
            self?.players.values.forEach { $0.view.reinstall() }
        }
    }

    // MARK: - Test seams

    /// How many emotes are placed (animating or waiting on art).
    var placedEmoteCount: Int { players.count }
    /// How many squares hold a still while the label is unseen, and how many
    /// of those are the art's poster frame (`EmoteStandIns`).
    var standInCount: Int { standIns.count }
    var standInArtCount: Int { standIns.artCount }
    /// Whether the text as last laid out ends its last line with an ellipsis.
    var drawsEllipsis: Bool {
        guard configureLayout(for: emoteTextRect(forBounds: bounds), lines: numberOfLines) else { return false }
        let visible = textLayout.manager.glyphRange(for: textLayout.container)
        guard visible.length > 0 else { return false }
        return textLayout.manager.truncatedGlyphRange(inLineFragmentForGlyphAt: NSMaxRange(visible) - 1).location != NSNotFound
    }
    /// How many are PLAYING art over their glyph.
    var showingEmoteCount: Int { players.values.filter { $0.isShowing && !$0.awaitsSlot }.count }
    /// How many hold their art's poster frame, waiting on a playback slot.
    var posterEmoteCount: Int { players.values.filter(\.awaitsSlot).count }
    /// How many show a skeleton, waiting on their art (#987).
    var skeletonCount: Int { players.values.filter(\.skeleton.isShowing).count }
    /// How many wait on their art, skeleton or not yet.
    var pendingEmoteCount: Int { players.values.filter { $0.request != nil }.count }
    /// The skeletons on show, in mark order.
    var skeletons: [EmoteSkeleton] {
        players.keys.sorted().compactMap { players[$0]?.skeleton }.filter(\.isShowing)
    }
    /// Every player's skeleton, on show or not, in mark order.
    var placeSkeletons: [EmoteSkeleton] { players.keys.sorted().compactMap { players[$0]?.skeleton } }
    /// The players' views — the art — in mark order.
    var artViews: [UIView] { players.keys.sorted().compactMap { players[$0]?.view } }
    /// The squares the players occupy, in the label's coordinates.
    var emoteFrames: [CGRect] { players.keys.sorted().compactMap { players[$0]?.view.frame } }
    var coveredMarkIndices: Set<Int> { coveredMarks }
}

extension EmoteLabel: EmotePlaybackWaiting {
    func emotePlaybackSlotFreed() {
        setNeedsLayout()
    }
}

/// One emote on one label: its player view, and the request feeding it.
@MainActor
final class EmotePlayer {
    let emote: Emote
    let side: Int
    let motion: EmoteEngine.Motion
    let view: AnimatedIconView
    var request: EmoteRequest?
    var art: AnimatedIconArt?
    /// Art on show: playing, or held on its poster frame (`awaitsSlot`).
    var isShowing = false
    /// The art is held on its poster frame until a playback slot frees.
    var awaitsSlot = false
    var holdsSlot = false
    /// What holds the square while the art is on its way (#987).
    let skeleton = EmoteSkeleton()

    init(emote: Emote, side: Int, motion: EmoteEngine.Motion) {
        self.emote = emote
        self.side = side
        self.motion = motion
        view = AnimatedIconView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.isHidden = true
        view.accessibilityElementsHidden = true
    }

    func matches(emote: Emote, side: Int, motion: EmoteEngine.Motion) -> Bool {
        self.emote.id == emote.id && self.side == side && self.motion == motion
    }
}
