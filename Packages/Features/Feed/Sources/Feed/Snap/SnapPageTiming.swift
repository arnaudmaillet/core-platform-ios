import QuartzCore

/// How long a page of the reader takes to settle, and on what curve (#3141):
/// the ONE place that answers, for every page the reader settles itself — a
/// media page, a text page, a media page with its comments open. (UIKit keeps
/// the pager's moves with no finger: VoiceOver's scroll, the hold moving on.)
///
/// ⚠️ NO CALLER HAS A DURATION. `SnapPagerSettle.run` takes what let the page
/// go (`Release`) and asks here. The text page's drive used to own 0.35 s of
/// its own while a media page landed in 0.15–0.2 s, and a text page the pager
/// itself moved (one showing its stand-in, #2855) landed in 0.2 s too: one
/// gesture, two speeds.
///
/// One rule and one curve, for a text page and a media page alike: a burst,
/// then a brake (`burst(velocity:distance:)`), the owner's choice on the
/// device next to the older landings (2026-12-24).
struct SnapPageTiming {
    let duration: TimeInterval
    let curve: SnapPagerSettle.Curve
    /// The frame rate asked of the display while the settle runs; nil: the
    /// display's own choice.
    let frameRate: CAFrameRateRange?

    /// What lets a page go.
    enum Release: Equatable {
        /// A finger, on the pager or on a text page's drive, at `velocity`:
        /// UIKit's release unit, points per millisecond, positive toward the
        /// next page. 0 for a turn with none — VoiceOver's, the hold's.
        case finger(velocity: CGFloat)
        /// A text page's turn under Reduce Motion (#2844).
        case reducedTurn
    }

    /// The settle of a page let go at `offset` for the page at `target`. Pure.
    static func settle(_ release: Release, from offset: CGFloat, to target: CGFloat) -> SnapPageTiming {
        switch release {
        case .reducedTurn:
            SnapPageTiming(duration: 0.25, curve: .easeInOut, frameRate: nil)
        case let .finger(velocity):
            burst(velocity: target > offset ? velocity : -velocity, distance: abs(target - offset))
        }
    }

    // MARK: - The burst, then the brake

    /// A settle from a finger at rest, and the one a hard flick tends to.
    static let gentlestDuration: TimeInterval = 0.26
    static let fastestDuration: TimeInterval = 0.15
    /// How soon the finger's speed shortens the settle, in points per
    /// millisecond: a normal flick (1.5) takes 0.17 s.
    static let speedScale: CGFloat = 0.9
    /// The brake over the whole settle: past the burst, each 1/60 s of a
    /// normal flick moves about a third less than the one before.
    static let brake: CGFloat = 5.5

    /// The burst: the page leaves at the finger's speed, is at its fastest
    /// two or three frames later, then brakes onto the page. `velocity` is the
    /// release's toward the page; away from it counts as rest. Pure.
    ///
    /// ⚠️ THE FINGER'S SPEED IS THE FLOOR. Close to the page, a fast finger
    /// would have to slow down to fill the duration: the settle is then as
    /// long as its brake alone needs (`brake * distance / speed`), so the page
    /// never leaves slower than the finger, and never passes its place.
    static func burst(velocity: CGFloat, distance: CGFloat) -> SnapPageTiming {
        let speed = max(velocity, 0)
        let quickness = exp(-Double(speed / speedScale))
        var duration = fastestDuration + (gentlestDuration - fastestDuration) * quickness
        if speed > 0 { duration = min(duration, Double(brake * distance / speed) / 1000) }
        let start = distance > 0 ? speed * 1000 * CGFloat(duration) / distance : 0
        return SnapPageTiming(
            duration: duration, curve: .burst(brake: brake, start: min(start, brake)), frameRate: movingRate
        )
    }

    /// Up to 120 Hz, asked only while the page moves: the link that carries it
    /// is made at the release and gone at the landing.
    static let movingRate = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
}
