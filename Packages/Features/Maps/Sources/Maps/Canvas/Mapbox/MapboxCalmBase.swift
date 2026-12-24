import Foundation
@preconcurrency import MapboxMaps
import UIKit

/// The base map on a diet (#2921, part of the MVP #2920): a map drawn for
/// walking pace, quiet under the posts.
///
/// - **Labels by zoom.** Mapbox's own road labels (names and shields) and
///   place labels are off; ours (`placeLayers`) read Mapbox Streets v8's
///   `place_label`: the countries and the cities at country and region zoom,
///   and the neighbourhoods (`quarter`, `neighbourhood`) faintly at about
///   z12–14, in sentence case. The administrative districts — Paris's
///   arrondissements, a city's boroughs (`suburb`) — never show.
/// - **Colours** (`palette`): neutral greys, a faint green for the parks, one
///   warm grey for every road. Nothing in the halo's hues (`haloHues`,
///   violet `7235FF` to cyan `00E5F5`) unless it is all but grey: the
///   gradient means "playing now" and nothing on the ground competes with it.
enum MapboxCalmBase {
    // MARK: The palette

    /// One colour as the Standard style's configuration takes it.
    struct Colour: Equatable, Sendable {
        /// Hue in degrees, saturation and lightness 0…1.
        let hue: Double
        let saturation: Double
        let lightness: Double

        var css: String {
            "hsl(\(Self.format(hue)), \(Self.format(saturation * 100))%, \(Self.format(lightness * 100))%)"
        }

        private static func format(_ value: Double) -> String {
            String(format: "%.0f", value)
        }
    }

    /// The halo's hues, cyan `00E5F5` (184°) to violet `7235FF` (258°), with
    /// a little room on each side: no colour of the base map lands in it…
    static let haloHues: ClosedRange<Double> = 175...270
    /// …unless it is this close to grey: a cool grey is still grey.
    static let neutralSaturation = 0.1

    /// Whether `colour` stays clear of the halo: outside its hues, or grey.
    static func isClearOfHalo(_ colour: Colour) -> Bool {
        colour.saturation <= neutralSaturation || !haloHues.contains(colour.hue)
    }

    /// The five tones a palette is made of: every colour key the diet sets
    /// takes one of them (`palette(_:)`).
    struct Tones: Equatable, Sendable {
        var land: Colour
        /// The land uses and the buildings.
        var built: Colour
        /// One warm-grey road weight: motorways, trunks and streets alike.
        var road: Colour
        /// Neutral cool grey: the river and the coast as plain shapes.
        var water: Colour
        /// A faint green, about 4 % over the land.
        var green: Colour
    }

    /// The diet's tones, light or dark.
    static func tones(dark: Bool) -> Tones {
        dark ? Tones(
            land: Colour(hue: 30, saturation: 0.04, lightness: 0.13),
            built: Colour(hue: 30, saturation: 0.03, lightness: 0.16),
            road: Colour(hue: 30, saturation: 0.05, lightness: 0.24),
            water: Colour(hue: 210, saturation: 0.06, lightness: 0.2),
            green: Colour(hue: 110, saturation: 0.1, lightness: 0.16)
        ) : Tones(
            land: Colour(hue: 40, saturation: 0.08, lightness: 0.96),
            built: Colour(hue: 35, saturation: 0.06, lightness: 0.93),
            road: Colour(hue: 30, saturation: 0.07, lightness: 0.86),
            water: Colour(hue: 210, saturation: 0.08, lightness: 0.8),
            green: Colour(hue: 100, saturation: 0.18, lightness: 0.92)
        )
    }

    /// The Standard style's colour keys the diet sets, light or dark.
    static func palette(dark: Bool) -> [String: Colour] {
        palette(tones(dark: dark))
    }

