import CoreModels
import CoreStorage
import Foundation

/// The viewer's corrections of what the map shows (#2928, `-map-mvp`): the
/// posts hidden, the posts marked "show less like this", the people seen
/// less — on the device, one list per profile (`StorageScope`).
///
/// ⚠️ ON THE CLIENT ONLY. No contract carries a "not interested" or "show
/// less" signal (no ranking feedback in `timeline.v1` or `geo_discovery.v1`,
/// no hide in `post.v1`; the feed's "Not interested" is session-only for the
/// same reason). The need — the server learning these signals so another
/// device and the ranking honour them — is the backend's to scope.
final class MapFaceCorrections: @unchecked Sendable {
    static let baseKey = "maps.corrections"
    /// The most entries each list keeps: the oldest go first.
    static let capacity = 500

    /// What a correction is about.
    enum List: String, CaseIterable {
        /// Posts gone from the viewer's map for good.
        case hidden
        /// Posts the viewer wants fewer like: hidden too, and the signal kept.
        case showLess
        /// People whose faces the viewer wants fewer of.
        case fewerFrom
    }

    private let defaults: UserDefaults
    private let scope: StorageScope
    private let lock = NSLock()

    init(defaults: UserDefaults = .standard, scope: StorageScope) {
        self.defaults = defaults
        self.scope = scope
    }

    private func key(_ list: List) -> String {
        scope.profileKey(Self.baseKey + "." + list.rawValue, adoptingLegacyIn: defaults)
    }

    /// The ids in `list`.
    func ids(_ list: List) -> Set<String> {
        lock.withLock { Set(read(list).keys) }
    }

    func contains(_ id: String, in list: List) -> Bool {
        lock.withLock { read(list)[id] != nil }
    }

    /// Adds `id` to `list`, or takes it out (an Undo).
    func set(_ id: String, in list: List, _ on: Bool, at date: Date = Date()) {
        lock.withLock {
            var entries = read(list)
            entries[id] = on ? date.timeIntervalSince1970 : nil
            if entries.count > Self.capacity {
                for (old, _) in entries.sorted(by: { $0.value < $1.value }).prefix(entries.count - Self.capacity) {
                    entries[old] = nil
                }
            }
            defaults.set(entries, forKey: key(list))
        }
    }

    /// Whether the map leaves `post` out: hidden, or marked show less.
    func hides(_ post: PostID) -> Bool {
        contains(post.rawValue, in: .hidden) || contains(post.rawValue, in: .showLess)
    }

    private func read(_ list: List) -> [String: TimeInterval] {
        defaults.dictionary(forKey: key(list)) as? [String: TimeInterval] ?? [:]
    }
}

/// "Fewer from {name}" (#2928): of a person the viewer sees less of, the map
/// keeps one face in each set of posts it shows — their most liked — and
/// lets the rest go. Pure.
enum MapFewerFrom {
    /// The posts of `pins` to leave out: every post by a person in `fewer`
    /// but the most liked one of each.
    static func leftOut(
        _ pins: [MapPin], fewer: Set<String>, author: (PostID) -> ProfileID?
    ) -> Set<PostID> {
        guard !fewer.isEmpty else { return [] }
        var kept: [ProfileID: MapPin] = [:]
        var theirs: [MapPin] = []
        for pin in pins {
            guard let person = author(pin.postID), fewer.contains(person.rawValue) else { continue }
            theirs.append(pin)
            if let best = kept[person], best.likeCount >= pin.likeCount { continue }
            kept[person] = pin
        }
        let keptIDs = Set(kept.values.map(\.postID))
        return Set(theirs.map(\.postID).filter { !keptIDs.contains($0) })
    }
}
