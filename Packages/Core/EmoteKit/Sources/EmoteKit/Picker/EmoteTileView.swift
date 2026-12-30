import MediaCore
import MediaUI
import UIKit

/// One emote in the panel, the strip, the suggestion row or the feed's
/// shortcut rail: its art — a skeleton while it is on its way
/// (`EmoteSkeleton`, #987), a still frame of its own art when animations are
/// off, a still skeleton if none comes. ⚠️ NEVER THE SYSTEM GLYPH (#1504,
/// the owner 2026-10-21: one contract for every animated emote).
///
/// ## What is dressed, and what it costs
///
/// A bake costs up to a few seconds of background drawing and about a
/// megabyte, once per install (the sheet is kept on disk). A tile asks for
/// its art when its owner says it `prefersAnimation`; otherwise it shows art
/// already resident, and its system glyph until then. The panel and the strip
/// ask for every tile they DISPLAY and take it back the moment a tile stops
/// being displayed (`clear()`), so what they hold is one screen of tiles; a
/// tile flicked past inside `EmoteEngine.bakeDelay` costs nothing.
///
/// ## Playing or still
///
/// A tile plays unless its owner says otherwise (`setPlaying`). A still tile
/// keeps its art and holds one frame (`AnimatedIconView.pause`): dressed
/// still, it shows the art's poster frame (`AnimatedIconArt.posterFrame`,
/// never a blank opening frame); stopped mid-loop, it holds the frame it is
/// on, and plays on from there when told to.
///
/// Only a PLAYING tile holds one of `EmoteEngine.maxPlayingTiles` slots: a
/// still tile is a posed layer with no animation on it, which costs the
/// render server nothing. A tile denied a slot stays still until its next
/// start. Under Reduce Motion (or Low Power Mode, Animate
/// Emojis off) every emote, an emoji included, shows a still frame of its
/// own art (`EmoteEngine.Motion.still`).
///
/// ## Nothing behind the emote
///
/// The tile and its cell paint no background: the art's own alpha is its
/// shape, on whatever hosts it (the panel's keyboard material, the strip's
/// glass). The press is the cell's (`EmoteTileCell.isHighlighted`). The one
/// exception is the skeleton, which fills the tile's square only while the
/// art is pending.
@MainActor
public final class EmoteTileView: UIView {
    /// The sheet side tiles ask for: the text bucket, so a sheet baked for a
    /// caption serves the picker too, and the reverse.
    static let pixelSide = 64

    let player = AnimatedIconView(frame: .zero)
    private var request: EmoteRequest?
    private var holdsSlot = false
    public private(set) var emote: Emote?
    private weak var engine: EmoteEngine?
    private var prefersAnimation = false
    /// The art's poster frame, for one that cuts its shape out of another or
    /// draws it several times (#3216, `EmoteCut`); nil until the art is there,
    /// worked out when first asked for.
    var still: CGImage? {
        if drawnStill == nil { drawnStill = dressed.flatMap { $0.art.picture(ofFrame: $0.poster) } }
        return drawnStill
    }
    private var drawnStill: CGImage?
    private var dressed: (art: AnimatedIconArt, poster: Int)?
    /// Told as the art comes.
    var onArt: (() -> Void)?
    /// What holds the square while the art is on its way (#987).
    let skeleton = EmoteSkeleton()

    /// Whether art is showing over the glyph.
    public private(set) var isShowingArt = false
    /// Whether the art on show has frames to play (a loop, motion allowed).
    private var artMoves = false
    /// Whether the owner wants the art moving. See "Playing or still".
    public private(set) var isPlaying = true
    /// Whether this tile's motion is content rather than decoration: the
    /// emote keyboard's (#926). It then follows `EmoteMotion.keyboardPolicy`
    /// — playing through idle calm, still under Low Power — instead of the
    /// app's decorative policy. Read at `configure`.
    var playsAsContent = false

    /// Poster frames by the art's own image (by identity, held weakly):
    /// worked out once per art, forgotten with it, and never answered for
    /// another art of the same emote.
    private static let posterFrames = NSMapTable<UIImage, NSNumber>(
        keyOptions: [.weakMemory, .objectPointerPersonality], valueOptions: .strongMemory
    )

