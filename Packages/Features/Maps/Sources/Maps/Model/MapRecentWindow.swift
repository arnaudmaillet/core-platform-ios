import Foundation

/// The map shows recent posts only (#2980, the owner 2026-12-16: « pour
/// #2980 on part sur 48h »): the posts published within `length` of the
/// visit's opening — "what is happening around me now", Snap Map's model —
/// in place of sizing faces by their age (#2938's point 5, removed). Age
/// never sets a size: a face's size means importance only.
///
/// - **A floor for quiet areas.** A view holding fewer than `floor` posts
///   inside the window asks again further back, step by step (`widenings`),
///   until it does or the last step is reached: never an empty map where
///   posts exist. A busy view never widens.
/// - **In a country view, each country has its own floor** (#3238,
///   `MapRecentWindow+Countries`): what one shows never depends on which
///   others the map frames.
/// - **Two clocks** (#2938's rule 7). The window's edge is set ONCE, at the
///   visit's opening (`openedAt`): a post that crosses it while the viewer
///   looks stays till the next opening. Nothing appears, leaves or resizes
///   because time passed.
/// - **The server's filtering** (backend#1010). `geo_discovery.v1
///   .QueryTileRequest` has no period field yet, and the contracts pin is
///   not bumped for one: the period rides the `headerName` request header,
///   the map filter's Phase-1 channel (`MapFilter.headerName`). The mock
///   honours it (`MockGeoDiscoveryService`); the fleet ignores it until
///   backend#1010 lands, and answers as today. The widening is decided here,
///   in one seam (`answer`), where backend#1010 may later take it over.
///
/// Tunables: `length` (the owner's 48 h), `widenings` and `floor`, to be
/// tuned on the device in a busy and a quiet area. Pure.
public struct MapRecentWindow: Equatable, Sendable {
    /// The window: how long before the visit's opening a post may have
    /// been published to show. The owner's choice, 2026-12-16.
    public static let length: TimeInterval = 48 * 3600
    /// How far back a quiet view reaches, step by step, after `length`.
    public static let widenings: [TimeInterval] = [3 * 24 * 3600, 7 * 24 * 3600]
    /// The fewest posts a view holds before its window widens.
    public static let floor = 10
    /// The request header the period travels on: the earliest publication
    /// time, in milliseconds since 1970.
    public static let headerName = "x-map-since"

    /// Every period a view may be asked for, the window first.
    static var periods: [TimeInterval] { [length] + widenings }

    /// When the visit opened: the window's edge is measured from it.
    public let openedAt: Date
    /// Whether a quiet view asks further back. Off: the window alone, once.
    var widens = true
    /// Every period asked for at once, not one after the other: a glide's
    /// question has no time for three answers in a row (#3213).
    var asksTogether = false

    public init(openedAt: Date) {
        self.openedAt = openedAt
    }

    /// The earliest publication time shown at `step` of `periods`.
    func since(step: Int) -> Date {
        openedAt.addingTimeInterval(-Self.periods[min(max(step, 0), Self.periods.count - 1)])
    }

    /// `since` as the header carries it: whole milliseconds since 1970.
    static func wireValue(_ since: Date) -> String {
        String(Int64((since.timeIntervalSince1970 * 1000).rounded(.down)))
    }

    /// A view's answer: `fetch` asked for the posts since the window's edge,
    /// then, while it holds fewer than `floor`, since each widening's, till
    /// one does or the last; that answer, its `period` said.
    func answer(_ fetch: @escaping @Sendable (Date) async throws -> TileResult) async throws -> TileResult {
        if widens, asksTogether { return try await together(fetch) }
        var step = 0
        while true {
            var result = try await fetch(since(step: step))
            result.period = Self.periods[step]
            if !widens || result.pins.count >= Self.floor || step == Self.periods.count - 1 { return result }
            step += 1
        }
    }

    /// The same answer, every period asked for at once.
    private func together(_ fetch: @escaping @Sendable (Date) async throws -> TileResult) async throws -> TileResult {
        let steps = Self.periods.indices
        let answers = try await withThrowingTaskGroup(of: (Int, TileResult).self) { group in
            for step in steps {
                let since = self.since(step: step)
                group.addTask { (step, try await fetch(since)) }
            }
            var answers: [Int: TileResult] = [:]
            for try await (step, result) in group { answers[step] = result }
            return answers
        }
        let step = steps.first { (answers[$0]?.pins.count ?? 0) >= Self.floor } ?? steps.upperBound - 1
        var result = answers[step] ?? TileResult(pins: [], tileCount: 0)
        result.period = Self.periods[step]
        return result
    }
}
