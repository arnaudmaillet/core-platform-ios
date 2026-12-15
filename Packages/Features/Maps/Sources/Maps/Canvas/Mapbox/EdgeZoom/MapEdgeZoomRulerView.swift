import DesignSystem
import UIKit

/// What the edge zoom draws over the map (#2668; the owner's relative model,
/// 2026-12-02, "comme Snapchat"): at rest, nothing; on a grab, a tape of
/// ticks along that edge under the thumb — no rail, no knob, no cursor line —
/// and the level's name in a small Liquid Glass bubble beside the thumb,
/// inboard.
///
/// - **The tape** (`MapEdgeZoomTape`): a tick every half level 40 pt apart,
///   all alike (`MapEdgeZoomScale.restingTick`; the named stops are the
///   label's and the haptic's), laid at touch-down with the zoom's tick under
///   the thumb; the thumb slides along it. Infinite: it runs on past the
///   camera's bounds, where the zoom stops and the tape stays still. Only a
///   window around the thumb shows, fading at its ends. Dark ink on a soft
///   light halo, so the ticks read over any part of the map; in dark mode,
///   the reverse.
/// - **The magnifier** is centred on the thumb: the ticks there grow longer,
///   thicker and darker, each easing toward its look (`tickSmoothing`).
/// - **The bubble**: the name alone, about 30 pt tall, the control's only
///   glass, following the thumb on a short spring; a new name crossfades in
///   place over the old one and the bubble's width springs to it.
/// - **In and out**: tick by tick (the owner on the device, part 2): each
///   tick fades in and grows its length on a soft spring (a small
///   overshoot, one bounce), a little later the farther it is from the
///   thumb — an accelerating wave from the finger out, each tick's timing
///   slightly its own; leaving, the inverse — the ends first, the thumb's
///   tick last, each stretching a hair then shrinking and fading, crisp
///   (`MapEdgeZoomTickReveal`, every constant in `MapEdgeZoomMotion`). The bubble grows in and
///   shrinks out on its own spring. A re-grab turns every tick and the bubble
///   round from where they are.
/// - **Reduce Motion**: fades only — no stagger, no length change, no scale,
///   the bubble on the thumb.
/// - **The first run's hint** (`playHint`): one glow along the right edge.
///
/// Every timing is `MapEdgeZoomMotion`'s. One display link steps it all,
/// from the values on screen, and stops once everything has settled.
/// Touches go through the view to the map: it only draws.
final class MapEdgeZoomRulerView: UIView {
    /// The ticks' inset from the screen's edge.
    static let edgeInset: CGFloat = 5
    /// The bubble's distance from the screen's edge: past the longest
    /// magnified tick (5 + 28) and the thumb's pad on the edge.
    static let bubbleInset: CGFloat = 56
    static let bubbleHeight: CGFloat = 30
    /// The bubble's padding either side of the name.
    static let bubblePadding: CGFloat = 12

    private let ticksLayer = CALayer()
    /// The tick layers, reused: the window shows about a dozen.
    private var slots: [(halo: CALayer, ink: CALayer)] = []
    /// The ticks drawn now, slot by slot.
    private(set) var marks: [MapEdgeZoomTape.Mark] = []
    private let bubble = UIView()
    private let glass = UIVisualEffectView(effect: nil)
    /// The name coming in, then those leaving.
    private var labels: [UILabel] = []
    /// The words each label draws now, so a frame rebuilds a label's text
    /// (its glyph included) only when its words change.
    private var labelWords: [String] = []
    private let font = UIFont.scaledFont(forTextStyle: .footnote, weight: .semibold, maximumPointSize: 18)
    private let hint = UIView()
    private let reducesMotion: () -> Bool

    private(set) var side: MapEdgeZoomSide = .right
    /// The tape as drawn: the thumb, the zoom shown, the limits, the band.
    private(set) var tape: MapEdgeZoomTape?
    /// Whether the tape is up (or coming up).
    private(set) var isShown = false
    /// After each layout pass, and each time the view enters a window.
    var onLayout: (() -> Void)?
    var onWindow: (() -> Void)?

    // MARK: Motion