    /// Whether the art on show is moving right now.
    public var isAnimating: Bool { isShowingArt && player.isAnimating && !player.isPaused }

    override public init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        // A tile its owner does not re-dress (the strip, the feed's rail)
        // follows the policy on its own; the keyboard's re-dress theirs
        // (`playsAsContent`). Dropped with the tile.
        for name in EmoteMotion.policyNotifications {
            NotificationCenter.default.addObserver(
                self, selector: #selector(policyNotified), name: name, object: nil
            )
        }
        player.isHidden = true
        addSubview(player)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override public func layoutSubviews() {
        super.layoutSubviews()
        let box = square
        player.frame = box
        skeleton.frame = box
    }

    /// The square the emote fills, in the tile's coordinates.
    private var square: CGRect {
        let side = min(bounds.width, bounds.height)
        return CGRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2, width: side, height: side)
    }

    /// Shows `emote`, dressing its art if the rules above allow — still, on
    /// its poster frame, unless `playing`.
    public func configure(_ emote: Emote, engine: EmoteEngine, prefersAnimation: Bool, playing: Bool = true) {
        reset()
        self.emote = emote
        self.engine = engine
        self.prefersAnimation = prefersAnimation
        isPlaying = playing
        accessibilityLabel = emote.name

        let policy = playsAsContent ? EmoteMotion.keyboardPolicy : EmoteMotion.policy
        dressedPolicy = policy
        // The player follows the same answer: through idle calm either way
        // (#1072), and the keyboard's own way under Low Power (#926).
        player.playbackPolicy = policy
        // ⚠️ STILL IS THE EMOTE'S OWN ART ON ONE FRAME (#1504), an emoji's
        // too — never its system glyph, as in a label.
        let motion: EmoteEngine.Motion = policy == .still ? .still : .loop
        if let art = engine.cachedArt(for: emote, pixelSide: Self.pixelSide, motion: motion) {
            present(art, motion: motion)
            return
        }
        // ⚠️ NO GLYPH BEHIND AN EMOTE ON ITS WAY (#731, #1504): the slot
        // holds a skeleton (#987) and the art bounces in over it
        // (`EmoteSkeleton.reveal`, #1071). A tile its owner does not want
        // moving (`prefersAnimation` off: the strip's tail) still gets its
        // art — the request simply waits `EmoteEngine.bakeDelay`, so a tile
        // flicked past costs nothing.
        var answered = false
        request = engine.requestArt(for: emote, pixelSide: Self.pixelSide, motion: motion) { [weak self] art in
            answered = true
            guard let self, self.emote?.id == emote.id else { return }
            self.request = nil
            if let art {
                self.present(art, motion: motion)
            } else {
                // No art to be had: a still skeleton — never the glyph (#1504).
                self.skeleton.frame = self.square
                self.skeleton.showFailed(in: self, below: self.player, engine: engine)
            }
        }
        guard !answered else { return }
        skeleton.frame = square
        skeleton.show(
            in: self, below: player,
            quietFor: engine.quietArrival(for: emote, pixelSide: Self.pixelSide, motion: motion), engine: engine
        )
    }

    /// How many times the art has bounced in over its skeleton — what a test
    /// reads, rather than catching the half-second bounce in flight. Internal
    /// for tests.
    var bounceInCount: Int { skeleton.revealCount }
    /// The policy the tile was last dressed under.
    private var dressedPolicy: AnimatedIconView.MotionPolicy?

    /// ⚠️ NONISOLATED: iOS posts the phone's heat changing off the main
    /// thread, and a main-actor selector traps there (the same trap crashed
    /// the map's faces on 2026-12-23). Internal for tests.
    @objc nonisolated func policyNotified() {
        Task { @MainActor [weak self] in self?.policyMayHaveChanged() }
    }

    /// Reduce Motion, Low Power Mode or Animate Emojis changed: a
    /// tile on screen whose owner does not re-dress it does so itself.
    /// Internal for tests, which call it rather than post a process-wide
    /// notification every live emote of a parallel suite would hear.
    func policyMayHaveChanged() {
        guard !playsAsContent, window != nil, let emote, let engine,
              EmoteMotion.policy != dressedPolicy else { return }
        configure(emote, engine: engine, prefersAnimation: prefersAnimation, playing: isPlaying)
    }

    /// Whether the square holds a failed load's still skeleton (#1504).
    /// Internal for tests.
    var showsFailedSkeleton: Bool { skeleton.isShowing && skeleton.isFailed }
    /// Whether a skeleton holds the square (#987). Internal for tests.
    var showsSkeleton: Bool { skeleton.isShowing }

    /// Dresses the art still on its poster frame, and plays it from there if
    /// the owner wants it moving.
    private func present(_ art: AnimatedIconArt, motion: EmoteEngine.Motion) {
        let poster = posterFrame(of: art)
        player.setArt(art, phase: poster, paused: true)
        player.isHidden = false
        isShowingArt = true
        dressed = (art, poster)
        drawnStill = nil
        onArt?()
        // Over a skeleton, the arrival every emote place plays (#1071): the
        // bounce this tile introduced (#731), now shared.
        skeleton.reveal(player)
        // A tile its owner does not want moving (`prefersAnimation` off: the
        // strip's tail) wears its art on its poster frame — never the glyph
        // (#1504), and never a playing slot.
        artMoves = motion == .loop && art.frameCount > 1 && (prefersAnimation || !(emote?.isUnicodeEmoji ?? true))
        if isPlaying { play() }
    }

    /// Starts or stops the art where it is: stopping holds the frame
    /// on show, starting plays on from it.
    ///
    /// `finishingLoop` (#559): the art plays out its current loop and rests
    /// on its poster frame instead of freezing mid-gesture; the engine slot
    /// is given back once it rests. Playing again before then just carries on.
    /// The longest a scroll's end waits for this tile's loop to finish
    /// (`AnimatedIconView.finishLoop`); nil waits for any loop. The strip and
    /// the panel keep the cap; the feed's shortcut rail lifts it (#2004).
    public var finishWait: TimeInterval? = AnimatedIconView.maxFinishWait

    public func setPlaying(_ playing: Bool, finishingLoop: Bool = false) {
        guard playing != isPlaying else { return }
        isPlaying = playing
        if playing {
            play()
        } else if finishingLoop {
            finish()
        } else {
            hold()
        }
    }

    /// A tile meant to play that was denied a slot tries again (#731): the
    /// panel plays at rest, so no start comes along to retry it.
    func retryPlay() {
        guard isPlaying, !holdsSlot else { return }
        play()
    }

    /// Plays on from the frame on show, if a slot is free. A loop being
    /// finished keeps its slot and simply goes on.
    private func play() {
        guard isShowingArt, artMoves, let engine else { return }
        player.cancelFinish()
        if !holdsSlot {
            guard engine.acquireTileSlot() else { return }
            holdsSlot = true
        }
        player.resume()
    }

    /// Plays the loop out, then rests and gives the slot back.
    private func finish() {
        guard isShowingArt, holdsSlot else {
            hold()
            return
        }
        player.finishLoop(maxWait: finishWait) { [weak self] in
            guard let self, !self.isPlaying else { return }
            self.releaseSlot()
        }
    }

    /// Holds the frame on show, and gives the slot back.
    private func hold() {
        if isShowingArt { player.pause() }
        releaseSlot()
    }

    private func releaseSlot() {
        guard holdsSlot else { return }
        holdsSlot = false
        engine?.releaseTileSlot()
    }

    /// The frame a still dressing shows. A loop's own first frame unless that
    /// is (nearly) blank; the same art always answers the same.
    private func posterFrame(of art: AnimatedIconArt) -> Int {
        guard art.frameCount > 1 else { return 0 }
        let image: UIImage
        switch art {
        case .sheet(let sheet): image = sheet.sheet
        case .decomposed(let still): image = still.mark
        }
        if let known = Self.posterFrames.object(forKey: image) { return known.intValue }
        let frame = art.posterFrame()
        Self.posterFrames.setObject(NSNumber(value: frame), forKey: image)
        return frame
    }

    /// Drops the art, the request and the slot — reuse, or leaving the window.
    func reset() {
        request?.cancel()
        request = nil
        skeleton.hide()
        player.setArt(nil)
        player.isHidden = true
        dressed = nil
        drawnStill = nil
        isShowingArt = false
        artMoves = false
        releaseSlot()
    }

    /// `reset()`, and forgets the emote too, so a window re-attach does not
    /// ask again — for a cell the collection view stopped displaying but
    /// keeps, hidden, in its hierarchy.
    public func clear() {
        reset()
        emote = nil
    }

    override public func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            // Off screen holds nothing — no slot, no request, and no art: a
            // panel taken down keeps its cells, and a screen of sheets with them.
            if isShowingArt || request != nil { reset() }
        } else if let emote, let engine, !isShowingArt, request == nil {
            // Back on screen (the picker came back up): ask again.
            configure(emote, engine: engine, prefersAnimation: prefersAnimation, playing: isPlaying)
        }
    }
}

