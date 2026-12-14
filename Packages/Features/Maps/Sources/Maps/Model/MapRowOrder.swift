import CoreModels
import Foundation

/// The map row's order (#2712, the owner 2026-12-04, chosen on a question
/// card): "un profile recemment suivi doit apparaitre en tete pendant une
/// certaine durée (puis ensuite passe derriere les favoris et friend…)".
///
/// 1. people followed in the last **24 hours**, newest follow first;
/// 2. **favourites**, people then places;
/// 3. **friends** (mutual follows);
/// 4. **everyone else followed**.
///
/// Within groups 2–4, the most recently active on the map first (latest
/// geotagged post), the unknown after; a tie keeps the order it came in. A
/// follow older than 24 h drops to its group. Pure, with the clock passed
/// in, so the rule is pinned without waiting a day (`MapRowOrderTests`).
///
/// The source orders groups 1, 3 and 4 with it (`MapRowPeopleOverGraph`, and
/// backend#1000 later); the client seats the favourites (`MapRowRoster`).
///
/// With the MVP (#2934, `-map-mvp`), **within each group the people with
/// something new come first** (`isNew`: the row's ring, #2922), then the
/// group's own order.
enum MapRowOrder {
    /// How long a new follow leads the row (the owner: 24 hours).
    static let recentWindow: TimeInterval = 24 * 60 * 60

    enum Group: Int, Comparable {
        case recent, favorite, friend, following

        static func < (lhs: Group, rhs: Group) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// Whether a follow made at `followedAt` still leads at `now`. A date
    /// ahead of the clock (a skewed device) counts as just now.
    static func isRecent(_ followedAt: Date?, now: Date) -> Bool {
        guard let followedAt else { return false }
        return now.timeIntervalSince(followedAt) < recentWindow
    }

    /// The group `person` sits in; nil when the row does not show them
    /// (neither followed nor a favourite). A recent follow leads even when
    /// they are a favourite: the 24 hours win.
    static func group(of person: MapRowPerson, isFavorite: Bool, now: Date) -> Group? {
        if person.isFollowing, isRecent(person.followedAt, now: now) { return .recent }
        if isFavorite { return .favorite }
        guard person.isFollowing else { return nil }
        return person.isFriend ? .friend : .following
    }

    /// Whether `lhs` goes before `rhs` inside `group`; nil on a tie, which
    /// the caller breaks by the order they came in.
    static func precedes(_ lhs: MapRowPerson, _ rhs: MapRowPerson, in group: Group) -> Bool? {
        let (left, right) = group == .recent ? (lhs.followedAt, rhs.followedAt) : (lhs.lastActive, rhs.lastActive)
        switch (left, right) {
        case let (left?, right?) where left != right: return left > right
        case (.some, nil): return true
        case (nil, .some): return false
        default: return nil
        }
    }

    /// `people` in the row's order, favourites taken as such; the people the
    /// row does not show are left out. Stable: a tie keeps the input order.
    /// `isNew` (the MVP, #2934): who has something new, first within their
    /// group; nil, the order as before.
    static func sorted(
        _ people: [MapRowPerson], favorites: Set<ProfileID> = [], now: Date,
        isNew: ((MapRowPerson) -> Bool)? = nil
    ) -> [MapRowPerson] {
        people.enumerated()
            .compactMap { index, person in
                group(of: person, isFavorite: favorites.contains(person.id), now: now).map {
                    Seat(index: index, person: person, group: $0, isNew: isNew?(person) ?? false)
                }
            }
            .sorted { lhs, rhs in
                if lhs.group != rhs.group { return lhs.group < rhs.group }
                if lhs.isNew != rhs.isNew { return lhs.isNew }
                return precedes(lhs.person, rhs.person, in: lhs.group) ?? (lhs.index < rhs.index)
            }
            .map(\.person)
    }

    /// One person as the sort sees them.
    private struct Seat {
        let index: Int
        let person: MapRowPerson
        let group: Group
        let isNew: Bool
    }
}
