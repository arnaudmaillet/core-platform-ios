import CoreModels
import LaunchArguments
@preconcurrency import MapboxMaps
import UIKit

/// VoiceOver on a live Mapbox map (#2614): the elements
/// `MapboxAccessibilitySpec` describes, handed to the map view.
///
/// - **Rebuilt when the map changes under them**: at rest, when markers are
///   drawn or leave. Batched, a quarter of a second after the last of them.
/// - **Only while something reads them**: VoiceOver or Switch Control
///   running, or `-maps-a11y-dump`. Nobody else asks. When they stop, the
///   map view's own default comes back.
/// - **Activating one is the tap**: a marker's goes through `selectMarker`
///   (the layer's tap), packed dots zoom to them.
/// - **No empty country is read** (#2729): the map draws nothing for one.
/// - ⚠️ **A MAP VIEW HANDED ITS OWN `accessibilityElements` HIDES EVERY
///   SUBVIEW IT DOES NOT LIST**: the Mapbox logo, the (i) and the compass
///   follow the map's elements, so Mapbox's attribution stays reachable.
@MainActor
final class MapboxAccessibility {
    private weak var canvas: MapboxCanvas?
    private let observers = NotificationTokens()
    private var rebuildTask: Task<Void, Never>?
    /// What the last build read, in reading order.
    private(set) var items: [MapboxAccessibilitySpec.Item] = []
    private let dumps = LaunchArgument.mapsA11yDump.isPassed()
    private var activateIndex = LaunchArgument.mapsA11yActivate.intValue()
    private var isActivationDue = false
    /// The camera the reading order was set at (#2925, `-map-mvp`): it stays
    /// till the camera moves.
    private var orderCamera: [Double]?

    init(canvas: MapboxCanvas) {
        self.canvas = canvas
        observers.observe(UIAccessibility.voiceOverStatusDidChangeNotification) { [weak self] in
            self?.setNeedsRebuild()
        }
        observers.observe(UIAccessibility.switchControlStatusDidChangeNotification) { [weak self] in
            self?.setNeedsRebuild()
        }
        let mapView = canvas.mapView
        mapView.isAccessibilityElement = false
        // The wordmark draws no words VoiceOver can find on its own.
        if let logo = mapView.ornaments?.logoView {
            logo.isAccessibilityElement = true
            logo.accessibilityLabel = "Mapbox"
            logo.accessibilityTraits = .image
        }
    }

    /// Whether anything reads the elements.
    var isWanted: Bool {
        dumps || UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning
    }

