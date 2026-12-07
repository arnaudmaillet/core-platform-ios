import CoreLocation
@preconcurrency import MapboxMaps
import UIKit

/// The countries on the Mapbox engine (#2613, step 5 of the epic #2607): the
/// borders and the locked shade (`MapboxCountrySpec`), the selected country's
/// lift (`MapboxCountryLift`), and what a tap on them means — the host's,
/// through the `MapCountryLayer` callbacks.
///
/// - **No disc on an empty country** (#2729): a country with no posts wears
///   nothing on the map, locked or not. Only places with something to open
///   are drawn; its border and its locked shade stay.
/// - **Layer order**, bottom to top: the borders in the basemap's `middle`
///   slot (over roads, under labels); then, above the labels, the two lift
///   sets; the post markers over everything.
/// - **Taps** (`TapInteraction`, installed by `MapboxCanvas`): a marker's
///   first, then the country under the finger (`countryTapped`, the fill
///   layer's feature), then the map itself, at sea (`mapTapped`).
///   `MapboxCountryTap` decides which country a tap names.
/// - **The shapes are Mapbox Countries v1** (#2772, `MapboxCountrySpec`),
///   tiled with the map's other tiles. `CountryAtlas` stays the logic — the
///   offshore rule (a post's country), locate-me, the shop — and here only
///   names the countries whose lock is set, and backs up the tap.
@MainActor
final class MapboxCountryLayer: MapCountryLayer {
    var onMapTapped: ((CountryAtlas.Country?) -> Void)?
    var onTouchDown: (() -> Void)?
    var onMapGesture: (() -> Void)?
    var access: (any CountryAccess)?
    private(set) var selectedCode: String?
    /// Whether the borders' source is in the style: the tiles come with the
    /// map's, by zoom, and a lock set before they arrive is drawn with them.
    private(set) var hasBorders = false

    private weak var map: MapboxMap?
    private let atlas: CountryAtlas
    private var countryCodes: [String] = []
    private var isInstalled = false
    /// Each country's `locked` feature state as last set.
    private var appliedLocked: [String: Bool] = [:]
    /// Feature-state operations, held until they report.
    private var pendingStates: [String: any Cancelable] = [:]
    private var slots = MapboxLiftSlots()
    /// Whether the shade and the borders show (`MapboxCountrySpec.revealZoom`).
    private var isRevealed = false

    init(map: MapboxMap, atlas: CountryAtlas = .shared) {
        self.map = map
        self.atlas = atlas
    }

    // MARK: - Install

    /// Decodes the atlas off the main thread for the countries' codes — the
    /// ones a lock is set on; the shapes are the tileset's.
    func install() {
        let atlas = atlas
        Task { [weak self] in
            let codes = await Task.detached(priority: .userInitiated) { atlas.countries.map(\.code) }.value
            guard let self else { return }
            countryCodes = codes
            applyLockedStates()
        }
    }

    /// The style loaded (again): the sources and layers go in, the borders
    /// under the labels, the lift under the markers.
    func styleDidLoad() {
        guard let map else { return }
        // Under the markers' layer: the faces (#2628, the only markers since #2676).
        let markersID = [MapFacesScene.layerID].first { map.layerExists(withId: $0) }
        let underMarkers: LayerPosition? = markersID.map { .below($0) }
        do {
            if !map.sourceExists(withId: MapboxCountrySpec.sourceID) {
                try map.addSource(MapboxCountrySpec.source())
                for layer in MapboxCountrySpec.borderLayers() {
                    try map.addLayer(layer)
                }
                for slot in MapboxCountryLiftSpec.Slot.allCases {
                    for layer in MapboxCountryLiftSpec.layers(slot) {
                        try map.addLayer(layer, layerPosition: underMarkers)
                    }
                }
                isInstalled = true
                hasBorders = true
                isRevealed = false
                cameraDidChange(zoom: map.cameraState.zoom)
                appliedLocked.removeAll()
                apply(slots.reset(), animated: false)
                applyLockedStates()
            }
        } catch {
            print("[mapbox] country layers not installed: \(error)")
        }
    }

    // MARK: - Reveal

