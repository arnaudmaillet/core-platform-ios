import CoreGraphics
import Foundation

/// What VoiceOver reads of the packed faces (#2628): one element per placed
/// face, framed where it is drawn, and the dots grouped by area — a screen
/// of 300 dots read one by one says nothing. Pure, for tests; the reading
/// order is #2614's (`MapboxAccessibilitySpec.readingOrder`, from the centre).
enum MapFacesAccessibility {
    /// The side of the square a group of dots gathers in, in points.
    static let dotArea: CGFloat = 88
    /// The smallest frame a group gets: a 44-point target.
    static let minimumSide: CGFloat = 44

    /// The items for `slots` (the layout model). `describe` names a face's
    /// marker: its label, hint and value; a face it cannot name is skipped.
    /// `place` names the dot of a whole city or country (#3161): read on its
    /// own, never counted with the posts' dots.
    static func items(
        slots: [MapFaceSlot], place: (String) -> String? = { _ in nil },
        describe: (String) -> (label: String, hint: String?, value: String?)?
    ) -> [MapboxAccessibilitySpec.Item] {
        var items: [MapboxAccessibilitySpec.Item] = []
        var groups: [GroupKey: [MapFaceSlot]] = [:]
        for slot in slots {
            if slot.isDot {
                if let words = place(slot.id) {
                    items.append(dotsItem([slot], label: words))
                    continue
                }
                let key = GroupKey(
                    column: Int((slot.centre.x / dotArea).rounded(.down)),
                    row: Int((slot.centre.y / dotArea).rounded(.down))
                )
                groups[key, default: []].append(slot)
                continue
            }
            guard let words = describe(slot.id) else { continue }
            // Its square, or its rectangle (#2785).
            items.append(MapboxAccessibilitySpec.Item(
                target: .marker(slot.id), center: slot.centre, size: slot.frame.size,
                label: words.label, hint: words.hint, value: words.value
            ))
        }
        for key in groups.keys.sorted() {
            guard let dots = groups[key] else { continue }
            items.append(dotsItem(dots))
        }
        return items
    }

    /// A face's label, "playing sound" added on the heard face (#2769).
    static func label(_ label: String, isHeard: Bool) -> String {
        isHeard ? label + ", playing sound" : label
    }

    /// A face's words with its author known (#2925): who, a
    /// friend or followed (nothing for a stranger), when, what, where, new or
    /// not, playing or not — "Léa, friend, 2 hours ago, video, Belleville,
    /// new, playing", "Sam, 5 hours ago, photo, Montmartre".
    static func spokenLabel(
        name: String, relation: MapKnownPeople.Relation?, age: String?, kind: MapPin.Kind, lines: String? = nil,
        place: String?, isNew: Bool, isHeard: Bool
    ) -> String {
        var words = [name]
        switch relation {
        case .friend: words.append("friend")
        case .following: words.append("following")
        case nil: break
        }
        if let age { words.append(age) }
        words.append(kindWord(kind))
        // A heard text post's tile (#2952): the lines it shows, quoted.
        if let lines, !lines.isEmpty { words.append("\u{201C}\(lines)\u{201D}") }
        if let place, !place.isEmpty { words.append(place) }
        if isNew { words.append("new") }
        if isHeard { words.append("playing") }
        return words.joined(separator: ", ")
    }

    /// Whether a post published at `publishedAt` is new to VoiceOver: from
    /// the last day (#2925). Pure.
    static func isNew(publishedAt: Date?, now: Date) -> Bool {
        guard let publishedAt else { return false }
        return now.timeIntervalSince(publishedAt) < newWindow
    }

    /// A post stays new this long.
    static let newWindow: TimeInterval = 24 * 3600

    static func kindWord(_ kind: MapPin.Kind) -> String {
        switch kind {
        case .photo: "photo"
        case .video: "video"
        case .text: "text"
        }
    }

    /// One group of dots: how many, where; activating it zooms in on them.
    static func dotsItem(_ dots: [MapFaceSlot], label: String? = nil) -> MapboxAccessibilitySpec.Item {
        let minX = dots.map { $0.centre.x - CGFloat($0.radius) }.min() ?? 0
        let maxX = dots.map { $0.centre.x + CGFloat($0.radius) }.max() ?? 0
        let minY = dots.map { $0.centre.y - CGFloat($0.radius) }.min() ?? 0
        let maxY = dots.map { $0.centre.y + CGFloat($0.radius) }.max() ?? 0
        let centre = CGPoint(
            x: dots.map(\.centre.x).reduce(0, +) / CGFloat(dots.count),
            y: dots.map(\.centre.y).reduce(0, +) / CGFloat(dots.count)
        )
        let size = CGSize(width: max(maxX - minX, minimumSide), height: max(maxY - minY, minimumSide))
        return MapboxAccessibilitySpec.Item(
            target: .dots(dots.map(\.id)), center: centre, size: size,
            label: label ?? (dots.count == 1 ? "1 more post here" : "\(dots.count) more posts here"),
            hint: "Zooms in on them"
        )
    }

    /// A square of the grid, ordered row by row.
    struct GroupKey: Hashable, Comparable {
        let column: Int
        let row: Int

        static func < (lhs: GroupKey, rhs: GroupKey) -> Bool {
            lhs.row != rhs.row ? lhs.row < rhs.row : lhs.column < rhs.column
        }
    }
}