    /// The map changed under the elements: they are built again shortly.
    func setNeedsRebuild() {
        rebuildTask?.cancel()
        guard isWanted else {
            clear()
            return
        }
        rebuildTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            self?.build()
        }
    }

    private func clear() {
        guard !items.isEmpty else { return }
        items = []
        canvas?.mapView.accessibilityElements = nil
    }

    /// The markers on screen, from the canvas.
    private func build() {
        guard let canvas, isWanted else { return }
        let mapView = canvas.mapView
        let found = canvas.accessibilityMarkerItems()
        var ordered = MapboxAccessibilitySpec.readingOrder(found, in: mapView.bounds)
        // The order stays while the camera does (#2925).
        if MapFlags.mvp {
            let state = canvas.map.cameraState
            let camera = [state.center.latitude, state.center.longitude, Double(state.zoom), state.bearing]
            if orderCamera == camera {
                ordered = MapboxAccessibilitySpec.keepingOrder(ordered, previous: items.map(\.target))
            }
            orderCamera = camera
        }
        let built = ordered.compactMap { item in
            element(for: item, in: canvas).map { (item, $0) }
        }
        items = built.map(\.0)
        // The free mode's action (#2809) on every post read out.
        if let free = canvas.freeAction {
            for (_, element) in built {
                guard let object = element as? NSObject else { continue }
                let others = (object.accessibilityCustomActions ?? []).filter { !$0.name.hasSuffix("ree navigation") }
                object.accessibilityCustomActions = others + [free]
            }
        }
        // The face's long-press verbs (#2928, `-map-mvp`).
        if let verbs = canvas.faceActions {
            for (item, element) in built {
                guard case .marker(let id) = item.target, let object = element as? NSObject,
                      let marker = canvas.store.entry(id)?.marker else { continue }
                object.accessibilityCustomActions = (object.accessibilityCustomActions ?? []) + verbs(marker)
            }
        }
        var elements: [Any] = built.map(\.1)
        if let ornaments = mapView.ornaments {
            elements += [ornaments.logoView, ornaments.attributionButton, ornaments.compassView]
        }
        mapView.accessibilityElements = elements
        mapView.accessibilityCustomRotors = canvas.snappedNav == nil ? nil : [postsRotor(built, in: canvas)]
        if dumps { dump(mapView) }
    }

    /// Snapped navigation's rotor (#2803): "Posts" steps through the posts
    /// by distance from the focused one; each step focuses the post, glides
    /// to it and says where it is.
    private func postsRotor(_ built: [(MapboxAccessibilitySpec.Item, Any)], in canvas: MapboxCanvas)
        -> UIAccessibilityCustomRotor {
        let markers: [(id: String, label: String, element: NSObject)] = built.compactMap { item, element in
            guard case .marker(let id) = item.target, let element = element as? NSObject else { return nil }
            return (id, item.label, element)
        }
        return UIAccessibilityCustomRotor(name: "Posts") { [weak canvas] predicate in
            guard let canvas else { return nil }
            let order = canvas.snappedRotorOrder(markers.map(\.id))
            let current = markers.first { $0.element === predicate.currentItem.targetElement }?.id
                ?? canvas.snappedNav?.focusedID
            let index = current.flatMap { order.firstIndex(of: $0) }
            let next = predicate.searchDirection == .next ? (index ?? -1) + 1 : (index ?? order.count) - 1
            guard order.indices.contains(next),
                  let marker = markers.first(where: { $0.id == order[next] }) else { return nil }
            canvas.snappedRotorStep(to: marker.id, label: marker.label)
            return UIAccessibilityCustomRotorItemResult(targetElement: marker.element, targetRange: nil)
        }
    }

    private func element(for item: MapboxAccessibilitySpec.Item, in canvas: MapboxCanvas) -> Any? {
        switch item.target {
        case .marker(let id):
            return MapboxAccessibilityElement(container: canvas.mapView, item: item) { [weak canvas] in
                guard let canvas, let entry = canvas.store.entry(id) else { return false }
                canvas.selectMarker(entry.marker)
                return true
            }
        case .dots(let ids):
            return MapboxAccessibilityElement(container: canvas.mapView, item: item) { [weak canvas] in
                canvas?.zoom(toDots: ids) ?? false
            }
        }
    }

    // MARK: - `-maps-a11y-dump`

    /// Prints what an assistive technology finds in the map view, as it
    /// finds it: its `accessibilityElements`, each one's words, traits and
    /// frame on screen. `-maps-a11y-activate <n>` then activates the n-th,
    /// once, as a VoiceOver double tap does, at a build 5 s after the first.
    private func dump(_ mapView: MapView) {
        let elements = mapView.accessibilityElements ?? []
        let counts = Dictionary(grouping: items, by: { Self.kind(of: $0.target) }).mapValues(\.count)
        print("[a11y] mapbox elements=\(elements.count) markers=\(counts["marker"] ?? 0) "
            + "dots=\(counts["dots"] ?? 0) ornaments=3")
        for (index, element) in elements.enumerated() {
            guard let object = element as? NSObject else { continue }
            let kind = index < items.count ? Self.kind(of: items[index].target) : "ornament"
            print(String(
                format: "[a11y] #%d %@ %@ label=\"%@\" hint=\"%@\" value=\"%@\" frame=%@ ax=%@ button=%d",
                index, kind, String(describing: type(of: object)), object.accessibilityLabel ?? "",
                object.accessibilityHint ?? "", object.accessibilityValue ?? "",
                NSCoder.string(for: Self.screenFrame(of: object, in: mapView).integral),
                NSCoder.string(for: object.accessibilityFrame.integral),
                object.accessibilityTraits.contains(.button) ? 1 : 0
            ))
        }
        guard let index = activateIndex else { return }
        // Once the map has settled: the first build comes while the map
        // still opens, and a tap then is refused.
        guard isActivationDue else {
            isActivationDue = true
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(5))
                self?.setNeedsRebuild()
            }
            return
        }
        guard elements.indices.contains(index), let object = elements[index] as? NSObject else { return }
        activateIndex = nil
        let activated = object.accessibilityActivate()
        print("[a11y] activated #\(index) \"\(object.accessibilityLabel ?? "")\" handled=\(activated)")
    }

    /// Where `object` is on screen, as VoiceOver frames it. Computed: an
    /// element's `accessibilityFrame` reads zero until UIKit's accessibility
    /// runtime is loaded (VoiceOver on, an inspector attached) — the `ax=`
    /// column then agrees with this one.
    private static func screenFrame(of object: NSObject, in mapView: MapView) -> CGRect {
        if let element = object as? UIAccessibilityElement {
            return UIAccessibility.convertToScreenCoordinates(element.accessibilityFrameInContainerSpace, in: mapView)
        }
        if let view = object as? UIView {
            return UIAccessibility.convertToScreenCoordinates(view.bounds, in: view)
        }
        return object.accessibilityFrame
    }

    private static func kind(of target: MapboxAccessibilitySpec.Target) -> String {
        switch target {
        case .marker: "marker"
        case .dots: "dots"
        }
    }
}

extension MapboxCanvas {
    /// The faces, as VoiceOver reads them (#2628): the map's only markers
    /// since #2676, with no featured view over them.
    func accessibilityMarkerItems() -> [MapboxAccessibilitySpec.Item] {
        facesAccessibilityItems()
    }
}
