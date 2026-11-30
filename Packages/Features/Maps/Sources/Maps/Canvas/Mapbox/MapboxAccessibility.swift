#if DEBUG
import CoreModels
import LaunchArguments
@preconcurrency import MapboxMaps
import UIKit

/// VoiceOver on a live Mapbox map (#2614): the elements
/// `MapboxAccessibilitySpec` describes, handed to the map view.
///
/// - **Rebuilt when the map changes under them**: at rest, when markers are
///   drawn or leave, when the featured post changes, when the flags settle.
///   Batched, a quarter of a second after the last of them.
/// - **Only while something reads them**: VoiceOver or Switch Control
///   running, or `-maps-a11y-dump`. Nobody else asks, and the flags' query is
///   not free. When they stop, the map view's own default comes back.
/// - **Activating one is the tap**: a marker's goes through `selectMarker`
///   (the layer's tap), a flag's through `flagTapped` (the flags' tap).
/// - ⚠️ **A MAP VIEW HANDED ITS OWN `accessibilityElements` HIDES EVERY
///   SUBVIEW IT DOES NOT LIST**: the Mapbox logo, the (i) and the compass
///   follow the map's elements, so Mapbox's attribution stays reachable.
@MainActor
final class MapboxAccessibility {
    private weak var canvas: MapboxCanvas?
    private let observers = NotificationTokens()
    private var rebuildTask: Task<Void, Never>?
    private var query: (any Cancelable)?
    /// What the last build read, in reading order.
    private(set) var items: [MapboxAccessibilitySpec.Item] = []
    private let dumps = LaunchArgument.mapsA11yDump.isPassed()
    private var activateIndex = LaunchArgument.mapsA11yActivate.intValue()
    private var isActivationDue = false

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
            self?.queryFlags()
        }
    }

    private func clear() {
        query?.cancel()
        guard !items.isEmpty else { return }
        items = []
        canvas?.mapView.accessibilityElements = nil
    }

    /// The flags Mapbox placed on screen; the markers and the featured post
    /// come from the canvas once they are in.
    private func queryFlags() {
        guard let canvas else { return }
        query?.cancel()
        let options = RenderedQueryOptions(layerIds: [MapboxCountryFlagSpec.layerID], filter: nil)
        query = canvas.map.queryRenderedFeatures(with: canvas.mapView.bounds, options: options) { [weak self] result in
            // On the main queue, as Mapbox answers its queries. A style
            // without the flags' layer yet answers an error: no flags.
            let features = (try? result.get())?.map(\.queriedFeature.feature) ?? []
            MainActor.assumeIsolated { self?.build(flags: features) }
        }
    }

    private func build(flags: [Feature]) {
        guard let canvas, isWanted else { return }
        let mapView = canvas.mapView
        var found = canvas.accessibilityMarkerItems()
        for feature in flags {
            guard let flag = MapboxAccessibilitySpec.flag(from: feature),
                  case .point(let point) = feature.geometry,
                  let name = canvas.countryLayer.countryName(flag.code) else { continue }
            let center = canvas.map.point(for: point.coordinates)
            found.append(MapboxAccessibilitySpec.flagItem(
                code: flag.code, name: name, isLocked: flag.isLocked, center: center
            ))
        }
        let built = MapboxAccessibilitySpec.readingOrder(found, in: mapView.bounds).compactMap { item in
            element(for: item, in: canvas).map { (item, $0) }
        }
        items = built.map(\.0)
        var elements: [Any] = built.map(\.1)
        if let ornaments = mapView.ornaments {
            elements += [ornaments.logoView, ornaments.attributionButton, ornaments.compassView]
        }
        mapView.accessibilityElements = elements
        if dumps { dump(mapView) }
    }

    private func element(for item: MapboxAccessibilitySpec.Item, in canvas: MapboxCanvas) -> Any? {
        switch item.target {
        case .marker(let id):
            return MapboxAccessibilityElement(container: canvas.mapView, item: item) { [weak canvas] in
                guard let canvas, let entry = canvas.store.entry(id) else { return false }
                canvas.selectMarker(entry.marker)
                return true
            }
        case .flag(let code):
            return MapboxAccessibilityElement(container: canvas.mapView, item: item) { [weak canvas] in
                guard let canvas else { return false }
                canvas.countryLayer.flagTapped(code)
                return true
            }
        case .featured(let id):
            // The featured post is a view: it is its own element.
            return canvas.featuredHosts[id]?.host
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
            + "flags=\(counts["flag"] ?? 0) featured=\(counts["featured"] ?? 0) dots=\(counts["dots"] ?? 0) ornaments=3")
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
        case .flag: "flag"
        case .featured: "featured"
        case .dots: "dots"
        }
    }
}

extension MapboxCanvas {
    /// The markers on the layer and the featured post, as VoiceOver reads
    /// them: from the store the layer is fed from, each where it is drawn.
    func accessibilityMarkerItems() -> [MapboxAccessibilitySpec.Item] {
        if faces != nil { return facesAccessibilityItems() + featuredItems() }
        var items: [MapboxAccessibilitySpec.Item] = []
        for id in store.order {
            guard let entry = store.entry(id), entry.inSource else { continue }
            // The featured post's view once it stands on the map; until then
            // its layer marker.
            if let host = featuredHosts[id]?.host, host.window != nil {
                items.append(featuredItem(id, host: host, entry: entry))
                continue
            }
            items.append(MapboxAccessibilitySpec.Item(
                target: .marker(id), center: map.point(for: entry.marker.coordinate), size: entry.view.bounds.size,
                label: MapboxAccessibilitySpec.markerLabel(for: entry.marker),
                // The model view's own: the lock, a voice, a channel.
                hint: entry.view.accessibilityHint, value: entry.view.accessibilityValue
            ))
        }
        return items
    }

    /// The featured posts' views standing on the map (the faces, #2628).
    private func featuredItems() -> [MapboxAccessibilitySpec.Item] {
        store.order.compactMap { id in
            guard let host = featuredHosts[id]?.host, host.window != nil, let entry = store.entry(id) else { return nil }
            return featuredItem(id, host: host, entry: entry)
        }
    }

    /// The featured post's view, labelled as its marker, activated as its tap.
    private func featuredItem(
        _ id: String, host: MapboxFeaturedHost, entry: MapboxMarkerStore.Entry
    ) -> MapboxAccessibilitySpec.Item {
        let item = MapboxAccessibilitySpec.Item(
            target: .featured(id), center: host.convert(CGPoint(x: host.bounds.midX, y: host.bounds.midY), to: mapView),
            size: host.bounds.size, label: MapboxAccessibilitySpec.markerLabel(for: entry.marker),
            hint: entry.view.accessibilityHint, value: entry.view.accessibilityValue
        )
        host.isAccessibilityElement = true
        host.accessibilityLabel = item.label
        host.accessibilityHint = item.hint
        host.accessibilityValue = item.value
        host.accessibilityTraits = .button
        host.onAccessibilityActivate = { [weak self] in
            guard let self, let entry = store.entry(id) else { return false }
            selectMarker(entry.marker)
            return true
        }
        return item
    }
}
#endif
