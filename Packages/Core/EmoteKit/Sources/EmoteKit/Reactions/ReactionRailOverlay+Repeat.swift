import DesignSystem
import UIKit

/// What a tap and a long press give (#3216, the owner, 2026-12-30), on the rail
/// and in the library alike:
///
/// - **A tap** gives an emote once, or takes it back whole.
/// - **A long press** on an emote brings up its repeats over it
///   (`LensChoiceBar`, the tabs' lens), drawn as the post will show them, the
///   next one up already chosen: lifting gives it, sliding goes to the other,
///   sliding away changes nothing. The same gesture whether there is one choice
///   or two.
/// - **Nothing to offer**, two other emotes given: the emote shakes and nothing
///   comes up.
/// - ⚠️ **THE OVERLAY'S OWN RECOGNISER** (`ReactionRailOverlayView.hold`), on a
///   new touch: the press that opened the rail is the page's ♥'s for as long as
///   it lasts. Once it begins the emote's tap and every scroll are cancelled,
///   and a scroll that began first is what cancels it.
/// - **VoiceOver** has the repeats as actions of each emote (`repeatActions`).
extension ReactionRailOverlay {
    /// A long press under way.
    struct Repeating {
        let emote: Emote
        let tile: UIView
        let start: CGPoint
        let layout: ReactionRepeatLayout
        let choices: [Int]
        let bar: LensChoiceBar
    }

    /// The press, and the hint that there is one.
    struct RepeatState {
        var press: Repeating?
        var hint: ReactionHoldHint?
        var hintTimer: Task<Void, Never>?
        /// Where the hint is remembered. Nil: it is never said.
        var defaults: UserDefaults?
    }

    /// Says once, over the first emote given, that it can be held, and
    /// remembers it in `defaults`.
    public func saysHoldOnce(in defaults: UserDefaults) { repeats.defaults = defaults }

    /// The emote under `point` (the overlay's space), and its art.
    private func emote(at point: CGPoint) -> (emote: Emote, tile: UIView)? {
        guard !(showsExpandButton && arrow.frame.contains(point)) else { return nil }
        if isExpanded {
            guard grown == 1, let picker = card?.picker else { return nil }
            return picker.emote(at: picker.convert(point, from: host))
        }
        guard rail.frame.contains(point) else { return nil }
        let index = rail.slots.firstIndex { $0.convert($0.bounds, to: host).contains(point) }
        return index.map { (rail.items[$0].emote, rail.slots[$0].tile) }
    }

    /// Whether a long press at `point` is the emotes'.
    func canHold(at point: CGPoint) -> Bool {
        onRepeat != nil && isPresented && !isClosing && drag == nil && followedFinger == nil && front.window != nil
            && emote(at: point) != nil
    }

    func holdChanged(_ state: UIGestureRecognizer.State, at point: CGPoint) {
        switch state {
        case .began: beginRepeating(at: point)
        case .changed:
            guard let repeating = repeats.press else { return }
            let point = front.convert(point, from: host)
            let choice = repeating.layout.choice(at: point, from: repeating.start)
            let isNew = choice != repeating.bar.choice
            repeating.bar.choose(choice, pulledTo: repeating.layout.pull(at: point, from: repeating.start))
            if isNew, choice != nil { Haptics.play(.tick) }
        case .ended:
            guard let repeating = repeats.press else { return }
            let times = repeating.bar.choice.map { repeating.choices[$0] }
            endRepeating()
            if let times { self.repeat(repeating.emote, times: times, on: repeating.tile) }
        default:
            endRepeating()
        }
    }

    private func beginRepeating(at point: CGPoint) {
        guard canHold(at: point), let (emote, tile) = emote(at: point) else { return }
        hideHint()
        repeats.defaults?.set(true, forKey: ReactionHoldHint.toldKey)
        let choices = given.repeats(of: emote.id)
        guard let next = given.nextRepeat(of: emote.id).flatMap(choices.firstIndex(of:)) else {
            Haptics.play(.boundary)
            if !motionReduced { StakeReceipt.shake(tile) }
            return
        }
        Haptics.play(.held)
        let square = square(of: tile)
        let mirrored = host.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let layout = ReactionRepeatLayout(
            count: choices.count, next: next, over: square, in: bubbleRoom, isMirrored: mirrored
        )
        let art = (tile as? EmoteTileView)?.still
        let scale = host.traitCollection.displayScale
        let bar = LensChoiceBar(
            choices.map { times in
                art.map { EmoteCut.line(of: $0, count: times, rightToLeft: mirrored, scale: scale) }
                    ?? words("×\(times)")
            },
            cells: choices.indices.map(layout.cellFrame), chosen: next
        )
        bar.accessibilityIdentifier = "reaction-rail.repeats"
        repeats.press = Repeating(
            emote: emote, tile: tile, start: front.convert(point, from: host), layout: layout, choices: choices,
            bar: bar
        )
        bar.arrive(in: front, at: layout.frame)
    }

