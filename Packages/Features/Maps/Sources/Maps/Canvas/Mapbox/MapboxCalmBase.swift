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
/// - **Colours**: Mapbox's own (#3269), by day and by night.
enum MapboxCalmBase {
    /// The diet's configuration over the base's: no road or place labels of
    /// Mapbox's (ours are `placeLayers`), no pedestrian roads or landmarks.
    static let configuration: [String: MapboxBaseStyle.Value] = [
        "showRoadLabels": .bool(false),
        "showPlaceLabels": .bool(false),
        "showPedestrianRoads": .bool(false),
        "showLandmarkIcons": .bool(false),
        "showLandmarkIconLabels": .bool(false)
    ]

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
    /// Where the place's name starts in the bar: the Mapbox marks stand under it.
    var nameLeading: CGFloat = 20

    /// The room a face keeps from a frame of the chrome.
    static let margin: CGFloat = 8
    /// How far over the bar's foot the logo starts: just under the name
    /// (#3268, the owner), the two in the height of the bar's buttons.
    static let marksRise: CGFloat = 28
    /// Mapbox draws its logo 85 points wide; here it is as wide as on Mapbox's
    /// own web pages, every proportion kept: only its size may change.
    static let logoScale: CGFloat = 65.0 / 85
    /// The (i)'s own size, as tall as the logo.
    static let infoPointSize: CGFloat = 12
    /// The (i)'s drawn width, and the gap before it.
    static let infoSide: CGFloat = 16, infoGap: CGFloat = 3

    /// What no face stands on: each frame grown by `margin`.
    var keepOut: [CGRect] { frames.map { $0.insetBy(dx: -Self.margin, dy: -Self.margin) } }

    /// The logo's and the (i)'s margins from the map view's safe area's
    /// top-leading corner (Mapbox's `topLeading`), the bar's foot: the logo
    /// under the name, the (i) — a small glyph at the foot of a 44-point button
    /// — just after it, centred on it. The logo is laid out at Mapbox's size and
    /// drawn smaller about its middle.
    ///
    /// ⚠️ THE MARKS STAY THE MAP'S OWN VIEWS, seen through the bar: Mapbox lays
    /// them out again at every change of its options, so they cannot live in the
    /// bar, and hiding them for a copy needs Mapbox's agreement.
    static func marks(
        nameLeading: CGFloat, logo: CGSize = CGSize(width: 85, height: 21)
    ) -> (logo: CGPoint, info: CGPoint) {
        let button: CGFloat = 44, glyphMiddle: CGFloat = 36
        let drawn = CGSize(width: logo.width * logoScale, height: logo.height * logoScale)
        let info = CGPoint(
            x: nameLeading + drawn.width + infoGap + infoSide / 2 - button / 2,
            y: -marksRise + drawn.height / 2 - glyphMiddle
        )
        let place = CGPoint(
            x: nameLeading - (logo.width - drawn.width) / 2, y: -marksRise - (logo.height - drawn.height) / 2
        )
        return (place, info)
    }

    /// Stands the marks under `chrome`'s place name, or at the map's own foot.
    ///
    /// ⚠️ A MAP WITH NO BAR HAS NO CHROME (the "On the map" sheet's preview,
    /// #3102): the bar's margins rise over the map's edge, so the marks would
    /// be cut off there, and Mapbox's terms want them seen.
    static func placeMarks(under chrome: MapCalmChrome?, in ornaments: inout OrnamentOptions) {
        let position: OrnamentPosition = chrome == nil ? .bottomLeading : .topLeading
        let places = chrome.map { marks(nameLeading: $0.nameLeading) }
            // The logo at Mapbox's size, the (i)'s glyph just after it.
            ?? (logo: CGPoint(x: 12, y: 6), info: CGPoint(x: 89, y: 5))
        ornaments.logo.position = position
        ornaments.logo.margins = places.logo
        ornaments.attributionButton.position = position
        ornaments.attributionButton.margins = places.info
    }
}

extension MapboxCanvas {
    /// The chrome (#2921) read again: the faces keep off it, the Mapbox
    /// marks stand under the place's name, the (i) in grey.
    func refreshCalmChrome() {
        // The reticle follows the chrome (`MapboxCanvas+FreeNav`).
        refreshFreeNavReticle()
        guard let chrome = calmChrome?() else { return }
        faces.keepOut = chrome.keepOut
        let standing = mapView.ornaments.options
        var ornaments = standing
        MapCalmChrome.placeMarks(under: chrome, in: &ornaments)
        guard ornaments != standing else { return }
        mapView.ornaments.options = ornaments
        sizeMarks()
        applyInfoInk(animated: false)
    }

    /// What a tap on the (i) opens.
    func openInfo() {
        for case let button as UIButton in mapView.ornaments.attributionButton.subviews {
            button.sendActions(for: .primaryActionTriggered)
        }
    }

    /// The marks small enough for the bar (#3268). The (i) keeps its 44-point
    /// button: only what it draws is smaller.
    func sizeMarks() {
        mapView.ornaments.logoView.transform = CGAffineTransform(
            scaleX: MapCalmChrome.logoScale, y: MapCalmChrome.logoScale
        )
        for case let button as UIButton in mapView.ornaments.attributionButton.subviews {
            button.setPreferredSymbolConfiguration(
                UIImage.SymbolConfiguration(pointSize: MapCalmChrome.infoPointSize), forImageIn: .normal
            )
        }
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
