import CoreLocation
import CoreModels
import CoreStorage
import Foundation

/// The map's visits on the device (#2938), one list per profile
/// (`StorageScope`, `MapSeenPosts`' rule): for this visit and the two
/// before it, when it started and last showed the map, the posts heard and
/// where the map was left — what a visit's opening decides from
/// (`MapVisitOpening`). No face it showed: a visit never sizes a face.
///
/// A visit starts with #2922's (`MapSeenPeopleStore.startVisit`): at a
/// launch, and back after `MapVisitOpening.newVisitAfter` away.
///
/// ⚠️ A LOCAL STAND-IN, like the seen posts: what this device heard and
/// showed, nothing from the server (backend#1000's need).
final class MapVisits: @unchecked Sendable {
    static let baseKey = "maps.visits"
    /// The visits kept: this one and the remembered ones before it.
    static let kept = MapVisitOpening.rememberedVisits + 1
    /// Under the account's key: the profile key its last visit was kept
    /// under (`beginLocked`).
    static let lastKeyBase = "maps.visits.last-key"
    /// The most posts one visit keeps as heard: past them, the most
    /// recently heard stay.
    static let heardCapacity = 200

    struct Visit: Codable, Equatable {
        var startedAt: TimeInterval
        /// The last moment it showed the map: its end, once it is over.
        var lastSeenAt: TimeInterval
        /// Post → when last heard, in seconds.
        var heard: [String: TimeInterval] = [:]
        /// Where the map was left: latitude, longitude, and the span's.
        var region: [Double]?
    }

    private let defaults: UserDefaults
    private let scope: StorageScope
    private let lock = NSLock()
    /// What the defaults hold, read once per profile (`cacheKey`).
    private var cacheKey: String?
    private var visits: [Visit]?
    private var key: String { scope.profileKey(Self.baseKey, adoptingLegacyIn: defaults) }
    /// The key the current visit began under, and when it began.
    private var began: (key: String, at: Date)?
    /// Told when the viewer changes (on the main actor): the visit is the
    /// next viewer's from then on (`reopen`).
    var onViewerChange: (@MainActor () -> Void)?
    private var viewerObservation: StoreObservation?

    init(defaults: UserDefaults = .standard, scope: StorageScope) {
        self.defaults = defaults
        self.scope = scope
        viewerObservation = scope.ownerChanges.observeOnMain { [weak self] in self?.onViewerChange?() }
    }

    /// A visit begins at `now`: the opening decided from the visits before
    /// it, and this one kept for the next.
    func begin(at now: Date) -> MapVisitOpening {
        lock.withLock { beginLocked(at: now) }
    }

    /// ⚠️ THE VIEWER IS OFTEN KNOWN ONLY AFTER THE MAP OPENS: the scope is
    /// unscoped until the first render, a member's profile comes later
    /// still. The visit begun under the earlier key is taken back from it
    /// and begun again, at the same moment, under the viewer's key: its
    /// opening read from the viewer's own visits. Nil: no visit, or the key
    /// has not changed.
    func reopen() -> MapVisitOpening? {
        lock.withLock {
            guard let began, began.key != key else { return nil }
            if var earlier = defaults.data(forKey: began.key)
                .flatMap({ try? JSONDecoder().decode([Visit].self, from: $0) }),
               earlier.last?.startedAt == began.at.timeIntervalSince1970 {
                earlier.removeLast()
                if let data = try? JSONEncoder().encode(earlier) { defaults.set(data, forKey: began.key) }
            }
            return beginLocked(at: began.at)
        }
    }

    private func beginLocked(at now: Date) -> MapVisitOpening {
        var all = loadedVisits()
        let opening = Self.opening(after: accountsLastVisits() ?? all, at: now)
        let time = now.timeIntervalSince1970
        all.append(Visit(startedAt: time, lastSeenAt: time))
        store(Array(all.suffix(Self.kept)))
        began = (key, now)
        if case .member(_, _?) = scope.owner { defaults.set(key, forKey: scope.accountKey(Self.lastKeyBase)) }
        return opening
    }

