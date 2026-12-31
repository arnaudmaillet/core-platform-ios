/// The markers whose bitmap must be drawn again, drawn a few per frame
/// (#2612): never a batch.
///
/// ⚠️ ONE REDRAW IS CHEAP, ALL OF THEM AT ONCE IS A STALL. Drawing a marker
/// from its card and handing it to Mapbox costs ~1.2 ms on the owner's phone
/// (the spike, #2609), but 97 covers landing in one turn made one 160 ms
/// frame. So the markers queue, in the order they asked, each once, and each
/// frame draws at most `budget` of them (≈ 4 ms).
struct MapMarkerRedrawQueue: Equatable {
    /// Markers drawn per frame at most (the spike: 3–4).
    static let defaultBudget = 3

    let budget: Int
    /// Waiting, oldest first; each once.
    private(set) var pending: [String] = []
    /// The same, to look one up (#3128): with a view's worth of markers
    /// waiting, a search of the line per arrival grew with their square.
    private var waiting: Set<String> = []

    init(budget: Int = defaultBudget) {
        self.budget = max(1, budget)
    }

    var isEmpty: Bool { pending.isEmpty }

    /// `id` asks to be drawn; a marker already waiting keeps its place.
    mutating func enqueue(_ id: String) {
        guard waiting.insert(id).inserted else { return }
        pending.append(id)
    }

    /// `ids` left the map: nothing to draw.
    mutating func remove(_ ids: Set<String>) {
        guard !waiting.isDisjoint(with: ids) else { return }
        waiting.subtract(ids)
        pending.removeAll { ids.contains($0) }
    }

    /// This frame's markers, oldest first, taken off the queue: `most` of
    /// them when the frame has other work (nil: the budget).
    mutating func nextBatch(most: Int? = nil) -> [String] {
        let batch = Array(pending.prefix(min(budget, most ?? budget)))
        pending.removeFirst(batch.count)
        waiting.subtract(batch)
        return batch
    }
}
