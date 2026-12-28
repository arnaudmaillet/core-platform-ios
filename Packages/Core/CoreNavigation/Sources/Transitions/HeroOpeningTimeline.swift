import CoreGraphics
import Foundation

#if DEBUG

/// One hero opening, cut into steps that touch: from the finger's lift to the
/// first frame where the card has moved (#3206). Free of UIKit, so its
/// arithmetic is tested on its own; `HeroOpeningSplit` fills it.
struct HeroOpeningTimeline {
    /// What the time up to a mark was spent on, in the order an opening meets
    /// them. A step met twice adds up; one never met is not printed.
    enum Step: String, CaseIterable {
        /// The lift's own timestamp → `sendEvent`.
        case delivery
        /// `sendEvent` → the first line of the app's code: the recognizers.
        case tap
        /// The presenter's own look-ups, before it asks for a reader.
        case lookup
        /// The reader and its view model made and seeded, its view aside.
        case reader
        /// The reader's `viewDidLoad`.
        case view
        /// The source, the session, the grab.
        case wiring
        /// The screen's bars sent away before the push (the map).
        case bars
        /// The call to `pushViewController`.
        case push
        /// The push returned → Core Animation's commit begins: the rest of
        /// the tap's turn.
        case turn
        /// → the flight asked for: UIKit starts the transition.
        case start
        /// The reader's first layout in the flight's container.
        case layout
        /// The card, its chrome's layout, the pose, the animator.
        case flight
        /// The flight handed over → the commit's layouts done: the
        /// navigation bar's items, their glass, the rest of UIKit's push.
        case uikit
        /// Core Animation's commit past its layouts: the first drawing, the
        /// tree sent to the render server.
        case commit
        /// The commit done → the display shows it.
        case frame
        /// Shown → the first frame where the card has left its mark.
        case still
    }

    /// The finger's lift, on the `CACurrentMediaTime` clock.
    let lift: TimeInterval
    private(set) var last: TimeInterval
    private(set) var spent: [Step: TimeInterval] = [:]

    init(lift: TimeInterval) {
        self.lift = lift
        last = lift
    }

    /// Everything since the last mark went to `step`.
    mutating func reach(_ step: Step, at time: TimeInterval) {
        let time = max(time, last)
        spent[step, default: 0] += time - last
        last = time
    }

    /// The lift to the last mark: the sum of the steps, by construction.
    var total: TimeInterval { last - lift }

    /// `layout 38.2 + flight 14.9 + …`, in the steps' order.
    var steps: String {
        Step.allCases.compactMap { step in
            spent[step].map { "\(step.rawValue) \(Self.ms($0))" }
        }.joined(separator: " + ")
    }

    static func ms(_ seconds: TimeInterval) -> String { String(format: "%.1f", seconds * 1000) }

    /// The first refresh, from `shown` on, where a card flying from `start` to
    /// `end` has moved by `threshold` points or more: what the display shows,
    /// whatever the main thread does meanwhile. Nil when the travel never
    /// reaches the threshold.
    static func firstMovingFrame(
        shown: TimeInterval, period: TimeInterval, begin: TimeInterval,
        from start: CGRect, to end: CGRect, duration: TimeInterval, threshold: CGFloat = 1,
        curve: (CGPoint, CGPoint) = HeroTiming.curve
    ) -> TimeInterval? {
        guard period > 0, duration > 0 else { return nil }
        let travel = displacement(from: start, to: end)
        var frame = shown
        while frame < begin + duration + period {
            if progress(at: frame, begin: begin, duration: duration, curve: curve) * travel >= threshold { return frame }
            frame += period
        }
        return nil
    }

    /// The share of its travel a card has covered at `time`.
    static func progress(
        at time: TimeInterval, begin: TimeInterval, duration: TimeInterval,
        curve: (CGPoint, CGPoint) = HeroTiming.curve
    ) -> CGFloat {
        HeroTiming.progress(atTime: CGFloat(min(max((time - begin) / duration, 0), 1)), curve: curve)
    }

    /// How far the edge that travels most travels.
    static func displacement(from start: CGRect, to end: CGRect) -> CGFloat {
        [end.minX - start.minX, end.maxX - start.maxX, end.minY - start.minY, end.maxY - start.maxY]
            .map(abs).max() ?? 0
    }
}

#endif
