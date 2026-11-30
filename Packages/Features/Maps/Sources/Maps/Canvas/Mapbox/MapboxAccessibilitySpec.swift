#if DEBUG
import CoreLocation
@preconcurrency import MapboxMaps
import UIKit

/// What VoiceOver reads on the Mapbox map (#2614), and in what order. Pure,
/// for tests; `MapboxAccessibility` builds the elements from it on a live map.
///
/// Mapbox draws the markers and the flags into its Metal layer: there is no
/// view for VoiceOver to find. Mapbox's documented answer (its
/// `VoiceOverAccessibilityExample`) is to build `UIAccessibilityElement`s from
/// the layers' own data and hand them to the map view in `accessibilityElements`:
///
/// - **The markers** from the marker store — the source the layer is fed
///   from: every marker on the layer, its label from its post.
/// - **The flags** from the flags' layer as Mapbox placed it
///   (`queryRenderedFeatures`): Mapbox's own collisions thin the discs, so
///   only the ones on screen are read.
/// - **The featured post** stays its own view, a normal element, read in its
///   place among them.
/// - **Reading order from the centre**: the nearest first, as the featured
///   post sits at the centre (calm motion's pick, #2599).
enum MapboxAccessibilitySpec {
    /// What an element stands for.
    enum Target: Hashable {
        /// A layer marker, by its store id.
        case marker(String)
        /// A country's flag disc, by its ISO code.
        case flag(String)
        /// The featured post's view, by its marker's store id.
        case featured(String)
        /// Packed dots near each other, read as one (#2628), by store id.
        case dots([String])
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

    // MARK: - Markers

    /// What VoiceOver says for a marker: what it shows, then its place —
    /// "Video post, Barcelona", "12 posts, Spain".
    static func markerLabel(for marker: any MapMarker) -> String {
        switch marker {
        case let single as MapAnnotation:
            label(kind: single.pin.kind, posts: 1, place: single.hierarchyPlace ?? single.pin.place)
        case let group as MapComputedCluster:
            label(kind: group.representative.kind, posts: group.memberIDs.count, place: group.place)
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

    // MARK: - Flags

    /// A flag disc read back from its feature in the flags' layer
    /// (`MapboxCountryFlagSpec.feature`): its country and its lock. Nil for a
    /// feature that carries no code.
    static func flag(from feature: Feature) -> (code: String, isLocked: Bool)? {
        guard case .string(let code)?? = feature.properties?[MapboxCountrySpec.codeKey] else { return nil }
        guard case .boolean(let locked)?? = feature.properties?[MapboxCountryFlagSpec.lockedKey] else {
            return (code, false)
        }
        return (code, locked)
    }

    /// A flag disc's item: MapKit's disc's words (`CountryFlagAnnotationView`).
    @MainActor
    static func flagItem(code: String, name: String, isLocked: Bool, center: CGPoint) -> Item {
        let side = CountryFlagAnnotationView.side
        return Item(
            target: .flag(code), center: center, size: CGSize(width: side, height: side),
            label: CountryFlagAnnotationView.accessibilityLabel(name: name, isLocked: isLocked),
            hint: CountryFlagAnnotationView.accessibilityHint(isLocked: isLocked)
        )
    }
}

/// One marker or flag the layer draws, as VoiceOver finds it: activating it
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
#endif
