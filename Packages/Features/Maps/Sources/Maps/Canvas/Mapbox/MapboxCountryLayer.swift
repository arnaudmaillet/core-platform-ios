#if DEBUG
import CoreLocation
@preconcurrency import MapboxMaps
import UIKit

/// The countries on the Mapbox engine (#2613, step 5 of the epic #2607): the
/// borders and the locked shade (`MapboxCountrySpec`), the selected country's
/// lift (`MapboxCountryLift`), the empty countries' flags
/// (`MapboxCountryFlags`), and what a tap on them means — the host's, through
/// the same callbacks as MapKit's `CountryLayer`.
///
/// - **Layer order**, bottom to top: the borders in the basemap's `middle`
///   slot (over roads, under labels); then, above the labels, the two lift
///   sets and the flags; the post markers over everything.
/// - **Taps** (`TapInteraction`, installed by `MapboxCanvas`): a marker's
///   first, then a flag's (`flagTapped`), then the country under the finger
///   (`countryTapped`, the fill layer's feature), then the map itself, at sea
///   (`mapTapped`). `MapboxCountryTap` decides which country a tap names.
/// - `CountryAtlas` stays for the offshore rule (a post's country) and
///   locate-me; here it decodes the outlines and backs up the tap.
@MainActor
final class MapboxCountryLayer: MapCountryLayer {
    var onMapTapped: ((CountryAtlas.Country?) -> Void)?
    var onTouchDown: (() -> Void)?
    var onMapGesture: (() -> Void)?
    var onLockedCountryTapped: ((CountryAtlas.Country) -> Void)?
    var onCountryTapped: ((CountryAtlas.Country) -> Void)?
    var access: (any CountryAccess)?
    private(set) var selectedCode: String?
    /// Whether Mapbox has the outlines (their source data loaded).
    private(set) var hasBorders = false

    private weak var map: MapboxMap?
    private let atlas: CountryAtlas
    let flags: MapboxCountryFlags
    private var countryCodes: [String] = []
    private var borders: FeatureCollection?
    private var isInstalled = false
    /// Each country's `locked` feature state as last set.
    private var appliedLocked: [String: Bool] = [:]
    /// Feature-state operations, held until they report.
    private var pendingStates: [String: any Cancelable] = [:]
    private var slots = MapboxLiftSlots()
    private var cancelables = Set<AnyCancelable>()
    private static let bordersDataID = "countries-atlas"

    init(map: MapboxMap, atlas: CountryAtlas = .shared) {
        self.map = map
        self.atlas = atlas
        flags = MapboxCountryFlags(map: map, atlas: atlas)
        map.onSourceDataLoaded.observe { [weak self] event in
            guard event.sourceId == MapboxCountrySpec.sourceID, event.type == .metadata,
                  event.dataId == Self.bordersDataID else { return }
            // Mapbox reports its events on the main queue.
            MainActor.assumeIsolated { self?.bordersDidLoad() }
        }.store(in: &cancelables)
    }

    // MARK: - Install

    /// Decodes the atlas and builds the outlines' features off the main
    /// thread; the borders appear when Mapbox has parsed them, the flags when
    /// their pictures are warm.
    func install() {
        let atlas = atlas
        Task { [weak self] in
            let built = await Task.detached(priority: .userInitiated) {
                let countries = atlas.countries
                return (countries, MapboxCountrySpec.features(for: countries))
            }.value
            guard let self else { return }
            countryCodes = built.0.map(\.code)
            borders = built.1
            setBordersData()
            flags.atlasReady(built.0, access: access)
        }
    }

    /// The style loaded (again): the sources and layers go in, the borders
    /// under the labels, the lift and the flags under the markers.
    func styleDidLoad(dark: Bool) {
        guard let map else { return }
        // Under the markers' layer: the symbol layer, or the faces (#2628).
        let markersID = [MapboxMarkerLayerSpec.layerID, MapFacesScene.layerID].first { map.layerExists(withId: $0) }
        let underMarkers: LayerPosition? = markersID.map { .below($0) }
        do {
            if !map.sourceExists(withId: MapboxCountrySpec.sourceID) {
                try map.addSource(MapboxCountrySpec.source())
                try map.addLayer(MapboxCountrySpec.fillLayer())
                try map.addLayer(MapboxCountrySpec.lineLayer())
                for slot in MapboxCountryLiftSpec.Slot.allCases {
                    for layer in MapboxCountryLiftSpec.layers(slot) {
                        try map.addLayer(layer, layerPosition: underMarkers)
                    }
                }
                isInstalled = true
                hasBorders = false
                appliedLocked.removeAll()
                setBordersData()
                apply(slots.reset(), animated: false)
            }
            try flags.install(at: underMarkers, dark: dark, access: access)
        } catch {
            print("[mapbox] country layers not installed: \(error)")
        }
    }

    func setDark(_ dark: Bool) {
        flags.setDark(dark)
    }

    private func setBordersData() {
        guard isInstalled, let borders, let map else { return }
        map.updateGeoJSONSource(
            withId: MapboxCountrySpec.sourceID, data: .featureCollection(borders), dataId: Self.bordersDataID
        )
    }

    private func bordersDidLoad() {
        hasBorders = true
        applyLockedStates()
    }

    // MARK: - Styles

    func setCountriesWithMarkers(_ codes: Set<String>) {
        flags.setCountriesWithMarkers(codes, access: access)
    }

    /// Re-asks every country's lock — after an unlock: the shade, the lift's
    /// fill and the flags.
    func refreshStyles() {
        applyLockedStates()
        flags.refresh(access: access)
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
                sourceId: MapboxCountrySpec.sourceID, featureId: code, state: [MapboxCountrySpec.lockedKey: locked]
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

    /// `code`'s name — what VoiceOver says for its flag (`MapboxAccessibility`).
    func countryName(_ code: String) -> String? {
        atlas.country(code: code)?.name
    }

    // MARK: - Taps

    /// A flag disc was tapped: a locked country is OFFERED, an open one shown.
    func flagTapped(_ code: String) {
        guard let choice = flags.choice(for: code), let country = atlas.country(code: code) else { return }
        if choice.isLocked {
            onLockedCountryTapped?(country)
        } else {
            onCountryTapped?(country)
        }
    }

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
    /// simplified — asks the atlas, as MapKit's tap does: the country the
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
#endif
