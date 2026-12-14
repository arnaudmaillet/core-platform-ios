import Foundation

/// Where a point is, in words: its neighbourhood and its city (#2927), as
/// the area naming answers (`MapAreaNaming`).
struct MapArea: Equatable, Sendable {
    let neighbourhood: String?
    let city: String?
}

/// Seams, not walls (#2927, `-map-mvp`): a short place title when the reader
/// moves into a new neighbourhood or city (#2926) — never a count, a
/// superlative or an urge, never a tap. Pure.
enum MapSeam {
    /// The reader's title on the first post from `to` after one from `from`,
    /// `metres` apart: "→ Lyon" into another city, "→ Montmartre · 600 m"
    /// into another neighbourhood; nil in the same one, or unknown.
    static func readerTitle(from: MapArea?, to: MapArea?, metres: Double) -> String? {
        guard let from, let to else { return nil }
        if let city = to.city, let before = from.city, city != before { return "→ " + city }
        if let place = to.neighbourhood, place != from.neighbourhood {
            return "→ " + place + " · " + distance(metres)
        }
        return nil
    }

    /// A distance as the title says it: "600 m" (to 100 m), "1.2 km", "12 km".
    static func distance(_ metres: Double) -> String {
        if metres < 950 { return "\(max(100, Int((metres / 100).rounded()) * 100)) m" }
        let kilometres = metres / 1000
        if kilometres < 9.95 { return String(format: "%.1f km", kilometres) }
        return "\(Int(kilometres.rounded())) km"
    }
}

/// At most one title every 5 s, and of several due meanwhile the last only
/// (#2927). One per stage: the map's, a reader's. Pure.
struct MapSeamClock: Equatable {
    /// The least time between two titles.
    static let interval: TimeInterval = 5

    private(set) var lastShown: Date?
    /// The title waiting for the next window: the last one offered.
    private(set) var pending: String?

    enum Decision: Equatable {
        /// Show it now.
        case show
        /// Kept, the last one only, for the window opening then.
        case wait(until: Date)
    }

    mutating func offer(_ title: String, now: Date) -> Decision {
        if let last = lastShown, now.timeIntervalSince(last) < Self.interval {
            pending = title
            return .wait(until: last.addingTimeInterval(Self.interval))
        }
        lastShown = now
        pending = nil
        return .show
    }

    /// The title waiting, once its window has opened: shown now.
    mutating func due(now: Date) -> String? {
        guard let title = pending, let last = lastShown, now.timeIntervalSince(last) >= Self.interval else {
            return nil
        }
        lastShown = now
        pending = nil
        return title
    }

    /// The title waiting is no longer true (the viewer moved on).
    mutating func withdraw() {
        pending = nil
    }
}
