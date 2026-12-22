import UIKit

/// The rail's entrance (#3077), Telegram's frame by frame
/// (`ReactionRailUnfurl` has the measures): the small circle, then the large
/// one, then the capsule unfurling from the tail to both ends, each emote
/// popping as the widening edge reaches it, the chevron last.
///
/// Core Animation runs it, off the main thread: every layer already stands
/// where it ends, and each animation brings it from its start, held there
/// (`fillMode = .backwards`) until its own moment.
extension ReactionRailView {
    /// Plays the entrance now; under Reduce Motion, nothing but the glass
    /// materialising at once: the overlay fades the rail in with its
    /// presence.
    public func playUnfurl(reducesMotion: Bool) {
        layoutIfNeeded()
        dematerialiseExpandGlass()
        guard !reducesMotion else {
            materialiseExpandGlass(after: 0)
            return
        }
        let now = layer.convertTime(CACurrentMediaTime(), from: nil)
        unfurlCapsule(at: now + ReactionRailUnfurl.capsuleDelay)
        unfurlTail(now: now)
        popSlots(from: now + ReactionRailUnfurl.capsuleDelay)
    }

    /// The capsule: a circle of its height on the tail, appearing at once,
    /// widening to both ends on a critically damped spring.
    private func unfurlCapsule(at begin: CFTimeInterval) {
        let capsule = capsuleFrame
        let start = ReactionRailUnfurl.startCapsule(width: capsule.width, height: capsule.height, tailX: tailX)
        let response = ReactionRailUnfurl.capsuleResponse
        for shape in [capsuleMask, contentMask] {
            shape.add(
                Self.spring("bounds.size.width", from: start.width, to: capsule.width, at: begin, response: response),
                forKey: "unfurl.width"
            )
            shape.add(
                Self.spring("position.x", from: start.midX, to: capsule.midX, at: begin, response: response),
                forKey: "unfurl.x"
            )
            shape.add(Self.appear(at: begin), forKey: "unfurl.appear")
        }
        shadowCapsule.add(
            Self.spring(
                "shadowPath", from: ReactionRailShape.capsule(start), to: ReactionRailShape.capsule(capsule),
                at: begin, response: response
            ),
            forKey: "unfurl.shadow"
        )
        shadowCapsule.add(Self.appear(at: begin), forKey: "unfurl.appear")
    }

    /// The tail's two circles, the small one first, each from a point.
    private func unfurlTail(now: CFTimeInterval) {
        let steps: [(CALayer, TimeInterval)] = [
            (dotMask, ReactionRailUnfurl.smallTailDelay), (shadowDot, ReactionRailUnfurl.smallTailDelay),
            (webMask, ReactionRailUnfurl.largeTailDelay), (shadowWeb, ReactionRailUnfurl.largeTailDelay),
        ]
        for (shape, delay) in steps {
            shape.add(
                Self.spring(
                    "transform.scale", from: 0.01, to: 1, at: now + delay,
                    response: ReactionRailUnfurl.tailResponse
                ),
                forKey: "unfurl.tail"
            )
        }
    }

    /// Each emote pops from a point as the edge reaches it, its count and
    /// tint fading in with it; the chevron last: its glass button
    /// materialises, its glyph with it (#3088).
    private func popSlots(from begin: CFTimeInterval) {
        let delays = ReactionRailUnfurl.popDelays(layout: layout, tailX: tailX)
        for (index, slot) in slots.enumerated() where delays.indices.contains(index) {
            let start = begin + delays[index]
            slot.tile.layer.add(Self.pop(at: start), forKey: "unfurl.pop")
            slot.tile.layer.add(Self.appear(at: start), forKey: "unfurl.appear")
            for faded in [slot.countLabel.layer, slot.mine.layer] {
                faded.add(Self.appear(at: start, duration: 0.12), forKey: "unfurl.appear")
            }
        }
        guard layout.showsExpand, let last = delays.last else { return }
        let now = layer.convertTime(CACurrentMediaTime(), from: nil)
        materialiseExpandGlass(after: begin + last - now)
    }

