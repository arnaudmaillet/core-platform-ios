import UIKit

/// The rail's entrance (#3077; `ReactionRailUnfurl` has the measures): the
/// capsule unfurling from the pressed ♥ to both ends, each emote popping as
/// the widening edge reaches it, the arrow last.
///
/// Core Animation runs it, off the main thread: every layer already stands
/// where it ends, and each animation brings it from its start, held there
/// (`fillMode = .backwards`) until its own moment.
extension ReactionRailView {
    /// Plays the entrance now from `origin` along the rail — nothing under
    /// Reduce Motion: the overlay fades the rail in with its presence.
    /// Returns when the arrow's moment comes, seconds from now.
    @discardableResult
    public func playUnfurl(from origin: CGFloat, reducesMotion: Bool) -> TimeInterval {
        layoutIfNeeded()
        guard !reducesMotion else { return 0 }
        let now = layer.convertTime(clock(), from: nil)
        let begin = now + ReactionRailUnfurl.capsuleDelay
        unfurlCapsule(at: begin, from: origin)
        return ReactionRailUnfurl.capsuleDelay + popSlots(from: begin, origin: origin)
    }

    /// The capsule: a circle of its height round `origin`, appearing at once,
    /// widening to both ends on a critically damped spring.
    private func unfurlCapsule(at begin: CFTimeInterval, from origin: CGFloat) {
        let start = ReactionRailUnfurl.startCapsule(width: bounds.width, height: bounds.height, origin: origin)
        let response = ReactionRailUnfurl.capsuleResponse
        for shape in [platterMask, contentMask] {
            shape.add(
                Self.spring("bounds.size.width", from: start.width, to: bounds.width, at: begin, response: response),
                forKey: "unfurl.width"
            )
            shape.add(
                Self.spring("position.x", from: start.midX, to: bounds.midX, at: begin, response: response),
                forKey: "unfurl.x"
            )
            shape.add(Self.appear(at: begin), forKey: "unfurl.appear")
        }
        shadowCapsule.add(
            Self.spring(
                "shadowPath", from: ReactionRailShape.capsule(start), to: ReactionRailShape.capsule(bounds),
                at: begin, response: response
            ),
            forKey: "unfurl.shadow"
        )
        shadowCapsule.add(Self.appear(at: begin), forKey: "unfurl.appear")
    }

    /// Each emote pops from a point as the edge reaches it, its count and
    /// tint fading in with it; returns the arrow's own delay, the last.
    private func popSlots(from begin: CFTimeInterval, origin: CGFloat) -> TimeInterval {
        let delays = ReactionRailUnfurl.popDelays(layout: layout, origin: origin)
        for (index, slot) in slots.enumerated() where delays.indices.contains(index) {
            let start = begin + delays[index]
            slot.tile.layer.add(Self.pop(at: start), forKey: "unfurl.pop")
            slot.tile.layer.add(Self.appear(at: start), forKey: "unfurl.appear")
            for faded in [slot.countLabel.layer, slot.mine.layer] {
                faded.add(Self.appear(at: start, duration: ReactionRailUnfurl.countFade), forKey: "unfurl.appear")
            }
        }
        return delays.last ?? 0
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
