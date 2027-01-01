import DesignSystem
import UIKit

/// What the thumb zooms draw over the map (#2668; the owner's relative model,
/// 2026-12-02, "comme Snapchat"; the quick zoom's too, #2941): at rest,
/// nothing; on a grab, a tape of ticks along the right edge at the thumb's
/// height — no rail, no knob, no cursor line —
/// and the level's name in a small Liquid Glass bubble beside the thumb,
/// inboard.
///
/// - **The tape** (`MapEdgeZoomTape`): a tick every half level, 20 pt apart,
///   all alike (#3264; the named stops are the label's and the haptic's),
///   laid at touch-down with the zoom's tick under the thumb; the thumb
///   slides along it. Infinite: it runs on past the camera's bounds, where
///   the zoom stops and the tape stays still. It shows along the whole edge
///   between the bars, fading at its ends. Dark ink on a soft light halo, so the ticks
///   read over any part of the map; in dark mode, the reverse; over space,
///   white without a halo, each tick for itself (`MapSpace`).
/// - **The bubble**: the name alone, about 30 pt tall, the control's only
///   glass, following the thumb on a short spring; the old name leaves, then
///   the new one comes in its place (#3266) as the bubble's width springs to
///   it.
/// - **In and out**: the ticks fade, all at once, at their own length (#3264,
///   the owner on the device): nothing grows, slides or bounces
///   (`MapEdgeZoomFade`). The bubble grows in and shrinks out on its own
///   spring. A re-grab turns both round from where they are.
/// - **Reduce Motion**: fades only — no scale, the bubble on the
///   thumb.
/// - **The hint** (`playHint`): one glow along the right edge, after the
///   viewer's third pinch (#2940).
///
/// Every timing is `MapEdgeZoomMotion`'s. One display link steps it all,
/// from the values on screen, and stops once everything has settled.
/// Touches go through the view to the map: it only draws.
final class MapEdgeZoomRulerView: UIView {
    /// The ticks' inset from the screen's edge.
    static let edgeInset: CGFloat = 5
    /// The bubble's distance from the screen's edge: past the thumb's pad.
    static let bubbleInset: CGFloat = 56
    static let bubbleHeight: CGFloat = 30
    /// The bubble's padding either side of the name.
    static let bubblePadding: CGFloat = 12

    private let ticksLayer = CALayer()
    /// The tick layers, reused: about thirty along a phone's edge.
    private var slots: [(halo: CALayer, ink: CALayer)] = []
    /// The ticks drawn now, slot by slot.
    private(set) var marks: [MapEdgeZoomTape.Mark] = []
    private let bubble = UIView()
    private let glass = UIVisualEffectView(effect: nil)
    /// The name coming in, and the one leaving.
    private let labels = [UILabel(), UILabel()]
    /// The words each label draws now, so a frame rebuilds a label's text
    /// (its glyph included) only when its words change.
    private var labelWords = ["", ""]
    private let font = UIFont.scaledFont(forTextStyle: .footnote, weight: .semibold, maximumPointSize: 18)
    private let hint = UIView()
    private let reducesMotion: () -> Bool

    /// The tape as drawn: the thumb, the zoom shown, the limits, the band.
    private(set) var tape: MapEdgeZoomTape?
    /// Whether the tape is up (or coming up).
    private(set) var isShown = false
    /// After each layout pass.
    var onLayout: (() -> Void)?

    // MARK: Motion

