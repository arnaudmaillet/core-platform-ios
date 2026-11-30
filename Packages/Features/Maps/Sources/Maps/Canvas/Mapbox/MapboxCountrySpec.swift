#if DEBUG
import CoreLocation
@preconcurrency import MapboxMaps
import UIKit

/// The countries' borders on Mapbox (#2613, step 5 of the epic #2607): our own
/// `countries.json` (`CountryAtlas`) as a `GeoJSONSource` — so the worldview
/// stays ours, not `mapbox.country-boundaries-v1` — drawn by a `FillLayer`
/// and a `LineLayer` in the Standard style's `middle` slot: over the roads,
/// under the labels, where MapKit draws them (`.aboveRoads`).
///
/// - **Locked** is a feature state (`lockedKey`), set per country from the
///   account's access: shaded and rimmed in white, as `CountryRenderer` draws
///   it. An open country is a faint dark border only.
/// - **The same colours light and dark**, as on MapKit: the layers are
///   emissive (`*-emissive-strength` 1), so the Standard style's night light
///   does not dim them.
/// - **Feature ids are the ISO codes** (`promoteId` `code`): the feature
///   state, the tap and the lift all name a country by its code.
enum MapboxCountrySpec {
    static let sourceID = "countries"
    static let fillLayerID = "countries-fill"
    static let lineLayerID = "countries-line"
    static let codeKey = "code"
    static let lockedKey = "locked"

    // MARK: MapKit's look (`CountryRenderer.applyStyle`)

    /// A locked country's shade: `UIColor(white: 0.05, alpha: 0.28)`.
    static let lockedFill = UIColor(white: 0.05, alpha: 0.28)
    /// A locked country's border: white at 0.55.
    static let lockedLine = UIColor.white.withAlphaComponent(0.55)
    /// An open country's border: black at 0.22.
    static let openLine = UIColor.black.withAlphaComponent(0.22)
    /// How much wider MapKit draws an overlay's `lineWidth` on screen than
    /// Mapbox draws the same number. Measured on the simulator's captures
    /// (2026-11-30): the lift's 1.5 rim is about 4 pt wide on MapKit and
    /// 1.5 pt on Mapbox, and its 1 pt borders read about 2.5 pt. Every width
    /// taken from `CountryRenderer` is scaled by it, so the two maps match on
    /// screen rather than in code.
    static let mapKitStrokeScale: Double = 2.5
    /// MapKit's border, 1, as it reads on screen.
    static let lineWidth: Double = 1 * mapKitStrokeScale

    // MARK: The source

    /// One country's feature: its outline (each polygon an outer ring and its
    /// holes, in the atlas's order) and its code.
    static func feature(for country: CountryAtlas.Country) -> Feature {
        let polygons = country.polygons.filter { ($0.first?.count ?? 0) >= 3 }
        var feature = Feature(geometry: .multiPolygon(MultiPolygon(polygons)))
        feature.identifier = .string(country.code)
        feature.properties = [codeKey: .string(country.code)]
        return feature
    }

    /// Every country's feature. Pure, and safe off the main thread: 52k
    /// points are built there, never on the map's turn.
    static func features(for countries: [CountryAtlas.Country]) -> FeatureCollection {
        FeatureCollection(features: countries.map(feature(for:)))
    }

    /// The source, empty until the atlas is decoded.
    static func source() -> GeoJSONSource {
        var source = GeoJSONSource(id: sourceID)
        source.data = .featureCollection(FeatureCollection(features: []))
        source.promoteId2 = .constant(codeKey)
        return source
    }

    // MARK: The layers

    /// `locked` as the feature state says, false until it does.
    static var isLocked: Exp {
        Exp(.boolean) { Exp(.featureState) { lockedKey }; false }
    }

    /// The shade: a locked country's, nothing on an open one. Also what a tap
    /// on a country lands on (`TapInteraction`): an open country is there too,
    /// transparent.
    static func fillLayer() -> FillLayer {
        var layer = FillLayer(id: fillLayerID, source: sourceID)
        layer.slot = .middle
        layer.fillColor = .expression(Exp(.switchCase) {
            isLocked
            lockedFill
            UIColor.clear
        })
        layer.fillEmissiveStrength = .constant(1)
        return layer
    }

    /// The border: white on a locked country, a faint dark line on an open one.
    static func lineLayer() -> LineLayer {
        var layer = LineLayer(id: lineLayerID, source: sourceID)
        layer.slot = .middle
        layer.lineColor = .expression(Exp(.switchCase) {
            isLocked
            lockedLine
            openLine
        })
        layer.lineWidth = .constant(lineWidth)
        layer.lineJoin = .constant(.round)
        layer.lineEmissiveStrength = .constant(1)
        return layer
    }

    // MARK: Locked, as feature state

    /// Whether each of `codes` is locked for `access` (nil: every country
    /// open, nothing sold — the fleet).
    @MainActor
    static func lockedStates(for codes: [String], access: (any CountryAccess)?) -> [String: Bool] {
        var states: [String: Bool] = [:]
        for code in codes { states[code] = access.map { !$0.isUnlocked(code) } ?? false }
        return states
    }

    /// The feature states to set to go from `applied` to `wanted`: only the
    /// countries whose lock changed (an unlock is one call, not 237).
    static func stateChanges(from applied: [String: Bool], to wanted: [String: Bool]) -> [String: Bool] {
        wanted.filter { applied[$0.key] != $0.value }
    }
}
#endif