    /// The Standard style's colour keys `tones` paint.
    static func palette(_ tones: Tones) -> [String: Colour] {
        [
            "colorLand": tones.land,
            "colorWater": tones.water,
            "colorGreenspace": tones.green,
            "colorRoads": tones.road,
            "colorTrunks": tones.road,
            "colorMotorways": tones.road,
            "colorHdRoads": tones.road,
            // The land uses, all quiet: Standard's defaults are pink, orange,
            // yellow and a lavender in the halo's hues.
            "colorIndustrial": tones.built,
            "colorCommercial": tones.built,
            "colorEducation": tones.built,
            "colorMedical": tones.built,
            "colorBuildings": tones.built,
        ]
    }

    /// The diet's configuration over the base's: no road or place labels of
    /// Mapbox's (ours are `placeLayers`), and the palette.
    ///
    /// ⚠️ DAY'S LIGHT IN DARK MODE TOO: the `night` preset lights the map in
    /// blue — the land came out navy (hue 220) and the Seine blue on the
    /// simulator, 2026-12-14, whatever grey the palette asked for. Lit by
    /// the day, the dark palette draws as written: neutral greys.
    static func configuration(dark: Bool) -> [String: MapboxBaseStyle.Value] {
        var configs: [String: MapboxBaseStyle.Value] = [
            "lightPreset": .string(MapboxBaseStyle.lightPreset(dark: false)),
            "showRoadLabels": .bool(false),
            "showPlaceLabels": .bool(false),
            "showPedestrianRoads": .bool(false),
            "showLandmarkIcons": .bool(false),
            "showLandmarkIconLabels": .bool(false),
        ]
        for (key, colour) in palette(dark: dark) { configs[key] = .string(colour.css) }
        return configs
    }

    // MARK: The place labels

    static let sourceID = "calm-places"
    static let tilesetURL = "mapbox://mapbox.mapbox-streets-v8"
    static let sourceLayer = "place_label"
    static let countryLayerID = "calm-places-countries"
    static let cityLayerID = "calm-places-cities"
    static let neighbourhoodLayerID = "calm-places-neighbourhoods"
    static var layerIDs: [String] { [countryLayerID, cityLayerID, neighbourhoodLayerID] }

    /// The zooms each kind shows at (Mapbox zoom, 512-point tiles): the
    /// countries to the region, the cities to the city (`MapEdgeZoomScale`'s
    /// City is 10.5), the neighbourhoods from z12 to z14.
    static let countryZooms: ClosedRange<Double> = 1.5...6
    static let cityZooms: ClosedRange<Double> = 3...10.5
    static let neighbourhoodZooms: ClosedRange<Double> = 12...14
    /// A neighbourhood's name: faint.
    static let neighbourhoodOpacity = 0.6
    /// The fade at each end of a kind's zooms, in zoom levels.
    static let fadeZooms = 0.5

    /// The `place_label` types each layer keeps. `suburb` is the districts'
    /// (the arrondissements, the boroughs): in none.
    static let cityTypes = ["city", "town"]
    static let neighbourhoodTypes = ["quarter", "neighbourhood"]

    /// The streets' language fields (Mapbox Streets v8).
    static let languages: Set<String> = ["ar", "de", "en", "es", "fr", "it", "ja", "ko", "pt", "ru", "vi"]

    /// The name field for `languageCode` (the device's): its own when the
    /// tiles have it, else the local name.
    static func nameJSON(languageCode: String?) -> [Any] {
        guard let code = languageCode, languages.contains(code) else { return ["get", "name"] }
        return ["coalesce", ["get", "name_\(code)"], ["get", "name"]]
    }

    /// An opacity that fades in over `fadeZooms` below `zooms` and out over
    /// `fadeZooms` above, `peak` between.
    static func opacityJSON(_ zooms: ClosedRange<Double>, peak: Double) -> [Any] {
        ["interpolate", ["linear"], ["zoom"],
         zooms.lowerBound - fadeZooms, 0.0, zooms.lowerBound, peak,
         zooms.upperBound, peak, zooms.upperBound + fadeZooms, 0.0]
    }