    /// 0 gone, 1 up: the bubble's scale and opacity (each tick has its own,
    /// `reveals`).
    private(set) var presence = MapEdgeZoomSpring(value: 0, response: MapEdgeZoomMotion.appearResponse)
    /// The bubble's centre height, on the thumb's heels.
    private(set) var labelY = MapEdgeZoomSpring(value: 0, response: MapEdgeZoomMotion.labelFollowResponse)
    private var width = MapEdgeZoomSpring(value: 0, response: MapEdgeZoomMotion.widthResponse)
    private(set) var nameSwap = MapEdgeZoomNameSwap(text: "")
    /// The level named now: a new level crossfades, a new angle does not.
    private var shownName = ""
    /// The map's tilt at a zoom, for the bubble's angle (#2668, part 2);
    /// 0 everywhere without the zoom tilt.
    var tilt: (Double) -> Double = { _ in 0 }
    /// The scale the bubble grows from or shrinks to, eased between the two.
    private var scaleFloor = MapEdgeZoomMotion.appearScale
    /// Each tick's magnification as drawn, by half level.
    private var drawnMagnification: [Int: CGFloat] = [:]
    /// Each tick's presence — its length's share and its opacity's — by half
    /// level, staggered from the thumb (`MapEdgeZoomTickReveal`).
    private(set) var reveals: [Int: MapEdgeZoomTickReveal] = [:]
    /// `-maps-edge-zoom-reveal-log`: the wave's progress as drawn, logged a
    /// few times after each show and hide (the simulator's check).
    var logsReveal = false
    private var revealClock: TimeInterval?
    private var revealSamples: [TimeInterval] = []
    private var link: CADisplayLink?
    private var lastFrame: CFTimeInterval?

