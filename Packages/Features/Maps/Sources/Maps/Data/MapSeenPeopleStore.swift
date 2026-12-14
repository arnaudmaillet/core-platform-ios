import CoreModels
import CoreStorage
import Foundation

/// Whether a person in the map's row has a map post the viewer hasn't seen
/// (#2813): their latest map post is newer than the last time the viewer
/// saw their posts. Pure.
///
/// ⚠️ A LOCAL STAND-IN, APPROXIMATE. The row has no endpoint yet; the need
/// ("for each person in the row, whether they have a map post the viewer
/// hasn't seen") is on arnaudmaillet/core-platform-backend#1000. Until it
/// lands, "seen" is what this device knows (`MapSeenPeopleStore`): the
/// viewer selected the person in the row, which shows every one of their
/// map posts. A post seen in the feed, on another device, or as the map's
/// heard face does not count — the history keeps post ids without their
/// author, and a map pin carries no author (`RadarPin`, Phase 1).
enum MapRowUnseen {
    static func hasUnseen(lastActive: Date?, seenAt: Date?) -> Bool {
        guard let lastActive else { return false }
        guard let seenAt else { return true }
        return lastActive > seenAt
    }

    /// The MVP's ring (#2922, `-map-mvp`): a map post new since the
    /// viewer's last visit (`lastVisit`), and not seen since — a person with
    /// nothing new wears none, however long ago they were seen.
    static func hasNew(lastActive: Date?, seenAt: Date?, lastVisit: Date) -> Bool {
        guard let lastActive else { return false }
        return lastActive > max(seenAt ?? .distantPast, lastVisit)
    }

    /// The first visit has no last one: the day before counts as new.
    static let firstVisitWindow: TimeInterval = 24 * 60 * 60
}

/// When the viewer last saw each person's map posts (#2813), on the device,
/// one list per profile (`StorageScope`, `MapFavoritesStore`'s rule): what
/// `MapRowUnseen` reads until backend#1000.
final class MapSeenPeopleStore: @unchecked Sendable {
    static let baseKey = "maps.seenPeople"
    /// The most people kept: the oldest seen go first.
    static let capacity = 500

    private let defaults: UserDefaults
    private let scope: StorageScope
    private let lock = NSLock()

    private var key: String { scope.profileKey(Self.baseKey, adoptingLegacyIn: defaults) }

    init(defaults: UserDefaults = .standard, scope: StorageScope) {
        self.defaults = defaults
        self.scope = scope
    }

    /// When `person`'s map posts were last seen, if ever.
    func seenAt(_ person: ProfileID) -> Date? {
        lock.withLock { read()[person.rawValue].map(Date.init(timeIntervalSince1970:)) }
    }

    /// `person`'s map posts are all seen as of `date`.
    func markSeen(_ person: ProfileID, at date: Date = Date()) {
        lock.withLock {
            var seen = read()
            seen[person.rawValue] = date.timeIntervalSince1970
            if seen.count > Self.capacity {
                for (id, _) in seen.sorted(by: { $0.value < $1.value }).prefix(seen.count - Self.capacity) {
                    seen[id] = nil
                }
            }
            defaults.set(seen, forKey: key)
        }
    }

    /// The map's visit starts (#2922, the MVP): when the last one started —
    /// what "new since your last visit" is measured from — and this one is
    /// kept for the next. No last visit: `MapRowUnseen.firstVisitWindow`
    /// before `now`.
    func startVisit(at now: Date = Date()) -> Date {
        lock.withLock {
            let visitKey = key + ".visit"
            let last = defaults.double(forKey: visitKey)
            defaults.set(now.timeIntervalSince1970, forKey: visitKey)
            return last > 0 ? Date(timeIntervalSince1970: last) : now.addingTimeInterval(-MapRowUnseen.firstVisitWindow)
        }
    }

    private func read() -> [String: TimeInterval] {
        defaults.dictionary(forKey: key) as? [String: TimeInterval] ?? [:]
    }
}