    /// The countries' and the cities' filters, less the places in `hidden`:
    /// the ones a face's own label names (#3103). By their English name,
    /// the one the app's places carry, or the local one.
    static func placeFilters(hiding hidden: Set<String>) -> [(layer: String, filter: [Any])] {
        [
            (countryLayerID, filterJSON(class: "country")),
            (cityLayerID, filterJSON(class: "settlement", types: cityTypes)),
        ].map { layer, filter in
            guard !hidden.isEmpty else { return (layer, filter) }
            let names: [Any] = ["literal", hidden.sorted()]
            return (layer, [
                "all", filter, ["!", ["in", ["coalesce", ["get", "name_en"], ["get", "name"]], names]],
                ["!", ["in", ["get", "name"], names]],
            ])
        }
    }

    static func filterJSON(class kind: String, types: [String]? = nil) -> [Any] {
        guard let types else { return ["==", ["get", "class"], kind] }
        return ["all", ["==", ["get", "class"], kind], ["match", ["get", "type"], types, true, false]]
    }

    /// The labels' ink, light or dark: a secondary grey, haloed by the land.
    static func ink(dark: Bool) -> (text: UIColor, halo: UIColor) {
        dark ? (UIColor(white: 0.72, alpha: 1), UIColor(white: 0.1, alpha: 0.9))
            : (UIColor(white: 0.36, alpha: 1), UIColor(white: 0.98, alpha: 0.9))
    }

    static func source() -> VectorSource {
        var source = VectorSource(id: sourceID)
        source.url = tilesetURL
        return source
    }

    /// The three label layers, bottom to top, in the Standard style's `top`
    /// slot: over the roads and the countries' borders, under the faces.
    static func placeLayers(dark: Bool, languageCode: String?) -> [SymbolLayer] {
        let ink = ink(dark: dark)
        let name = expression(nameJSON(languageCode: languageCode))
        func layer(_ id: String, filter: [Any], zooms: ClosedRange<Double>, peak: Double, size: Double)
            -> SymbolLayer {
            var layer = SymbolLayer(id: id, source: sourceID)
            layer.sourceLayer = sourceLayer
            layer.filter = expression(filter)
            layer.slot = .top
            layer.minZoom = zooms.lowerBound - fadeZooms
            layer.maxZoom = zooms.upperBound + fadeZooms
            layer.textField = name.map { .expression($0) }
            layer.textFont = .constant(["DIN Pro Medium", "Arial Unicode MS Regular"])
            layer.textSize = .constant(size)
            layer.textTransform = .constant(.none)
            layer.textLetterSpacing = .constant(0)
            layer.textMaxWidth = .constant(8)
            layer.textColor = .constant(StyleColor(ink.text))
            layer.textHaloColor = .constant(StyleColor(ink.halo))
            layer.textHaloWidth = .constant(1.2)
            layer.textOpacity = expression(opacityJSON(zooms, peak: peak)).map { .expression($0) }
            layer.textEmissiveStrength = .constant(1)
            layer.symbolSortKey = .expression(Exp(.get) { "symbolrank" })
            return layer
        }
        return [
            layer(countryLayerID, filter: filterJSON(class: "country"), zooms: countryZooms, peak: 0.85, size: 13),
            layer(cityLayerID, filter: filterJSON(class: "settlement", types: cityTypes), zooms: cityZooms,
                  peak: 0.85, size: 13),
            layer(neighbourhoodLayerID, filter: filterJSON(class: "settlement_subdivision", types: neighbourhoodTypes),
                  zooms: neighbourhoodZooms, peak: neighbourhoodOpacity, size: 12),
        ]
    }

    static func expression(_ json: [Any]) -> Exp? {
        MapboxCountrySpec.expression(json)
    }
}

/// The screen's chrome as the map keeps clear of it (#2921): the top
/// bar (and the status bar over it), the "See posts around you" card, the row and the tab
/// bar under it, in the map view's points.
struct MapCalmChrome: Equatable {
    /// Each control's frame.
    var frames: [CGRect] = []
    /// The row's top: the Mapbox marks sit just above it. Nil: no row shown.
    var rowTop: CGFloat?

