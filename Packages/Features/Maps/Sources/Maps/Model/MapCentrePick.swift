import CoreGraphics
import Foundation

/// The map's centre pick: which marker of a kind the map singles out once it
/// rests — the one nearest the open part's centre, a moment after the rest.
///
/// One rule for every pick, so they agree: the text bubble's marker (#2203)
/// and, on the calm map, the one media marker that plays (#2599). Each pick
/// keeps its own marker: one text marker, one media marker.
enum MapCentrePick {
    /// How much nearer another marker must be to take the pick from the one
    /// that has it, so two markers at almost the same distance do not take
    /// turns as the map drifts.
    static let give: CGFloat = 18
    /// How long the map rests before a pick runs. Short (the owner,
    /// 2026-11-09: 0.35 s felt late): enough to let a pinch's pauses go by,
    /// not enough to be seen waiting.
    static let settleDelay: TimeInterval = 0.15

    /// The candidate nearest `centre`, `current` keeping the pick unless
    /// another is nearer by more than `give`. Nil without candidates. Pure.
    static func pick<ID: Equatable>(
        candidates: [(id: ID, point: CGPoint)], centre: CGPoint, current: ID?, give: CGFloat = give
    ) -> ID? {
        func distance(_ point: CGPoint) -> CGFloat { hypot(point.x - centre.x, point.y - centre.y) }
        guard let best = candidates.min(by: { distance($0.point) < distance($1.point) }) else { return nil }
        if let current, let kept = candidates.first(where: { $0.id == current }),
           distance(kept.point) - give <= distance(best.point) {
            return current
        }
        return best.id
    }
}

/// A pick waiting for the map to rest: it runs `MapCentrePick.settleDelay`
/// after it is scheduled, once — unless the map moves first (`cancel()`) or
/// it is scheduled again, which starts the wait over.
@MainActor
final class MapRestPick {
    /// Runs `work` after `delay`; injected by the tests, which fire it by hand.
    typealias Scheduler = @MainActor (_ delay: TimeInterval, _ work: DispatchWorkItem) -> Void

    let delay: TimeInterval
    private let scheduler: Scheduler
    private var work: DispatchWorkItem?

    init(
        delay: TimeInterval = MapCentrePick.settleDelay,
        scheduler: @escaping Scheduler = { delay, work in
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    ) {
        self.delay = delay
        self.scheduler = scheduler
    }

    /// Whether a pick is waiting.
    var isPending: Bool { work != nil }

    /// `body` runs once the map has rested `delay`; a pick still waiting is
    /// dropped.
    func schedule(_ body: @escaping @MainActor () -> Void) {
        work?.cancel()
        // A cancelled item never runs, so a pick scheduled again drops the
        // one before it.
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            work = nil
            body()
        }
        work = item
        scheduler(delay, item)
    }

    /// The map moves: the pick waiting is dropped.
    func cancel() {
        work?.cancel()
        work = nil
    }
}
