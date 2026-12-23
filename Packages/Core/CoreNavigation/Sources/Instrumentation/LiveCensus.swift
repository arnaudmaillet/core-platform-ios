#if DEBUG || LOAD_SUITE
import Foundation

/// What the app holds alive now, by name (#3128): faces, atlas cells, decoded
/// stills, players, observers, display links. The load suite compares two
/// readings, the endurance journey logs one a minute, and the debug dashboard
/// shows them, all from here.
///
/// - **An owner says what it holds**: `watch(owner) { [name: count] }`, once,
///   where it is made. The census holds it weakly, so an owner let go leaves
///   the reading, and two owners of the same thing add up: a second map left
///   behind reads as `map.canvases` 2.
/// - **Counts only**, never a duration: a count is the same on a busy CI
///   machine as on a phone.
/// - A unit test reads its own owner's counts rather than this process-wide
///   list, which the suites running beside it share.
///
/// Built in Debug, and in a Release build made with `-D LOAD_SUITE` (the
/// endurance journey's, `dev/performance/README.md`). Never in the shipping
/// app.
@MainActor
public enum LiveCensus {
    private struct Entry {
        weak var owner: AnyObject?
        let id: ObjectIdentifier
        let read: @MainActor () -> [String: Int]?
    }

    private static var entries: [Entry] = []

    /// Counts `owner` from now on; again for the same owner: the newest way.
    public static func watch<Owner: AnyObject>(
        _ owner: Owner, _ counts: @escaping @MainActor (Owner) -> [String: Int]
    ) {
        let id = ObjectIdentifier(owner)
        entries.removeAll { $0.owner == nil || $0.id == id }
        entries.append(Entry(owner: owner, id: id, read: { [weak owner] in owner.map(counts) }))
    }

    /// Everything counted now, the owners' numbers added by name.
    public static func counts() -> [String: Int] {
        entries.removeAll { $0.owner == nil }
        var all: [String: Int] = [:]
        for entry in entries {
            all.merge(entry.read() ?? [:]) { $0 + $1 }
        }
        #if DEBUG
        // The hero's flight objects, counted where they are made.
        all.merge(ZoomDebugCensus.liveEntries()) { $0 + $1 }
        #endif
        return all
    }

    /// The names whose count changed from `start` to `now`, with both.
    /// Pure.
    public nonisolated static func changes(
        from start: [String: Int], to now: [String: Int]
    ) -> [(name: String, was: Int, isNow: Int)] {
        Set(start.keys).union(now.keys).sorted().compactMap { name in
            let was = start[name] ?? 0, isNow = now[name] ?? 0
            return was == isNow ? nil : (name, was, isNow)
        }
    }
}
#endif
