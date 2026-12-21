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
    /// Plays the entrance now; under Reduce Motion, a fade only.
    public func playUnfurl(reducesMotion: Bool) {
        layoutIfNeeded()
        guard !reducesMotion else {
            alpha = 0
            UIView.animate(withDuration: ReactionRailUnfurl.fadeDuration, delay: 0, options: [.curveEaseOut]) {
                self.alpha = 1
            }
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
                    response: ReactionRailUnfurl.tailResponse, bounce: 0.25
                ),
                forKey: "unfurl.tail"
            )
        }
    }

    /// Each emote pops from a point as the edge reaches it, its count and
    /// tint fading in with it; the chevron last.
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
        expandButton.layer.add(Self.pop(at: begin + last), forKey: "unfurl.pop")
        expandButton.layer.add(Self.appear(at: begin + last), forKey: "unfurl.appear")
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
