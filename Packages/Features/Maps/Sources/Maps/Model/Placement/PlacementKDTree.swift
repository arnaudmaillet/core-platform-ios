import Foundation

/// A static 2-D KD-tree over Web Mercator points, in KDBush's flat layout:
/// two arrays (the items and their interleaved coordinates) sorted in place
/// into a tree of leaves of `nodeSize` items, no node objects. Built once per
/// data change, off the main thread, then answers range queries in
/// microseconds.
///
/// Static on purpose: the markers change per fetch, never per frame, so a
/// tree that cannot take inserts costs nothing and stays flat in memory.
/// Answers the placement's first question, "who stands in this region",
/// which `MapClusterEngine`'s grid answers for the MapKit map.
struct PlacementKDTree: Sendable {
    /// The item each position holds: its index in the points the tree was
    /// built from.
    private let items: [Int32]
    /// x, y of the item at each position.
    private let coordinates: [Double]
    private let nodeSize: Int

    var count: Int { items.count }

    init(points: [MapPoint], nodeSize: Int = 64) {
        var items = (0..<points.count).map { Int32($0) }
        var coordinates: [Double] = []
        coordinates.reserveCapacity(points.count * 2)
        for point in points {
            coordinates.append(point.x)
            coordinates.append(point.y)
        }
        let leaf = max(nodeSize, 1)
        if points.count > 1 {
            Self.sort(&items, &coordinates, leaf: leaf, left: 0, right: points.count - 1, axis: 0)
        }
        self.items = items
        self.coordinates = coordinates
        self.nodeSize = leaf
    }

    /// The items inside `rect`, edges included, in no particular order.
    func items(in rect: MapRect) -> [Int32] {
        var visited = 0
        return items(in: rect, visited: &visited)
    }

    /// The same, counting the positions it examined: the query's work, which
    /// the cost tests bound (#2627).
    func items(in rect: MapRect, visited: inout Int) -> [Int32] {
        guard !items.isEmpty else { return [] }
        var found: [Int32] = []
        // (left, right, axis) triples still to visit.
        var stack: [Int] = [0, items.count - 1, 0]
        while stack.count >= 3 {
            let axis = stack.removeLast()
            let right = stack.removeLast()
            let left = stack.removeLast()
            if right - left <= nodeSize {
                visited += right - left + 1
                for position in left...right where contains(rect, position) {
                    found.append(items[position])
                }
                continue
            }
            let middle = (left + right) >> 1
            visited += 1
            if contains(rect, middle) { found.append(items[middle]) }
            let value = coordinates[2 * middle + axis]
            if (axis == 0 ? rect.minX : rect.minY) <= value {
                stack.append(contentsOf: [left, middle - 1, 1 - axis])
            }
            if (axis == 0 ? rect.maxX : rect.maxY) >= value {
                stack.append(contentsOf: [middle + 1, right, 1 - axis])
            }
        }
        return found
    }

    private func contains(_ rect: MapRect, _ position: Int) -> Bool {
        let x = coordinates[2 * position]
        let y = coordinates[2 * position + 1]
        return x >= rect.minX && x <= rect.maxX && y >= rect.minY && y <= rect.maxY
    }

    // MARK: - Building

    private static func sort(
        _ items: inout [Int32], _ coordinates: inout [Double], leaf: Int, left: Int, right: Int, axis: Int
    ) {
        if right - left <= leaf { return }
        let middle = (left + right) >> 1
        select(&items, &coordinates, kth: middle, left: left, right: right, axis: axis)
        sort(&items, &coordinates, leaf: leaf, left: left, right: middle - 1, axis: 1 - axis)
        sort(&items, &coordinates, leaf: leaf, left: middle + 1, right: right, axis: 1 - axis)
    }

    /// Rearranges `left...right` so the item at `kth` is the one a full sort
    /// on `axis` would put there, smaller ones before, larger ones after:
    /// Hoare's quickselect, as KDBush does it (without its Floyd–Rivest
    /// sampling, which needs `log`/`exp` and pays off only far past the few
    /// thousand markers a map holds).
    private static func select(
        _ items: inout [Int32], _ coordinates: inout [Double], kth: Int, left: Int, right: Int, axis: Int
    ) {
        var left = left
        var right = right
        while right > left {
            let pivot = coordinates[2 * kth + axis]
            var low = left
            var high = right
            swapAt(&items, &coordinates, left, kth)
            if coordinates[2 * right + axis] > pivot { swapAt(&items, &coordinates, left, right) }
            while low < high {
                swapAt(&items, &coordinates, low, high)
                low += 1
                high -= 1
                while coordinates[2 * low + axis] < pivot { low += 1 }
                while coordinates[2 * high + axis] > pivot { high -= 1 }
            }
            if coordinates[2 * left + axis] == pivot {
                swapAt(&items, &coordinates, left, high)
            } else {
                high += 1
                swapAt(&items, &coordinates, high, right)
            }
            if high <= kth { left = high + 1 }
            if kth <= high { right = high - 1 }
        }
    }

    private static func swapAt(_ items: inout [Int32], _ coordinates: inout [Double], _ first: Int, _ second: Int) {
        items.swapAt(first, second)
        coordinates.swapAt(2 * first, 2 * second)
        coordinates.swapAt(2 * first + 1, 2 * second + 1)
    }
}