/// A collection cell around one tile.
///
/// ⚠️ **NO BACKGROUND, NOT EVEN A DEFAULT ONE.** The cell, its content view
/// and its background configuration are all clear, so the emote sits on the
/// host's own material. The press plate is a SHAPE LAYER (a translucent
/// system fill resolved per trait) shown only while highlighted — glass
/// repaints a view's `backgroundColor` its own way (the strip lives in glass).
@MainActor
final class EmoteTileCell: UICollectionViewCell {
    static let reuseID = "EmoteTileCell"
    let tile = EmoteTileView()
    /// The press: behind the tile, rounded, invisible at rest.
    let pressPlate = CAShapeLayer()
    /// What the viewer gave the post of this emote (#3216, the reaction
    /// library): the rail's tint and badge, made for the first tile that needs
    /// them.
    private(set) var givenMark: EmoteGivenMark?
    /// VoiceOver's actions besides the tap (#3216).
    var repeatActions: (() -> [UIAccessibilityCustomAction])?

    override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
        get { repeatActions?() }
        set { _ = newValue }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        backgroundConfiguration = .clear()
        contentView.backgroundColor = .clear
        pressPlate.opacity = 0
        contentView.layer.addSublayer(pressPlate)
        tile.frame = contentView.bounds.insetBy(dx: 4, dy: 4)
        tile.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.addSubview(tile)
        isAccessibilityElement = true
        accessibilityTraits = .button
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (cell: EmoteTileCell, _) in
            cell.resolvePlateColor()
        }
        resolvePlateColor()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let plate = CGRect(origin: .zero, size: contentView.bounds.size).insetBy(dx: 1, dy: 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pressPlate.frame = contentView.bounds
        pressPlate.path = UIBezierPath(roundedRect: plate, cornerRadius: min(12, plate.width / 4)).cgPath
        CATransaction.commit()
    }

    private func resolvePlateColor() {
        pressPlate.fillColor = UIColor.tertiarySystemFill.resolvedColor(with: traitCollection).cgColor
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        tile.reset()
        givenMark?.show(0, on: self, animated: false)
    }

    /// The viewer's reactions to the post, on the emote they are of.
    func showGiven(_ reactions: ViewerReactions, animated: Bool) {
        let times = tile.emote.map { reactions.times($0.id) } ?? 0
        guard times > 0 || givenMark != nil else { return }
        let mark = givenMark ?? EmoteGivenMark()
        givenMark = mark
        mark.show(times, on: self, animated: animated)
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            pressPlate.opacity = isHighlighted ? 1 : 0
            UIView.animate(withDuration: 0.12, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.tile.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.85, y: 0.85) : .identity
            }
        }
    }

    func configure(
        _ emote: Emote, engine: EmoteEngine, prefersAnimation: Bool, playing: Bool = true, asContent: Bool = false
    ) {
        tile.playsAsContent = asContent
        tile.configure(emote, engine: engine, prefersAnimation: prefersAnimation, playing: playing)
        accessibilityLabel = emote.code.map { "\(emote.name), \($0)" } ?? emote.name
    }
}
