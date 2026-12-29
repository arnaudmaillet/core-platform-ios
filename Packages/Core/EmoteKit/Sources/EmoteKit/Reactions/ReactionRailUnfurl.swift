import CoreGraphics
import DesignSystem
import Foundation

/// The rail's timeline (#3077), measured on the owner's Telegram recording
/// (2026-12-21, 60 fps), from the moment the long press is recognised —
/// brought onto the rail's one pace (#3088, `ReactionPace`: settled in
/// the opening's 0.2 s, no lead-in, no bounce but the emotes' pop).
///
/// | Telegram | Here |
/// |---|---|
/// | +0.10 s: a 45 pt circle at its tail | at once (`capsuleDelay`), under the pressed ♥ (#3215: no tail) |
/// | the capsule widens from there to both ends in ~0.19 s, critically damped (its width matches a spring of 0.2 s response within 0.05 at every frame) | the pace's spring (`capsuleResponse`) |
/// | each emote pops as the widening edge reaches it, the nearest first, ~0.03 s to show | `popDelays`, `popResponse` |
/// | the chevron last, ~0.15 s after the circle | `expandLag` |
/// | settled ~0.30 s after the press | settled in 0.2 s, the last pop's tail aside |
///
/// Reduce Motion: none of it; the rail fades in with the presence.
public enum ReactionRailUnfurl {
    public static let capsuleDelay: TimeInterval = 0.01
    public static var capsuleResponse: TimeInterval { ReactionPace.openResponse }
    /// An emote's pop: from a fifth of its size to it, a little overshoot,
    /// near full within ~0.06 s (filmed: small, then whole two frames on).
    public static let popResponse: TimeInterval = 0.12
    public static let popBounce: CGFloat = 0.25
    public static let popFromScale: CGFloat = 0.2
    /// An emote's count and tint, fading in with its pop.
    public static var countFade: TimeInterval { MotionPace.duration(of: .feedback, .arriving) }
    /// The chevron never before the last emote, and this after it.
    public static let expandLag: TimeInterval = 0.03
    /// A tap's pop (`ComposerReactionRail`'s, the issue): 1 → 1.35 → 0.92 → 1.
    public static let reactPopValues: [CGFloat] = [1, 1.35, 0.92, 1]
    public static let reactPopKeyTimes: [Double] = [0, 0.35, 0.7, 1]
    public static let reactPopDuration: TimeInterval = 0.32
    /// After a tap, the rail closes once the pop has peaked and settled.
    public static let reactCloseDelay: TimeInterval = 0.24

    /// A critically damped spring's progress (0…1) `time` seconds in, for a
    /// response of `response` seconds (Core Animation's perceptual duration
    /// with no bounce: ω = 2π / response).
    public static func progress(at time: TimeInterval, response: TimeInterval) -> Double {
        guard time > 0 else { return 0 }
        let omega = 2 * Double.pi / response
        let phase = omega * time
        return 1 - (1 + phase) * exp(-phase)
    }

    /// When the spring reaches `fraction` of its travel (the inverse of
    /// `progress`), by bisection.
    public static func time(toReach fraction: Double, response: TimeInterval) -> TimeInterval {
        guard fraction > 0 else { return 0 }
        guard fraction < 1 else { return response * 2 }
        var low: TimeInterval = 0
        var high: TimeInterval = response * 2
        for _ in 0..<40 {
            let mid = (low + high) / 2
            if progress(at: mid, response: response) < fraction { low = mid } else { high = mid }
        }
        return high
    }

    /// The capsule's frame at the start: a circle of its height round `origin`,
    /// in the capsule's own space.
    public static func startCapsule(width: CGFloat, height: CGFloat, origin: CGFloat) -> CGRect {
        let minX = min(max(origin - height / 2, 0), max(0, width - height))
        return CGRect(x: minX, y: 0, width: min(height, width), height: height)
    }

    /// How far (0…1) the capsule must have widened for its edge to reach
    /// `x` (capsule space): 0 inside the start circle.
    public static func reach(ofX x: CGFloat, width: CGFloat, height: CGFloat, origin: CGFloat) -> Double {
        let start = startCapsule(width: width, height: height, origin: origin)
        if x < start.minX, start.minX > 0 { return Double((start.minX - x) / start.minX) }
        if x > start.maxX, width > start.maxX { return Double((x - start.maxX) / (width - start.maxX)) }
        return 0
    }

    /// Each slot's pop delay, from the capsule's start: when its widening
    /// edge reaches the slot's centre — the chevron (the last slot when
    /// shown) never before the last emote, and `expandLag` after it.
    public static func popDelays(layout: ReactionRailLayout, origin: CGFloat) -> [TimeInterval] {
        let size = layout.size
        var delays = (0..<layout.slotCount).map { index -> TimeInterval in
            let fraction = reach(ofX: layout.slotCentreX(index), width: size.width, height: size.height, origin: origin)
            return time(toReach: fraction, response: capsuleResponse)
        }
        if layout.showsExpand, let last = delays.indices.last {
            let lastEmote = delays.dropLast().max() ?? 0
            delays[last] = max(delays[last], lastEmote + expandLag)
        }
        return delays
    }
}
