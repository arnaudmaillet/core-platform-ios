import CoreLocation
@preconcurrency import MapboxMaps
import UIKit

/// What VoiceOver reads on the Mapbox map (#2614), and in what order. Pure,
/// for tests; `MapboxAccessibility` builds the elements from it on a live map.
///
/// Mapbox draws the markers into its Metal layer: there is no view for
/// VoiceOver to find. Mapbox's documented answer (its
/// `VoiceOverAccessibilityExample`) is to build `UIAccessibilityElement`s from
/// the layers' own data and hand them to the map view in `accessibilityElements`:
///
/// - **The markers** from the marker store — the source the layer is fed
///   from: every marker on the layer, its label from its post.
/// - **Reading order from the centre**: the nearest first.
enum MapboxAccessibilitySpec {
    /// What an element stands for.
    enum Target: Hashable {
        /// A layer marker, by its store id.
        case marker(String)
        /// Packed dots near each other, read as one (#2628), by store id.
        case dots([String])
        /// The one count (#3103): the place in the reticle.
        case place(String)
    }

    /// One thing VoiceOver reads on the map.
    struct Item: Equatable {
        var target: Target
        /// Its centre, in the map view.
        var center: CGPoint
        var size: CGSize
        var label: String
        var hint: String?
        var value: String?

        /// Its frame, in the map view.
        var frame: CGRect {
            CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
        }
    }

    /// The items on screen, in reading order: the nearest the centre of
    /// `bounds` first; between two as near, the higher, then the leading.
    static func readingOrder(_ items: [Item], in bounds: CGRect) -> [Item] {
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        return items.filter { bounds.contains($0.center) }.sorted { lhs, rhs in
            let left = hypot(lhs.center.x - centre.x, lhs.center.y - centre.y)
            let right = hypot(rhs.center.x - centre.x, rhs.center.y - centre.y)
            if left != right { return left < right }
            if lhs.center.y != rhs.center.y { return lhs.center.y < rhs.center.y }
            return lhs.center.x < rhs.center.x
        }
    }

    /// `ordered` (in reading order) kept in the `previous` build's order
    /// (#2925): what VoiceOver read stays where it was while the
    /// camera has not moved — a face that arrived goes after them, one that
    /// left goes. Pure.
    static func keepingOrder(_ ordered: [Item], previous: [Target]) -> [Item] {
        guard !previous.isEmpty else { return ordered }
        var rank: [Target: Int] = [:]
        for (index, target) in previous.enumerated() where rank[target] == nil { rank[target] = index }
        let kept = ordered.filter { rank[$0.target] != nil }.sorted { (rank[$0.target] ?? 0) < (rank[$1.target] ?? 0) }
        return kept + ordered.filter { rank[$0.target] == nil }
    }

    // MARK: - Places

    /// The count, as VoiceOver reads it (#3103): "Lyon, 214 posts", over a
    /// target of 44 points at least.
    static func placeItem(name: String, posts: Int, frame: CGRect) -> Item {
        let target = CGFloat(2 * MapFacesModel.minimumHitRadius)
        return Item(
            target: .place(name), center: CGPoint(x: frame.midX, y: frame.midY),
            size: CGSize(width: max(frame.width, target), height: max(frame.height, target)),
            label: posts == 1 ? "\(name), 1 post" : "\(name), \(posts.formatted()) posts", hint: "Opens \(name)'s page"
        )
    }

    // MARK: - Markers

    /// What VoiceOver says for a marker: what it shows, then its place —
    /// "Video post, Barcelona", "12 posts, Spain".
    static func markerLabel(for marker: any MapMarker) -> String {
        switch marker {
        case let single as MapAnnotation:
            label(kind: single.pin.kind, posts: 1, place: single.pin.place)
        default:
            "Marker"
        }
    }

    static func label(kind: MapPin.Kind, posts: Int, place: MapPlace?) -> String {
        let what = posts > 1 ? "\(posts) posts" : kindName(kind)
        guard let place else { return what }
        return "\(what), \(place.name)"
    }

    static func kindName(_ kind: MapPin.Kind) -> String {
        switch kind {
        case .photo: "Photo post"
        case .video: "Video post"
        case .text: "Text post"
        }
    }
}

/// One marker the layer draws, as VoiceOver finds it: activating it
/// takes the tap's path.
final class MapboxAccessibilityElement: UIAccessibilityElement {
    let target: MapboxAccessibilitySpec.Target
    private let onActivate: @MainActor () -> Bool

    init(container: Any, item: MapboxAccessibilitySpec.Item, onActivate: @escaping @MainActor () -> Bool) {
        target = item.target
        self.onActivate = onActivate
        super.init(accessibilityContainer: container)
        accessibilityLabel = item.label
        accessibilityHint = item.hint
        accessibilityValue = item.value
        accessibilityTraits = .button
        // In the container's space, so the frame follows the map view
        // wherever it is on screen.
        accessibilityFrameInContainerSpace = item.frame
    }

    override func accessibilityActivate() -> Bool {
        MainActor.assumeIsolated { onActivate() }
    }
}