    /// ⚠️ AT A LAUNCH THE ACCOUNT IS KNOWN BEFORE ITS PROFILE: read as an
    /// empty list, the map opened on the default region, then moved to where
    /// the viewer had left it (#3196). Until the profile is known the opening
    /// is read from the visits of the profile the account last used here, even
    /// with visits under the account's own key: those are of launches whose
    /// profile never came. Nil: no such profile.
    private func accountsLastVisits() -> [Visit]? {
        guard case .member(_, nil) = scope.owner,
              let last = defaults.string(forKey: scope.accountKey(Self.lastKeyBase)),
              let data = defaults.data(forKey: last) else { return nil }
        return try? JSONDecoder().decode([Visit].self, from: data)
    }

    /// How long the map has been away from the viewer at `now`: since the
    /// visit last showed it. Nil: no visit yet.
    func away(at now: Date) -> TimeInterval? {
        lock.withLock { loadedVisits().last.map { now.timeIntervalSince1970 - $0.lastSeenAt } }
    }

    /// `post` was heard (≥ 3 s as the heard post, or opened) at `date`.
    func heard(_ post: PostID, at date: Date = Date()) {
        update { visit in
            visit.heard[post.rawValue] = date.timeIntervalSince1970
            guard visit.heard.count > Self.heardCapacity else { return true }
            let oldest = visit.heard.sorted { $0.value < $1.value }.prefix(visit.heard.count - Self.heardCapacity)
            for (id, _) in oldest { visit.heard[id] = nil }
            return true
        }
    }

    /// The map leaves the viewer at `date` (the app in the background,
    /// another tab), showing `region`.
    func left(region: MapRegion?, at date: Date = Date()) {
        update { visit in
            visit.lastSeenAt = date.timeIntervalSince1970
            if let region {
                visit.region = [
                    region.center.latitude, region.center.longitude,
                    region.span.latitudeDelta, region.span.longitudeDelta,
                ]
            }
            return true
        }
    }

    /// The opening after `visits` (oldest first, the last the previous
    /// visit), at `now`. Pure.
    static func opening(after visits: [Visit], at now: Date) -> MapVisitOpening {
        var heard: [PostID: Date] = [:]
        for visit in visits.suffix(MapVisitOpening.rememberedVisits) {
            for (post, time) in visit.heard {
                let date = Date(timeIntervalSince1970: time)
                heard[PostID(post)] = max(heard[PostID(post)] ?? date, date)
            }
        }
        let last = visits.last
        return MapVisitOpening(
            recentlyHeard: heard,
            away: last.map { max(0, now.timeIntervalSince1970 - $0.lastSeenAt) }, leftRegion: region(of: last)
        )
    }

    private static func region(of visit: Visit?) -> MapRegion? {
        guard let values = visit?.region, values.count == 4 else { return nil }
        return MapRegion(
            center: CLLocationCoordinate2D(latitude: values[0], longitude: values[1]),
            span: MapSpan(latitudeDelta: values[2], longitudeDelta: values[3])
        )
    }

    // MARK: - Storage

    /// The current visit, changed by `change`, kept when it says it
    /// changed. No visit yet: nothing.
    private func update(_ change: (inout Visit) -> Bool) {
        lock.withLock {
            // Another viewer's key, not reopened yet: their last visit is
            // not this one.
            guard began?.key == key else { return }
            var all = loadedVisits()
            guard var visit = all.popLast(), change(&visit) else { return }
            all.append(visit)
            store(all)
        }
    }

    /// A viewer change reads the new profile's lists.
    private func checkProfile() {
        let current = key
        guard cacheKey != current else { return }
        cacheKey = current
        visits = nil
    }

    private func loadedVisits() -> [Visit] {
        checkProfile()
        if let visits { return visits }
        let read = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([Visit].self, from: $0) } ?? []
        visits = read
        return read
    }

    private func store(_ all: [Visit]) {
        visits = all
        guard let data = try? JSONEncoder().encode(all) else { return }
        defaults.set(data, forKey: key)
    }
}
