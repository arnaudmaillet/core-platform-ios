// ⚠️ THE WHOLE FILE: DEBUG only — the map's debug overlay (#2981).
#if DEBUG
import Foundation

/// One thing the map did, with when (#2981): a step, a rewind, a pass, a
/// pick, a camera move…
struct MapDebugEvent: Equatable, Sendable {
    enum Kind: String, Sendable {
        /// A step: new, back or forward on the trail, a reach, the rotor.
        case step
        /// A swipe released short: the faces rewound.
        case rewind
        /// A swipe that did nothing, and why.
        case cancel
        /// Nothing that way within reach: the map asks farther; or nothing
        /// at all: the rebound.
        case reach
        /// The map went free, or snapped again.
        case mode
        /// A placement pass landed: its churn.
        case pass
        /// The three changed.
        case pick
        /// The three's latch held a pick back, or reset.
        case latch
        /// A camera move began (its cause) or rested.
        case camera
        /// The freeze went on or off.
        case freeze
    }

    let time: Date
    let kind: Kind
    let text: String

    init(time: Date = Date(), kind: Kind, text: String) {
        self.time = time
        self.kind = kind
        self.text = text
    }
}

/// The last events, oldest dropped first (#2981): a ring of `capacity`.
struct MapDebugEventLog: Equatable, Sendable {
    let capacity: Int
    private var ring: [MapDebugEvent] = []
    /// Where the next event goes once the ring is full.
    private var next = 0

    init(capacity: Int = 2_000) {
        self.capacity = max(1, capacity)
    }

    mutating func append(_ event: MapDebugEvent) {
        if ring.count < capacity {
            ring.append(event)
        } else {
            ring[next] = event
            next = (next + 1) % capacity
        }
    }

    /// The events kept, oldest first.
    var events: [MapDebugEvent] {
        ring.count < capacity ? ring : Array(ring[next...] + ring[..<next])
    }

    /// The last `count`, oldest first.
    func last(_ count: Int) -> [MapDebugEvent] { Array(events.suffix(count)) }

    mutating func clear() {
        ring.removeAll()
        next = 0
    }

    /// The log as a text file to send with a screen recording: a header,
    /// then one event a line — its wall-clock time (to the recording's
    /// clock), seconds since the first event, its kind, what happened.
    func export(at now: Date = Date(), timeZone: TimeZone = .current) -> String {
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.timeZone = timeZone
        clock.dateFormat = "HH:mm:ss.SSS"
        let stamp = ISO8601DateFormatter()
        stamp.timeZone = timeZone
        let kept = events
        var lines = [
            "# Map debug log (#2981), exported \(stamp.string(from: now))",
            "# \(kept.count) events, the last \(capacity) at most; time zone \(timeZone.identifier)",
            "# time\tsince first (s)\tkind\twhat happened",
        ]
        let first = kept.first?.time
        for event in kept {
            let since = first.map { event.time.timeIntervalSince($0) } ?? 0
            lines.append("\(clock.string(from: event.time))\t\(String(format: "%.3f", since))\t\(event.kind.rawValue)\t\(event.text)")
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
#endif