    /// 0 gone, 1 up: the bubble's scale and opacity (the ticks have their own,
    /// `reveal`).
    private(set) var presence = MapEdgeZoomSpring(value: 0, response: MapEdgeZoomMotion.appearResponse)
    /// The bubble's centre height, on the thumb's heels.
    private(set) var labelY = MapEdgeZoomSpring(value: 0, response: MapEdgeZoomMotion.labelFollowResponse)
    private var width = MapEdgeZoomSpring(value: 0, response: MapEdgeZoomMotion.widthResponse)
    private(set) var nameSwap = MapEdgeZoomNameSwap(text: "")
    /// The scale the bubble grows from or shrinks to, eased between the two.
    private var scaleFloor = MapEdgeZoomMotion.appearScale
    /// The world as the map last drew it: a tick over space turns white.
    var world = MapSpace.World.flat {
        didSet { if world != oldValue, tape != nil { renderTicks() } }
    }
    /// What each tick stands on, by its index.
    private var sides: [Int: MapSpace.Side] = [:]
    private var inks = (map: UIColor.black.cgColor, halo: UIColor.white.cgColor)
    /// The ticks' presence: their opacity.
    private(set) var reveal = MapEdgeZoomFade()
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
        for label in labels {
            label.font = font
            label.textAlignment = .center
            glass.contentView.addSubview(label)
        }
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
        kick()
    }

    // MARK: - Showing

    /// The tape comes up along the right edge, under the thumb — or, while
    /// it was leaving, turns round from where it is.
    func show(tape: MapEdgeZoomTape) {
        let wasGone = presence.value < 0.01 && !isShown
        self.tape = tape
        if wasGone {
            // From nothing: the bubble starts on the thumb, at its name's width.
            let name = MapEdgeZoomScale.levelName(at: tape.zoom)
            nameSwap = MapEdgeZoomNameSwap(text: name)
            labelY.snap(to: Double(labelTarget(for: tape)))
            width.snap(to: Double(textWidth(name) + 2 * Self.bubblePadding))
            scaleFloor = MapEdgeZoomMotion.appearScale
            sides = [:]
            glass.effect = UIGlassEffect()
        } else {
            follow(tape)
        }
        isShown = true
        bubble.isHidden = false
        // From where it is: a tape on its way out turns round.
        presence.response = MapEdgeZoomMotion.appearResponse
        presence.target = 1
        updateReveal()
        render()
        kick()
    }

    /// The thumb at `thumbY`, the zoom at `zoom`: the bubble follows the thumb
    /// on its spring and names the zoom.
    func update(zoom: Double, thumbY: CGFloat) {
        guard let tape else { return }
        let moved = tape.moved(thumbY: thumbY, zoom: zoom)
        self.tape = moved
        follow(moved)
        updateReveal()
        render()
        kick()
    }

    /// The thumb has lifted, the zoom ends its glide: the tape runs on with it
    /// as it fades, the bubble and its name as the thumb left them.
    func glide(to zoom: Double) {
        guard !isShown, !reveal.isSettled, let tape else { return }
        self.tape = tape.moved(thumbY: tape.thumbY, zoom: zoom)
    }

    /// The tape and its bubble leave.
    func hide() {
        guard isShown else { return }
        isShown = false
        presence.response = MapEdgeZoomMotion.disappearResponse
        presence.target = 0
        updateReveal()
        kick()
    }

    /// The ticks head in (shown) or out (leaving), all at once; moving, they
    /// turn round from where they are.
    private func updateReveal() { reveal.head(to: isShown ? 1 : 0) }

    /// The tick drawn `index`th as drawn: its length and its opacity (tests).
    func drawnTick(_ index: Int) -> (length: CGFloat, opacity: Float)? {
        guard index < marks.count, index < slots.count else { return nil }
        return (slots[index].ink.frame.width, slots[index].ink.opacity)
    }

    /// New targets for the bubble: the thumb's height, the zoom's name and
    /// its width.
    private func follow(_ tape: MapEdgeZoomTape) {
        labelY.target = Double(labelTarget(for: tape))
        let name = MapEdgeZoomScale.levelName(at: tape.zoom)
        guard name != nameSwap.incoming.text else { return }
        nameSwap.change(to: name)
        width.target = Double(textWidth(name) + 2 * Self.bubblePadding)
    }

    private func labelTarget(for tape: MapEdgeZoomTape) -> CGFloat {
        let half = bubbleHeightNow / 2
        let low = tape.band.lowerBound + half
        let high = max(low, tape.band.upperBound - half)
        return min(max(tape.thumbY, low), high)
    }

    private var bubbleHeightNow: CGFloat { max(Self.bubbleHeight, ceil(font.lineHeight) + 12) }

    /// A name's width: its word, and its level's glyph with the gap after it
    /// when it has one (#2693).
    private func textWidth(_ name: String) -> CGFloat {
        ceil(labelText(name).size().width)
    }

    /// The label as drawn: the level's glyph (the owner's family, #2693) left
    /// of its name, at the name's size and colour, or the name alone. The
    /// glyph goes and comes with its name, in one line.
    private func labelText(_ name: String) -> NSAttributedString {
        let words = NSAttributedString(string: name, attributes: [.font: font, .foregroundColor: UIColor.label])
        guard let symbol = MapEdgeZoomScale.symbol(ofLevel: name),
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
            dt: step, constant: MapEdgeZoomMotion.scaleSmoothing
        )
        reveal.step(step)
        render()
        if !isShown, presence.isSettled {
            bubble.isHidden = true
            glass.effect = nil
        }
        return !presence.isSettled || !labelY.isSettled || !width.isSettled || !nameSwap.isSettled || !reveal.isSettled
    }

    /// Runs the frames until everything has settled (tests; at most 2 s).
    func settle() {
        for _ in 0..<240 {
            guard advance(by: 1.0 / 120) else { return }
        }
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
    }

    /// Dark ink on a light halo over the map; the reverse in dark mode.
    private func applyInk() {
        let dark = traitCollection.userInterfaceStyle == .dark
        inks = (
            (dark ? UIColor(white: 0.97, alpha: 1) : UIColor(white: 0.08, alpha: 1)).cgColor,
            (dark ? UIColor(white: 0, alpha: 0.7) : UIColor(white: 1, alpha: 0.85)).cgColor
        )
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hint.backgroundColor = dark ? UIColor(white: 0.95, alpha: 1) : .white
        hint.layer.shadowColor = Palette.tint.resolvedColor(with: traitCollection).cgColor
        CATransaction.commit()
    }

    /// Draws the tape and the bubble as they stand.
    private func render() {
        renderTicks()
        renderBubble()
    }

    /// The tape's ticks at their presence (`reveal`), each in the ink of what it
    /// stands on.
    private func renderTicks() {
        guard let tape, bounds.width > 0 else { return }
        marks = reveal.value > 0.001 ? tape.marks() : []
        ensureSlots(marks.count)
        let middle = bounds.maxX - Self.edgeInset - MapEdgeZoomScale.tickLength / 2
        sides = Dictionary(uniqueKeysWithValues: marks.map { mark in
            let key = mark.index
            return (key, MapSpace.side(at: CGPoint(x: middle, y: mark.y), of: world, last: sides[key]))
        })
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let length = MapEdgeZoomScale.tickLength, width = MapEdgeZoomScale.tickWidth
        for (index, slot) in slots.enumerated() {
            guard index < marks.count else {
                slot.ink.isHidden = true
                slot.halo.isHidden = true
                continue
            }
            let mark = marks[index]
            let key = mark.index
            let fade = mark.fade * CGFloat(reveal.value)
            let x = bounds.maxX - Self.edgeInset - length
            let frame = CGRect(x: x, y: mark.y - width / 2, width: length, height: width)
            let onSpace = sides[key] == .space
            slot.ink.isHidden = false
            slot.halo.isHidden = onSpace
            slot.ink.backgroundColor = onSpace ? UIColor.white.cgColor : inks.map
            slot.halo.backgroundColor = inks.halo
            slot.ink.frame = frame
            slot.ink.cornerRadius = width / 2
            slot.ink.opacity = Float(MapEdgeZoomScale.tickOpacity * fade)
            let haloFrame = frame.insetBy(dx: -1.25, dy: -1.25)
            slot.halo.frame = haloFrame
            slot.halo.cornerRadius = haloFrame.height / 2
            slot.halo.opacity = Float(fade)
        }
        CATransaction.commit()
    }

    /// The bubble on its spring, its name at its own width in the middle: the
    /// bubble catches up round it, and never cuts it with "…" (#3266).
    private func renderBubble() {
        guard tape != nil, bounds.width > 0 else { return }
        let shown = CGFloat(min(max(presence.value, 0), 1))
        let size = CGSize(width: max(CGFloat(width.value), 2 * Self.bubblePadding), height: bubbleHeightNow)
        let x = bounds.maxX - Self.bubbleInset - size.width / 2
        bubble.bounds = CGRect(origin: .zero, size: size)
        bubble.center = CGPoint(x: x, y: CGFloat(labelY.value))
        let scale = reducesMotion() ? 1 : scaleFloor + (1 - scaleFloor) * shown
        bubble.transform = CGAffineTransform(scaleX: scale, y: scale)
        bubble.alpha = shown
        glass.frame = bubble.bounds
        for (index, label) in labels.enumerated() {
            let line = index == 0 ? nameSwap.incoming : nameSwap.outgoing
            label.isHidden = line == nil
            guard let line else { continue }
            if labelWords[index] != line.text {
                labelWords[index] = line.text
                label.attributedText = labelText(line.text)
                label.bounds.size = label.intrinsicContentSize
            }
            label.alpha = line.alpha
            label.center = CGPoint(x: size.width / 2, y: size.height / 2)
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
    /// What each drawn tick stands on, bottom first.
    var tickSides: [MapSpace.Side] { marks.compactMap { sides[$0.index] } }
    /// The `index`th tick from the one laid under the thumb: its ink's frame
    /// and opacity.
    func tickInk(_ index: Int) -> (frame: CGRect, opacity: Float)? {
        guard let slot = marks.firstIndex(where: { $0.index == index }), slot < slots.count,
              !slots[slot].ink.isHidden else { return nil }
        let ink = slots[slot].ink
        return (ink.frame, ink.opacity)
    }

    // MARK: - The hint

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
