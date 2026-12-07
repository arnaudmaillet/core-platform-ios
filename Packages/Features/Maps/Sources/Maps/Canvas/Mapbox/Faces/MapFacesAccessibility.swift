import CoreGraphics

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
    static func items(
        slots: [MapFaceSlot], describe: (String) -> (label: String, hint: String?, value: String?)?
    ) -> [MapboxAccessibilitySpec.Item] {
        var items: [MapboxAccessibilitySpec.Item] = []
        var groups: [GroupKey: [MapFaceSlot]] = [:]
        for slot in slots {
            if slot.isDot {
                let key = GroupKey(
                    column: Int((slot.centre.x / dotArea).rounded(.down)),
                    row: Int((slot.centre.y / dotArea).rounded(.down))
                )
                groups[key, default: []].append(slot)
                continue
            }
            guard let words = describe(slot.id) else { continue }
            let side = CGFloat(slot.radius * 2)
            items.append(MapboxAccessibilitySpec.Item(
                target: .marker(slot.id), center: slot.centre, size: CGSize(width: side, height: side),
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

    /// One group of dots: how many, where; activating it zooms in on them.
    static func dotsItem(_ dots: [MapFaceSlot]) -> MapboxAccessibilitySpec.Item {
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
            label: dots.count == 1 ? "1 more post here" : "\(dots.count) more posts here",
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