    /// An emote whose art is still on its way: the number alone.
    private func words(_ text: String) -> UIImage {
        let ink: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 18, weight: .bold),
            .foregroundColor: UIColor.label.resolvedColor(with: host.traitCollection)
        ]
        let size = (text as NSString).size(withAttributes: ink)
        return UIGraphicsImageRenderer(size: size).image { _ in
            (text as NSString).draw(at: .zero, withAttributes: ink)
        }
    }

    /// The bubble gone, whatever it held.
    func endRepeating(animated: Bool = true) {
        repeats.press?.bar.leave(animated: animated)
        repeats.press = nil
    }

    /// `tile`'s emote as seen, in the window.
    private func square(of tile: UIView) -> CGRect {
        let centre = tile.convert(CGPoint(x: tile.bounds.midX, y: tile.bounds.midY), to: front)
        let side = ReactionRailLayout.emoteSide
        return CGRect(x: centre.x - side / 2, y: centre.y - side / 2, width: side, height: side)
    }

    /// Where a bubble may stand.
    private var bubbleRoom: CGRect {
        front.bounds.inset(by: front.safeAreaInsets).insetBy(dx: Self.roomMargin, dy: Self.roomMargin)
    }

    // MARK: - Given

    /// The viewer's tap on `emote`, whose art is `tile`.
    func tap(_ emote: Emote, on tile: UIView?, _ tapped: (Emote) -> ViewerReactions?) {
        hideHint()
        guard let now = tapped(emote) else { return }
        gave(emote, now, on: tile)
        showHint(for: emote, on: tile)
    }

    /// `emote` given `times`, by a long press or by VoiceOver.
    private func `repeat`(_ emote: Emote, times: Int, on tile: UIView?) {
        guard isPresented, !isClosing, times != given.times(emote.id), let now = onRepeat?(emote, times) else { return }
        gave(emote, now, on: tile)
    }

    /// The host's answer on the rail and in the library, a tick, and the pop
    /// when it gave.
    private func gave(_ emote: Emote, _ now: ViewerReactions, on tile: UIView?) {
        show(now)
        Haptics.play(.tick)
        guard now.times(emote.id) > 0 else { return }
        if emote.id != ViewerReactions.heartID { recents.record(emote) }
        if !reducesMotion() { tile?.layer.add(ReactionRailView.reactPop(), forKey: "react") }
    }

    /// The repeats of `emote` for VoiceOver: "Give twice", "Give three times".
    func repeatActions(of emote: Emote) -> [UIAccessibilityCustomAction] {
        guard onRepeat != nil else { return [] }
        return given.repeats(of: emote.id).filter { $0 != given.times(emote.id) }.map { times in
            UIAccessibilityCustomAction(name: "Give \(ViewerReactions.timesSpoken(times))") { [weak self] _ in
                self?.repeat(emote, times: times, on: nil)
                return true
            }
        }
    }

    // MARK: - The hint

    /// Says once, over the first emote given, that it can be held.
    private func showHint(for emote: Emote, on tile: UIView?) {
        guard let defaults = repeats.defaults, !defaults.bool(forKey: ReactionHoldHint.toldKey), onRepeat != nil,
              let tile, tile.window != nil, given.times(emote.id) == 1 else { return }
        let choices = given.repeats(of: emote.id)
        guard !choices.isEmpty else { return }
        defaults.set(true, forKey: ReactionHoldHint.toldKey)
        let bubble = ReactionHoldHint(choices)
        let square = square(of: tile)
        let frame = bubble.frame(over: square, in: bubbleRoom)
        bubble.arrive(in: front, at: frame, from: square, reducesMotion: motionReduced)
        repeats.hint = bubble
        repeats.hintTimer = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(ReactionHoldHint.duration))
            if !Task.isCancelled { self?.hideHint() }
        }
    }

    func hideHint(animated: Bool = true) {
        repeats.hintTimer?.cancel()
        repeats.hintTimer = nil
        repeats.hint?.leave(animated: animated, reducesMotion: motionReduced)
        repeats.hint = nil
    }

    #if DEBUG
    /// A long press at `point` (the bubble's space), slid to each of `ways`,
    /// then lifted, as the recogniser reports it. False: it is not the emotes'.
    /// Tests, the demo.
    @discardableResult
    public func debugHold(at point: CGPoint, slidTo ways: [CGPoint] = [], lifts: Bool = true) -> Bool {
        guard canHold(at: point) else { return false }
        holdChanged(.began, at: point)
        ways.forEach { holdChanged(.changed, at: $0) }
        if lifts { holdChanged(.ended, at: ways.last ?? point) }
        return true
    }

    /// The bubble a long press brought up, and the choice in it. Tests.
    public struct DebugRepeats {
        public let frame: CGRect, choices: [Int], chosen: Int?
    }
    public var debugRepeats: DebugRepeats? {
        repeats.press.map { press in
            DebugRepeats(
                frame: press.bar.frame, choices: press.choices, chosen: press.bar.choice.map { press.choices[$0] }
            )
        }
    }
    /// The hint on show. Tests.
    public var debugHint: String? { repeats.hint?.label.text }
    #endif
}
