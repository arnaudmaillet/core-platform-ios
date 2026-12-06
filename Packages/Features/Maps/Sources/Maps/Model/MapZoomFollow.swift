import Foundation

/// The faces keep up with the zoom (#2758): the knobs.
enum MapFollowConfig {
    /// The fewest seconds between two queries while the map moves: at most
    /// about three a second, the stale one cancelled (`MapsViewModel.query`).
    static let movingQueryInterval: TimeInterval = 0.3
    /// How many answers the map keeps in memory, per zoom band and area, for
    /// a level already seen to show at once.
    static let answerCacheSize = 24
}

extension MapViewport {
    /// Whether this viewport holds `other` whole (the wire's boxes never
    /// cross the antimeridian: `make` widens a wrapping box to the world).
    func covers(_ other: MapViewport) -> Bool {
        swLat <= other.swLat && swLng <= other.swLng && neLat >= other.neLat && neLng >= other.neLng
    }

    /// Whether an answer for this viewport answers `other`: the same server
    /// zoom band, and an area that holds it.
    func answers(_ other: MapViewport) -> Bool {
        zoomLevel == other.zoomLevel && covers(other)
    }
}

/// When the map asks for posts while it moves (#2758): whenever the camera
/// has moved enough to change the answer — a new server zoom band, or the
/// screen leaving the last area asked for — at most once per `interval`.
///
/// Before #2758 nothing was asked until the map rested, then 0.25 s more:
/// the new zoom's faces came 1.2–1.8 s after the fingers stopped.
struct MapMovingQueryPlan {
    let interval: TimeInterval
    /// The last viewport asked for, and when.
    private(set) var lastAsked: MapViewport?
    private var lastAskedAt: TimeInterval = -.infinity

    init(interval: TimeInterval = MapFollowConfig.movingQueryInterval) {
        self.interval = interval
    }

    /// The camera moved to `viewport` at `now`: whether to ask now. Noted as
    /// asked when it says so.
    mutating func shouldAskWhileMoving(_ viewport: MapViewport, now: TimeInterval) -> Bool {
        guard now - lastAskedAt >= interval else { return false }
        if let lastAsked, lastAsked.answers(viewport) { return false }
        noteAsked(viewport, at: now)
        return true
    }

    /// At rest on `viewport`: whether the last ask already answers it — the
    /// rest's query then goes at once, without the settle's wait.
    func answersAtRest(_ viewport: MapViewport) -> Bool {
        lastAsked?.answers(viewport) ?? false
    }

    /// A query went for `viewport` at `now` (the rest's, too).
    mutating func noteAsked(_ viewport: MapViewport, at now: TimeInterval) {
        lastAsked = viewport
        lastAskedAt = now
    }
}

/// The answers the map has had, per zoom band and area, newest first: a
/// zoom back out to a level already seen shows its faces at once, then the
/// query refreshes them (#2758).
struct MapAnswerCache {
    let capacity: Int
    private(set) var entries: [(viewport: MapViewport, pins: [MapPin])] = []

    init(capacity: Int = MapFollowConfig.answerCacheSize) {
        self.capacity = capacity
    }

    /// The newest answer that answers `viewport`, if any.
    func pins(for viewport: MapViewport) -> [MapPin]? {
        entries.first { $0.viewport.answers(viewport) }?.pins
    }

    /// Keeps `pins` as the answer for `viewport`; an answer it covers goes.
    mutating func record(_ pins: [MapPin], for viewport: MapViewport) {
        entries.removeAll { viewport.answers($0.viewport) }
        entries.insert((viewport, pins), at: 0)
        if entries.count > capacity { entries.removeLast(entries.count - capacity) }
    }

    mutating func removeAll() { entries.removeAll() }
}
