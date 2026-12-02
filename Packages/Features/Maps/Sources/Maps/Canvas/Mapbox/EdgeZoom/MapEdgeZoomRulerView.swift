#if DEBUG
import DesignSystem
import UIKit

/// What the edge zoom draws over the map (#2668; the owner's relative model,
/// 2026-12-02, "comme Snapchat"): at rest, nothing; on a grab, a tape of
/// ticks along that edge under the thumb — no rail, no knob, no cursor line —
/// and the level's name in a small Liquid Glass bubble beside the thumb,
/// inboard.
///
/// - **The tape** (`MapEdgeZoomTape`): a tick every half level 40 pt apart,
///   longer at the named stops, laid at touch-down with the zoom's tick under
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
/// - **In and out**: the tape opens from the thumb to its window and the
///   bubble grows in; on the way out the tape closes toward the thumb and
///   the bubble shrinks, both fading. A re-grab turns them round from where
///   they are.
/// - **Reduce Motion**: fades only — no opening, no scale, the bubble on the
///   thumb.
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

    /// 0 gone, 1 up: the tape's window and opacity, the bubble's scale and
    /// opacity.
    private(set) var presence = MapEdgeZoomSpring(value: 0, response: MapEdgeZoomMotion.appearResponse)
    /// The bubble's centre height, on the thumb's heels.
    private(set) var labelY = MapEdgeZoomSpring(value: 0, response: MapEdgeZoomMotion.labelFollowResponse)
    private var width = MapEdgeZoomSpring(value: 0, response: MapEdgeZoomMotion.widthResponse)
    private(set) var nameSwap = MapEdgeZoomNameSwap(text: "")
    /// The scale the bubble grows from or shrinks to, eased between the two.
    private var scaleFloor = MapEdgeZoomMotion.appearScale
    /// Each tick's magnification as drawn, by half level.
    private var drawnMagnification: [Int: CGFloat] = [:]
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
        self.side = side
        self.tape = tape
        let name = MapEdgeZoomScale.levelName(at: tape.zoom)
        if wasGone {
            // From nothing: the bubble starts on the thumb, at its name's width.
            nameSwap = MapEdgeZoomNameSwap(text: name)
            labelY.snap(to: Double(labelTarget(for: tape)))
            width.snap(to: Double(textWidth(name) + 2 * Self.bubblePadding))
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
        render()
        kick()
    }

    /// The tape and its bubble leave.
    func hide() {
        guard isShown else { return }
        isShown = false
        presence.response = MapEdgeZoomMotion.disappearResponse
        presence.target = 0
        kick()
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

    private func textWidth(_ text: String) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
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
        let ticksMoving = smoothTicks(step)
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

    /// The window's ticks: opened from the thumb by the presence (Reduce
    /// Motion: whole at once, faded), each at its eased magnification.
    private func renderTicks() {
        guard let tape, bounds.width > 0 else { return }
        let shown = CGFloat(min(max(presence.value, 0), 1))
        let window = reducesMotion() ? MapEdgeZoomTape.windowHalfHeight : MapEdgeZoomTape.windowHalfHeight * shown
        marks = tape.marks().filter { abs($0.y - tape.thumbY) <= window }
        ensureSlots(marks.count)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, slot) in slots.enumerated() {
            guard index < marks.count, shown > 0.001 else {
                slot.ink.isHidden = true
                slot.halo.isHidden = true
                continue
            }
            let mark = marks[index]
            let key = Int((mark.tick.zoom * 2).rounded())
            let magnification = drawnMagnification[key] ?? mark.magnification
            let look = MapEdgeZoomScale.look(mark.tick.kind, magnification: magnification)
            let fade = min(1, max(0, (window - abs(mark.y - tape.thumbY)) / MapEdgeZoomTape.edgeFade)) * shown
            let x = side == .right ? bounds.maxX - Self.edgeInset - look.length : bounds.minX + Self.edgeInset
            let frame = CGRect(x: x, y: mark.y - look.width / 2, width: look.length, height: look.width)
            slot.ink.isHidden = false
            slot.halo.isHidden = false
            slot.ink.frame = frame
            slot.ink.cornerRadius = look.width / 2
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
        }
        for (index, label) in labels.enumerated() {
            guard index < lines.count else {
                label.isHidden = true
                continue
            }
            let line = lines[index]
            label.isHidden = false
            if label.text != line.text { label.text = line.text }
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
#endif
