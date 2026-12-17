// ⚠️ THE WHOLE FILE: DEBUG only — the map's debug overlay (#2981).
#if DEBUG
import CoreGraphics
import Foundation

/// What one placement pass did to each face (#2981's third layer): grew,
/// shrank, appeared, left — and why, read from the two layouts alone: the
/// pass is never run again. Pure.
enum MapDebugFaceChanges {
    enum Kind: String, Sendable {
        case grew, shrank, appeared, left
    }

    enum Reason: Equatable, Sendable {
        /// The pack: room was made or taken.
        case room
        /// It joined or left the top three.
        case topThree
        /// It is a flower's petal now, at a petal's size.
        case petal
        /// It left into `face`, which hides it now: a city's face, or a
        /// flower's when `flower`.
        case collapsed(into: String, flower: Bool)

        var text: String {
            switch self {
            case .room: "room"
            case .topThree: "top three"
            case .petal: "petal"
            case .collapsed(_, let flower): flower ? "into a flower" : "into a city"
            }
        }
    }

    struct Change: Equatable, Sendable {
        let id: String
        let kind: Kind
        let from: PlacementTier?
        let to: PlacementTier?
        let reason: Reason
    }

    /// How many faces a pass changed: the status strip's churn. `moved`:
    /// the same size, laid more than `moveTolerance` off its last spot.
    struct Churn: Equatable, Sendable {
        var grew = 0
        var shrank = 0
        var appeared = 0
        var left = 0
        var moved = 0
        var total: Int { grew + shrank + appeared + left }

        var text: String { "\(total) (+\(appeared) −\(left) ↑\(grew) ↓\(shrank)) moved \(moved)" }
    }

    static let moveTolerance: CGFloat = 4

    /// The changes from `old` to `new`, in `new`'s order, then the faces
    /// that left in `old`'s; and the churn. No `old`: every face appeared.
    static func diff(
        from old: PlacementLayout?, to new: PlacementLayout, config: PlacementConfig = .default
    ) -> (changes: [Change], churn: Churn) {
        let before = Dictionary((old?.entries ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let after = Set(new.entries.map(\.id))
        let petalsNow = petals(of: new), petalsBefore = old.map(petals(of:)) ?? []
        var changes: [Change] = []
        var churn = Churn()
        for entry in new.entries {
            guard let was = before[entry.id] else {
                let reason: Reason = entry.tier.isTop ? .topThree : petalsNow.contains(entry.id) ? .petal : .room
                changes.append(Change(id: entry.id, kind: .appeared, from: nil, to: entry.tier, reason: reason))
                churn.appeared += 1
                continue
            }
            let sizeNow = size(of: entry, config), sizeBefore = size(of: was, config)
            if entry.tier == was.tier, abs(sizeNow - sizeBefore) < 0.5 {
                if hypot(entry.offset.dx - was.offset.dx, entry.offset.dy - was.offset.dy) > moveTolerance {
                    churn.moved += 1
                }
                continue
            }
            let grew = entry.tier != was.tier ? entry.tier < was.tier : sizeNow > sizeBefore
            // A rank within the three, or into it or out of it: the three's.
            let reason: Reason = entry.tier.isTop || was.tier.isTop ? .topThree
                : petalsNow.contains(entry.id) != petalsBefore.contains(entry.id) ? .petal : .room
            changes.append(Change(id: entry.id, kind: grew ? .grew : .shrank, from: was.tier, to: entry.tier, reason: reason))
            if grew { churn.grew += 1 } else { churn.shrank += 1 }
        }
        let hiders = hiders(in: new)
        for entry in old?.entries ?? [] where !after.contains(entry.id) {
            let reason = hiders[entry.id].map { Reason.collapsed(into: $0, flower: new.flowers[$0] != nil) } ?? .room
            changes.append(Change(id: entry.id, kind: .left, from: entry.tier, to: nil, reason: reason))
            churn.left += 1
        }
        return (changes, churn)
    }

    /// A tier as the overlay writes it.
    static func name(_ tier: PlacementTier?) -> String {
        switch tier {
        case .topFirst: "T1"
        case .topSecond: "T2"
        case .topThird: "T3"
        case .large: "L"
        case .medium: "M"
        case .small: "S"
        case .dot: "dot"
        case nil: "—"
        }
    }

    /// The face's laid diameter: its own (a petal's), else its tier's.
    private static func size(of entry: PlacementEntry, _ config: PlacementConfig) -> Double {
        entry.diameter ?? config.radius(of: entry.tier) * 2
    }

    /// The flowers' petals: every member but the anchor.
    private static func petals(of layout: PlacementLayout) -> Set<String> {
        Set(layout.flowers.values.flatMap { $0.dropFirst() })
    }

    /// Each hidden post's face (`PlacementLayout.groups`).
    private static func hiders(in layout: PlacementLayout) -> [String: String] {
        var hiders: [String: String] = [:]
        for face in layout.groups.keys.sorted() {
            for hidden in layout.groups[face] ?? [] where hiders[hidden] == nil { hiders[hidden] = face }
        }
        return hiders
    }
}
#endif
