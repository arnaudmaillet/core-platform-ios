import Foundation

/// A pick waiting for the map to rest: it runs `settleDelay` after it is
/// scheduled, once — unless the map moves first (`cancel()`) or
/// it is scheduled again, which starts the wait over.
@MainActor
final class MapRestPick {
    /// Runs `work` after `delay`; injected by the tests, which fire it by hand.
    typealias Scheduler = @MainActor (_ delay: TimeInterval, _ work: DispatchWorkItem) -> Void

    /// How long the map rests before a pick runs. Short (the owner,
    /// 2026-11-09: 0.35 s felt late): enough to let a pinch's pauses go by,
    /// not enough to be seen waiting. The faces' top three wait it (#2637).
    static let settleDelay: TimeInterval = 0.15

    let delay: TimeInterval
    private let scheduler: Scheduler
    private var work: DispatchWorkItem?

    init(
        delay: TimeInterval = MapRestPick.settleDelay,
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