    init(reducesMotion: @escaping () -> Bool = { MotionPreference.reducesMotion }) {
        self.reducesMotion = reducesMotion
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.addSublayer(ticksLayer)
        glass.cornerConfiguration = .capsule()
        glass.clipsToBounds = true
        bubble.addSubview(glass)
        bubble.isHidden = true
        // VoiceOver hears the level through the Zoom element's value.
        bubble.accessibilityElementsHidden = true
        addSubview(bubble)
        hint.isHidden = true
        hint.layer.cornerRadius = 2.5
        hint.layer.shadowRadius = 7
        hint.layer.shadowOpacity = 0.55
        hint.layer.shadowOffset = .zero
        addSubview(hint)
        applyInk()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: MapEdgeZoomRulerView, _) in
            view.applyInk()
            view.render()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        ticksLayer.frame = bounds
        render()
        onLayout?()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else {
            stopLink()
            return
        }
        onWindow?()
        kick()
    }

    // MARK: - Showing

    /// The tape comes up along `side`, under the thumb — or, while it was
    /// leaving, turns round from where it is.
    func show(side: MapEdgeZoomSide, tape: MapEdgeZoomTape) {
        let wasGone = presence.value < 0.01 && !isShown
        let isShownBefore = isShown
        self.side = side
        self.tape = tape
        if wasGone {
            // From nothing: the bubble starts on the thumb, at its name's width.
            let text = MapEdgeZoomScale.levelText(at: tape.zoom, tilt: tilt(tape.zoom))
            shownName = MapEdgeZoomScale.levelName(at: tape.zoom)
            nameSwap = MapEdgeZoomNameSwap(text: text)
            labelY.snap(to: Double(labelTarget(for: tape)))
            width.snap(to: Double(textWidth(text) + 2 * Self.bubblePadding))
            scaleFloor = MapEdgeZoomMotion.appearScale
            drawnMagnification = [:]
            glass.effect = UIGlassEffect()
        } else {
            follow(tape)
        }
        isShown = true
        bubble.isHidden = false
        // From where it is: a tape on its way out turns round.
        presence.response = MapEdgeZoomMotion.appearResponse
        presence.target = 1
        if !isShownBefore { startRevealLog() }
        updateReveals()
        render()
        kick()
    }

    /// The thumb at `thumbY`, the zoom at `zoom`: the window and the
    /// magnifier follow the thumb, the bubble follows it on its spring and
    /// names the zoom.
    func update(zoom: Double, thumbY: CGFloat) {
        guard let tape else { return }
        let moved = tape.moved(thumbY: thumbY, zoom: zoom)
        self.tape = moved
        follow(moved)
        updateReveals()
        render()
        kick()
    }

    /// The tape and its bubble leave.
    func hide() {
        guard isShown else { return }
        isShown = false
        presence.response = MapEdgeZoomMotion.disappearResponse
        presence.target = 0
        startRevealLog()
        updateReveals()
        kick()
    }

    /// Each tick in the window heads in (shown) or out (leaving), waiting its
    /// turn by its distance from the thumb (centre first coming in, the ends
    /// first leaving: `MapEdgeZoomMotion.appearOrder` / `disappearOrder`). A tick
    /// sliding into the window of a tape already up is there at once; a
    /// tick already moving turns round from where it is. Reduce Motion: no
    /// stagger (and no length change, `renderTicks`).
    private func updateReveals() {
        guard let tape else { return }
        let still = reducesMotion()
        let up = isShown && presence.target == 1 && presence.value > 0.95
        var next: [Int: MapEdgeZoomTickReveal] = [:]
        for mark in tape.marks() {
            let key = Self.key(of: mark)
            // Each tick its own, stable variation: its response, its delay.
            let response = MapEdgeZoomMotion.tickSpringResponse
                * (1 + MapEdgeZoomMotion.tickJitter * MapEdgeZoomMotion.jitter(key: key, salt: 1))
            var reveal = reveals[key] ?? MapEdgeZoomTickReveal(value: up ? 1 : 0, response: response)
            let step = Int((abs(mark.y - tape.thumbY) / (MapEdgeZoomTravel.pointsPerLevel / 2)).rounded())
            let order = isShown ? MapEdgeZoomMotion.appearOrder : MapEdgeZoomMotion.disappearOrder
            let span = isShown ? MapEdgeZoomMotion.tickAppearSpan : MapEdgeZoomMotion.tickDisappearSpan
            let delay = MapEdgeZoomMotion.tickDelay(step: step, order: order, span: span)
                * (1 + MapEdgeZoomMotion.tickJitter * MapEdgeZoomMotion.jitter(key: key, salt: 0))
            reveal.head(to: isShown ? 1 : 0, after: still ? 0 : delay, still: still)
            next[key] = reveal
        }
        reveals = next
    }

    /// The wave as drawn at 0.05, 0.1, 0.2 and 0.35 s after a show or a hide:
    /// the thumb's tick and the window's ends.
    private func logRevealIfAsked(_ step: TimeInterval) {
        guard logsReveal, let clock = revealClock, let tape else { return }
        let now = clock + step
        revealClock = now
        guard let due = revealSamples.first, now >= due else { return }
        revealSamples.removeFirst()
        let centre = Int((tape.valueUnderThumb * 2).rounded())
        let steps = MapEdgeZoomMotion.windowSteps
        func value(_ key: Int) -> String { reveals[key].map { String(format: "%.2f", $0.value) } ?? "-" }
        // The drawn tick's length, pt: what the eye sees.
        func drawn(_ key: Int) -> String {
            guard let index = marks.firstIndex(where: { Self.key(of: $0) == key }), index < slots.count else { return "-" }
            return String(format: "%.1f", slots[index].ink.frame.width)
        }
        print(String(
            format: "[edge-zoom] reveal %@ t=%.2f centre=%@/%@pt step1=%@/%@pt step3=%@/%@pt ends=%@/%@ drawn=%d",
            isShown ? "in" : "out", now, value(centre), drawn(centre), value(centre + 1), drawn(centre + 1),
            value(centre + 3), drawn(centre + 3), value(centre - steps), value(centre + steps), marks.count
        ))
    }

    private func startRevealLog() {
        guard logsReveal else { return }
        revealClock = 0
        revealSamples = [0.03, 0.06, 0.09, 0.12, 0.16, 0.2, 0.25, 0.3]
    }

    /// A tick's drawn length at `stroke` (its reveal's length): up to 1 a
    /// share of its whole length; past 1, the excess on its resting part —
    /// coming in, the flick takes a 6 pt tick to ~9 pt with the magnifier's
    /// extra on top, not past it — or on the whole tick (leaving's
    /// anticipation). Pure, for tests.
    static func strokeLength(_ full: CGFloat, stroke: CGFloat, wholeTick: Bool) -> CGFloat {
        let share = max(stroke, 0)
        guard share > 1 else { return full * share }
        return full + (wholeTick ? full : MapEdgeZoomScale.restingTick.length) * (share - 1)
    }

    /// A tick's drawn width at `stroke` coming in: swelling a little with the
    /// flick (`MapEdgeZoomMotion.tickRevealWidthBump` at its peak).
    static func strokeWidth(_ full: CGFloat, stroke: CGFloat) -> CGFloat {
        let over = max(Double(stroke) - 1, 0) / max(MapEdgeZoomMotion.tickAppearOvershoot - 1, 0.01)
        return full * CGFloat(1 + MapEdgeZoomMotion.tickRevealWidthBump * min(over, 1))
    }

    /// A tick's key: its half level.
    private static func key(of mark: MapEdgeZoomTape.Mark) -> Int {
        Int((mark.tick.zoom * 2).rounded())
    }

    /// The tick drawn `index`th as drawn: its length and its opacity (tests).
    func drawnTick(_ index: Int) -> (length: CGFloat, opacity: Float)? {
        guard index < marks.count, index < slots.count else { return nil }
        return (slots[index].ink.frame.width, slots[index].ink.opacity)
    }

    /// The presence of the tick drawn `index`th (tests).
    func reveal(ofMark index: Int) -> MapEdgeZoomTickReveal? {
        guard index < marks.count else { return nil }
        return reveals[Self.key(of: marks[index])]
    }

    /// New targets for the bubble: the thumb's height, the zoom's name and
    /// its width.
    private func follow(_ tape: MapEdgeZoomTape) {
        labelY.target = Double(labelTarget(for: tape))
        let name = MapEdgeZoomScale.levelName(at: tape.zoom)
        let text = MapEdgeZoomScale.levelText(at: tape.zoom, tilt: tilt(tape.zoom))
        guard text != nameSwap.incoming.text else { return }
        if name != shownName {
            shownName = name
            nameSwap.change(to: text)
        } else {
            // Only the angle moved: in place, the width springs to it.
            nameSwap.retitle(text)
        }
        width.target = Double(textWidth(text) + 2 * Self.bubblePadding)
    }

    private func labelTarget(for tape: MapEdgeZoomTape) -> CGFloat {
        let half = bubbleHeightNow / 2
        let low = tape.band.lowerBound + half
        let high = max(low, tape.band.upperBound - half)
        return min(max(tape.thumbY, low), high)
    }

    private var bubbleHeightNow: CGFloat { max(Self.bubbleHeight, ceil(font.lineHeight) + 12) }

    /// The label's width: its words, and its level's glyph with the gap
    /// after it when it has one (#2693).
    private func textWidth(_ text: String) -> CGFloat {
        ceil(labelText(text).size().width)
    }

    /// The label as drawn: the level's glyph (the owner's family, #2693) left
    /// of its words, at the words' size and colour, or the words alone. The
    /// glyph swaps with the name, in the same crossfade, in one line.
    private func labelText(_ text: String) -> NSAttributedString {
        let words = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: UIColor.label])
        guard let symbol = MapEdgeZoomScale.symbol(forText: text),
              let image = symbol.image(role: .mark, UIImage.SymbolConfiguration(font: font)) else { return words }
        let line = NSMutableAttributedString(attachment: NSTextAttachment(image: image))
        line.addAttributes([.font: font, .foregroundColor: UIColor.label], range: NSRange(location: 0, length: line.length))
        line.append(NSAttributedString(string: "\u{2009}", attributes: [.font: font]))
        line.append(words)
        return line
    }

    // MARK: - The frame

    /// Every animated value `dt` seconds on, then drawn. Whether anything
    /// still moves.
    @discardableResult
    func advance(by dt: TimeInterval) -> Bool {
        let step = min(max(dt, 0), MapEdgeZoomMotion.maximumStep)
        let still = reducesMotion()
        presence.step(step)
        if still {
            labelY.snap(to: labelY.target)
            width.snap(to: width.target)
        } else {
            labelY.step(step)
            width.step(step)
        }
        nameSwap.advance(step)
        // In from 0.9, out to 0.92: the floor eases between the two.
        scaleFloor = MapEdgeZoomMotion.smoothed(
            scaleFloor, toward: isShown ? MapEdgeZoomMotion.appearScale : MapEdgeZoomMotion.disappearScale,
            dt: step, constant: MapEdgeZoomMotion.tickSmoothing
        )
        var ticksMoving = smoothTicks(step)
        for key in reveals.keys {
            reveals[key]?.step(step)
            if reveals[key]?.isSettled == false { ticksMoving = true }
        }
        logRevealIfAsked(step)
        render()
        if !isShown, presence.isSettled {
            bubble.isHidden = true
            glass.effect = nil
        }
        return !presence.isSettled || !labelY.isSettled || !width.isSettled || !nameSwap.isSettled || ticksMoving
    }

    /// Runs the frames until everything has settled (tests; at most 2 s).
    func settle() {
        for _ in 0..<240 {
            guard advance(by: 1.0 / 120) else { return }
        }
    }

    /// Eases each tick's magnification toward the magnifier's; whether any
    /// is still on its way.
    private func smoothTicks(_ dt: TimeInterval) -> Bool {
        guard let tape else { return false }
        var moving = false
        var next: [Int: CGFloat] = [:]
        for mark in tape.marks() {
            let key = Int((mark.tick.zoom * 2).rounded())
            let target = mark.magnification
            let drawn = drawnMagnification[key].map {
                MapEdgeZoomMotion.smoothed($0, toward: target, dt: dt, constant: MapEdgeZoomMotion.tickSmoothing)
            } ?? target
            if abs(drawn - target) > 0.002 { moving = true }
            next[key] = abs(drawn - target) > 0.002 ? drawn : target
        }
        drawnMagnification = next
        return moving
    }

    private func kick() {
        guard link == nil, window != nil else { return }
        let link = CADisplayLink(
            target: MapEdgeZoomRulerTicker(self), selector: #selector(MapEdgeZoomRulerTicker.tick(_:))
        )
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
        lastFrame = nil
    }

    fileprivate func tick(_ link: CADisplayLink) {
        let now = link.targetTimestamp
        let dt = lastFrame.map { now - $0 } ?? 1.0 / 120
        lastFrame = now
        if !advance(by: dt) { stopLink() }
    }

    private func stopLink() {
        link?.invalidate()
        link = nil
        lastFrame = nil
    }

    // MARK: - The ticks

    /// At least `count` tick slots.
    private func ensureSlots(_ count: Int) {
        guard slots.count < count else { return }
        while slots.count < count {
            let halo = CALayer()
            let ink = CALayer()
            ticksLayer.addSublayer(halo)
            ticksLayer.addSublayer(ink)
            slots.append((halo, ink))
        }
        applyInk()
    }

    /// Dark ink on a light halo; the reverse in dark mode.
    private func applyInk() {
        let dark = traitCollection.userInterfaceStyle == .dark
        let ink = (dark ? UIColor(white: 0.97, alpha: 1) : UIColor(white: 0.08, alpha: 1)).cgColor
        let halo = (dark ? UIColor(white: 0, alpha: 0.7) : UIColor(white: 1, alpha: 0.85)).cgColor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for slot in slots {
            slot.ink.backgroundColor = ink
            slot.halo.backgroundColor = halo
        }
        hint.backgroundColor = dark ? UIColor(white: 0.95, alpha: 1) : .white
        hint.layer.shadowColor = Palette.tint.resolvedColor(with: traitCollection).cgColor
        CATransaction.commit()
    }

    /// Draws the tape and the bubble as they stand.
    private func render() {
        renderTicks()
        renderBubble()
    }

    /// The window's ticks, each at its own presence (`reveals`): its length
    /// grown from 0 and its opacity (Reduce Motion: its opacity only), at its
    /// eased magnification.
    private func renderTicks() {
        guard let tape, bounds.width > 0 else { return }
        let still = reducesMotion()
        marks = tape.marks().filter { (reveals[Self.key(of: $0)]?.value ?? 0) > 0.001 }
        ensureSlots(marks.count)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, slot) in slots.enumerated() {
            guard index < marks.count else {
                slot.ink.isHidden = true
                slot.halo.isHidden = true
                continue
            }
            let mark = marks[index]
            let key = Self.key(of: mark)
            let reveal = CGFloat(reveals[key]?.opacity ?? 0)
            let stroke = CGFloat(reveals[key]?.length ?? 0)
            let magnification = drawnMagnification[key] ?? mark.magnification
            let look = MapEdgeZoomScale.look(mark.tick.kind, magnification: magnification)
            let fade = mark.fade * reveal
            let whole = reveals[key]?.stretchesWholeTick ?? false
            let length = still ? look.length : Self.strokeLength(look.length, stroke: stroke, wholeTick: whole)
            let width = still || whole ? look.width : Self.strokeWidth(look.width, stroke: stroke)
            let x = side == .right ? bounds.maxX - Self.edgeInset - length : bounds.minX + Self.edgeInset
            let frame = CGRect(x: x, y: mark.y - width / 2, width: length, height: width)
            slot.ink.isHidden = false
            slot.halo.isHidden = false
            slot.ink.frame = frame
            slot.ink.cornerRadius = width / 2
            slot.ink.opacity = Float(look.opacity * fade)
            let haloFrame = frame.insetBy(dx: -1.25, dy: -1.25)
            slot.halo.frame = haloFrame
            slot.halo.cornerRadius = haloFrame.height / 2
            slot.halo.opacity = Float(fade)
        }
        CATransaction.commit()
    }

    /// The bubble on its spring, its names crossfading.
    private func renderBubble() {
        guard tape != nil, bounds.width > 0 else { return }
        let shown = CGFloat(min(max(presence.value, 0), 1))
        let size = CGSize(width: max(CGFloat(width.value), 2 * Self.bubblePadding), height: bubbleHeightNow)
        let x = side == .right
            ? bounds.maxX - Self.bubbleInset - size.width / 2 : bounds.minX + Self.bubbleInset + size.width / 2
        bubble.bounds = CGRect(origin: .zero, size: size)
        bubble.center = CGPoint(x: x, y: CGFloat(labelY.value))
        let scale = reducesMotion() ? 1 : scaleFloor + (1 - scaleFloor) * shown
        bubble.transform = CGAffineTransform(scaleX: scale, y: scale)
        bubble.alpha = shown
        glass.frame = bubble.bounds
        let lines = [nameSwap.incoming] + nameSwap.outgoing
        while labels.count < lines.count {
            let label = UILabel()
            label.font = font
            label.textColor = .label
            label.textAlignment = .center
            glass.contentView.addSubview(label)
            labels.append(label)
            labelWords.append("")
        }
        for (index, label) in labels.enumerated() {
            guard index < lines.count else {
                label.isHidden = true
                continue
            }
            let line = lines[index]
            label.isHidden = false
            if labelWords[index] != line.text {
                labelWords[index] = line.text
                label.attributedText = labelText(line.text)
            }
            label.alpha = line.alpha
            label.frame = glass.contentView.bounds
        }
    }

    // MARK: - For tests

    /// The bubble's frame before its scale.
    var bubbleFrame: CGRect {
        CGRect(
            x: bubble.center.x - bubble.bounds.width / 2, y: bubble.center.y - bubble.bounds.height / 2,
            width: bubble.bounds.width, height: bubble.bounds.height
        )
    }
    var bubbleText: String? { nameSwap.incoming.text }
    var bubbleIsShown: Bool { !bubble.isHidden && isShown }
    var bubbleScale: CGFloat { bubble.transform.a }
    /// The tick drawn at `zoom`: its ink's frame and opacity.
    func tickInk(at zoom: Double) -> (frame: CGRect, opacity: Float)? {
        guard let index = marks.firstIndex(where: { abs($0.tick.zoom - zoom) < 1e-9 }), index < slots.count,
              !slots[index].ink.isHidden else { return nil }
        let ink = slots[index].ink
        return (ink.frame, ink.opacity)
    }

    // MARK: - The first run's hint

    /// One short glow along the right edge, about 2 s, in the band.
    func playHint(band: ClosedRange<CGFloat>) {
        guard bounds.width > 0 else { return }
        let height: CGFloat = 64
        hint.frame = CGRect(
            x: bounds.maxX - Self.edgeInset - 5, y: (band.lowerBound + band.upperBound) / 2 - height / 2,
            width: 5, height: height
        )
        hint.isHidden = false
        hint.alpha = 0
        hint.transform = .identity
        let travels = !reducesMotion()
        UIView.animateKeyframes(withDuration: 2.0, delay: 0, options: [.calculationModeCubic]) { [self] in
            UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: 0.25) {
                self.hint.alpha = 1
                if travels { self.hint.transform = CGAffineTransform(translationX: 0, y: 16) }
            }
            UIView.addKeyframe(withRelativeStartTime: 0.25, relativeDuration: 0.25) {
                if travels { self.hint.transform = CGAffineTransform(translationX: 0, y: -16) }
            }
            UIView.addKeyframe(withRelativeStartTime: 0.5, relativeDuration: 0.25) {
                if travels { self.hint.transform = CGAffineTransform(translationX: 0, y: 16) }
            }
            UIView.addKeyframe(withRelativeStartTime: 0.75, relativeDuration: 0.25) {
                self.hint.alpha = 0
                self.hint.transform = .identity
            }
        } completion: { [weak self] _ in
            // The keyframes' completion is not main-actor typed; UIKit runs
            // it on the main thread.
            MainActor.assumeIsolated { self?.hint.isHidden = true }
        }
    }
}

/// The display link's target, which does not keep the view.
private final class MapEdgeZoomRulerTicker: NSObject {
    weak var view: MapEdgeZoomRulerView?

    init(_ view: MapEdgeZoomRulerView) {
        self.view = view
    }

    @MainActor @objc func tick(_ link: CADisplayLink) {
        guard let view else { return link.invalidate() }
        view.tick(link)
    }
}