    /// The room a face keeps from a frame of the chrome.
    static let margin: CGFloat = 8
    /// The marks' gap above the row, and their inset from the leading edge.
    static let marksGap: CGFloat = 4
    static let marksInset: CGFloat = 16

    /// What no face stands on: each frame grown by `margin`.
    var keepOut: [CGRect] { frames.map { $0.insetBy(dx: -Self.margin, dy: -Self.margin) } }

    /// The logo's and the (i)'s margins from the map view's safe area's
    /// bottom-leading corner (Mapbox's `bottomLeading`): the logo's bottom
    /// `marksGap` above `rowTop`, the (i) — a 44-point button round a small
    /// glyph — just after the logo, centred on it. Nil: Mapbox's own.
    static func marks(
        rowTop: CGFloat?, safeBottom: CGFloat, logo: CGSize = CGSize(width: 85, height: 21)
    ) -> (logo: CGPoint, info: CGPoint)? {
        guard let rowTop else { return nil }
        let logoBottom = max(0, safeBottom - rowTop + marksGap)
        let button: CGFloat = 44
        let info = CGPoint(
            x: marksInset + logo.width - (button - logo.height) / 2 + 2,
            y: logoBottom - (button - logo.height) / 2
        )
        return (CGPoint(x: marksInset, y: logoBottom), info)
    }
}

extension MapboxCanvas {
    /// The chrome (#2921) read again: the faces keep off it, the Mapbox
    /// marks sit bottom-left above the row, the (i) in grey.
    func refreshCalmChrome() {
        // The reticle follows the chrome (`MapboxCanvas+FreeNav`).
        refreshFreeNavReticle()
        guard let chrome = calmChrome?() else { return }
        faces.keepOut = chrome.keepOut
        // ⚠️ The container's safe area, not the map view's: that one follows a
        // layout pass later. The tab bar back after a close, it still read
        // 34 pt for 83, and the marks stayed 49 pt too high (#3162, traced).
        let safeBottom = mapView.bounds.height - container.safeAreaInsets.bottom
        guard let marks = MapCalmChrome.marks(rowTop: chrome.rowTop, safeBottom: safeBottom) else { return }
        var ornaments = mapView.ornaments.options
        guard ornaments.logo.position != .bottomLeading || ornaments.logo.margins != marks.logo
            || ornaments.attributionButton.margins != marks.info else { return }
        ornaments.logo.position = .bottomLeading
        ornaments.logo.margins = marks.logo
        ornaments.attributionButton.position = .bottomLeading
        ornaments.attributionButton.margins = marks.info
        mapView.ornaments.options = ornaments
        applyInfoInk(animated: false)
    }

    /// The diet's place labels (#2921), again after a style reload; their
    /// ink follows light and dark.
    func installCalmPlaces() {
        let dark = container.traitCollection.userInterfaceStyle == .dark
        do {
            if !map.sourceExists(withId: MapboxCalmBase.sourceID) { try map.addSource(MapboxCalmBase.source()) }
            let language = Locale.current.language.languageCode?.identifier
            for layer in MapboxCalmBase.placeLayers(dark: dark, languageCode: language)
            where !map.layerExists(withId: layer.id) {
                try map.addLayer(layer)
            }
        } catch {
            print("[mapbox] calm place labels not installed: \(error)")
        }
    }

    /// The labels' ink for light or dark.
    func applyCalmInk(dark: Bool) {
        let ink = MapboxCalmBase.ink(dark: dark)
        for id in MapboxCalmBase.layerIDs where map.layerExists(withId: id) {
            try? map.setLayerProperty(for: id, property: "text-color", value: StyleColor(ink.text).rawValue)
            try? map.setLayerProperty(for: id, property: "text-halo-color", value: StyleColor(ink.halo).rawValue)
        }
    }
}