    /// The camera moved: past the threshold, the shade and the borders fade
    /// in; back under it, they fade out.
    func cameraDidChange(zoom: Double) {
        guard hasBorders, let map else { return }
        let revealed = MapboxCountrySpec.isRevealed(atZoom: zoom, wasRevealed: isRevealed)
        guard revealed != isRevealed else { return }
        isRevealed = revealed
        for setting in MapboxCountrySpec.revealSettings(revealed) {
            do {
                try map.setLayerProperty(for: setting.layerID, property: setting.property, value: setting.value)
            } catch {
                print("[mapbox] country reveal not set: \(error)")
            }
        }
    }

    // MARK: - Styles

    /// Re-asks every country's lock — after an unlock: the shade and the
    /// lift's fill.
    func refreshStyles() {
        applyLockedStates()
    }

    /// Sets the `locked` feature state of every country whose lock changed.
    private func applyLockedStates() {
        guard hasBorders, let map else { return }
        let wanted = MapboxCountrySpec.lockedStates(for: countryCodes, access: access)
        let changes = MapboxCountrySpec.stateChanges(from: appliedLocked, to: wanted)
        appliedLocked = wanted
        guard !changes.isEmpty else { return }
        for (code, locked) in changes {
            pendingStates[code] = map.setFeatureState(
                sourceId: MapboxCountrySpec.sourceID, sourceLayerId: MapboxCountrySpec.sourceLayer, featureId: code,
                state: [MapboxCountrySpec.lockedKey: locked]
            ) { [weak self] result in
                MainActor.assumeIsolated {
                    if case .failure(let error) = result { print("[mapbox] country state not set: \(error)") }
                    self?.pendingStates[code] = nil
                }
            }
        }
        // ⚠️ AN IDLE MAP DRAWS NOTHING NEW until a frame is asked for.
        map.triggerRepaint()
    }

    // MARK: - The lift

    /// Lifts `code`, or lowers the lifted one (nil): it rises over
    /// `MapboxCountryLift.riseSeconds` while the one lowered falls.
    func select(_ code: String?, animated: Bool) {
        guard code != selectedCode else { return }
        selectedCode = code
        let lifted = code.flatMap { atlas.country(code: $0) }?.code
        apply(slots.select(lifted), animated: animated)
    }

    private func apply(_ steps: [MapboxLiftSlots.Step], animated: Bool) {
        guard isInstalled, let map, !steps.isEmpty else { return }
        for step in steps {
            for setting in MapboxCountryLiftSpec.settings(step.slot, rising: step.code, animated: animated) {
                do {
                    try map.setLayerProperty(for: setting.layerID, property: setting.property, value: setting.value)
                } catch {
                    print("[mapbox] lift not set: \(setting.property) on \(setting.layerID): \(error)")
                }
            }
        }
        map.triggerRepaint()
    }

    // MARK: - Taps

    /// The fill layer under the finger named `code` (nil: no country there —
    /// the map's own tap, at sea).
    func countryTapped(_ code: String?, at coordinate: CLLocationCoordinate2D) {
        onMapTapped?(MapboxCountryTap.country(tappedCode: code, at: coordinate, atlas: atlas))
    }

    /// The map was tapped at `coordinate`, on no layer's feature.
    func mapTapped(at coordinate: CLLocationCoordinate2D) {
        countryTapped(nil, at: coordinate)
    }
}

/// Which country a tap on the Mapbox map names (#2613). Pure, for tests.
enum MapboxCountryTap {
    /// The fill layer's feature names the country (`tappedCode`). No feature
    /// — the sea, or the outlines not parsed yet, or a coast Mapbox's tiles
    /// simplified — asks the atlas: the country the
    /// point is IN.
    ///
    /// ⚠️ **A TAP AT SEA IS THE SEA.** Never the offshore rule
    /// (`CountryAtlas.country(owning:)`), which gives a post off Barcelona to
    /// Spain: a tap on the water off a locked coast must not open its offer.
    static func country(
        tappedCode: String?, at coordinate: CLLocationCoordinate2D, atlas: CountryAtlas
    ) -> CountryAtlas.Country? {
        if let tappedCode, let country = atlas.country(code: tappedCode) { return country }
        return atlas.country(containing: coordinate)
    }
}