    /// The chevron's glass button materialises `delay` s from now, its glyph
    /// with it: the system's own appearance for a glass configuration set
    /// inside an animation block (`AuthorFollowGlassButton`, #2948).
    ///
    /// ⚠️ THE BLOCK RUNS AT THE MOMENT, WITH NO DELAY OF ITS OWN (filmed,
    /// PLATFORM_TRAPS): a glass effect set in a delayed animation — a
    /// `UIView.animate` delay, a property animator started after a delay —
    /// shows at once, a flat grey disc past the still-widening capsule, and
    /// only forms at the delay's end. So the main queue calls the block at
    /// the chevron's moment (7 ms late in the simulator at the open, filmed;
    /// a late main thread only makes the chevron late, never wrong).
    func materialiseExpandGlass(after delay: TimeInterval) {
        pendingGlassChange?.cancel()
        pendingGlassChange = nil
        guard delay > 0 else { return materialiseExpandGlassNow() }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.pendingGlassChange = nil
                self?.materialiseExpandGlassNow()
            }
        }
        pendingGlassChange = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func materialiseExpandGlassNow() {
        guard window != nil, layout.showsExpand, !expandBubble.isHidden, !expandWearsGlass else { return }
        expandWearsGlass = true
        UIView.animate(
            withDuration: ReactionRailUnfurl.glassDuration, delay: 0, options: [.curveEaseOut, .allowUserInteraction]
        ) {
            self.expandButton.configuration = Self.expandFace(glass: true)
            self.expandButton.layoutIfNeeded()
        }
    }

    /// The glass gone at once, and a materialising on its way called off,
    /// for its next materialising.
    func dematerialiseExpandGlass() {
        pendingGlassChange?.cancel()
        pendingGlassChange = nil
        guard expandWearsGlass else { return }
        expandWearsGlass = false
        UIView.performWithoutAnimation {
            self.expandButton.configuration = Self.expandFace(glass: false)
            self.expandButton.layoutIfNeeded()
        }
    }

    private static func pop(at begin: CFTimeInterval) -> CASpringAnimation {
        spring(
            "transform.scale", from: ReactionRailUnfurl.popFromScale, to: 1, at: begin,
            response: ReactionRailUnfurl.popResponse, bounce: ReactionRailUnfurl.popBounce
        )
    }

    /// A spring from `from` to `to` starting at `begin` (layer time), held
    /// at `from` until then.
    static func spring(
        _ keyPath: String, from: Any, to: Any, at begin: CFTimeInterval, response: TimeInterval, bounce: CGFloat = 0
    ) -> CASpringAnimation {
        let spring = CASpringAnimation(perceptualDuration: response, bounce: bounce)
        spring.keyPath = keyPath
        spring.fromValue = from
        spring.toValue = to
        spring.beginTime = begin
        spring.duration = spring.settlingDuration
        spring.fillMode = .backwards
        return spring
    }

    /// A tap's pop (`ComposerReactionRail`'s): 1 → 1.35 → 0.92 → 1 over
    /// 0.32 s — on the rail and in the panel (#3078).
    static func reactPop() -> CAKeyframeAnimation {
        let pop = CAKeyframeAnimation(keyPath: "transform.scale")
        pop.values = ReactionRailUnfurl.reactPopValues
        pop.keyTimes = ReactionRailUnfurl.reactPopKeyTimes.map { NSNumber(value: $0) }
        pop.duration = ReactionRailUnfurl.reactPopDuration
        return pop
    }

    /// Hidden until `begin`, then shown over `duration`.
    static func appear(at begin: CFTimeInterval, duration: TimeInterval = 0.03) -> CABasicAnimation {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.beginTime = begin
        fade.duration = duration
        fade.fillMode = .backwards
        return fade
    }
}
