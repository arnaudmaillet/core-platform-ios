import CoreLocation
import Foundation
@preconcurrency import MapboxMaps
import UIKit

/// The countries' borders on Mapbox (#2613, step 5 of the epic #2607; drawn
/// from Mapbox Countries v1 since #2772): `mapbox.country-boundaries-v1` as a
/// vector source — high-resolution polygons, sharp at every zoom, where our
/// Natural Earth 1:50m atlas drifted off the coasts and borders zoomed in —
/// drawn by a `FillLayer` and a `LineLayer` in the Standard style's `middle`
/// slot: over the roads, under the labels. Our atlas (`CountryAtlas`) stays
/// the logic: a post's country, the locks, the shop.
///
/// - **One worldview, the base map's** (`worldview`): the tiles hold several
///   versions of some borders, one per worldview, and every layer keeps only
///   the features drawn for every worldview (`all`) or for Mapbox's default
///   (`US`), the one the Standard base map draws its own admin borders with
///   — so ours and its never disagree. No "no worldview" exists.
/// - **Disputed areas belong to nobody**: kept off the countries' layers,
///   drawn alone as a discreet dashed line, never shaded, never lifted, and a
///   tap on one selects nothing (`disputedFillLayer`).
/// - **Locked** is a feature state (`lockedKey`), set per country from the
///   account's access: shaded and rimmed in white. An open country is a faint
///   dark border only.
/// - **The same colours light and dark**: the layers are emissive
///   (`*-emissive-strength` 1), so the Standard style's night light does not
///   dim them.
/// - **Feature ids are the ISO codes** (`promoteId` `iso_3166_1`): the
///   feature state, the tap and the lift all name a country by its code, the
///   atlas's own.
enum MapboxCountrySpec {
    static let sourceID = "countries"
    /// Mapbox Countries v1: free for any Mapbox account.
    static let tilesetURL = "mapbox://mapbox.country-boundaries-v1"
    /// The tileset's one source layer.
    static let sourceLayer = "country_boundaries"
    static let fillLayerID = "countries-fill"
    static let lineLayerID = "countries-line"
    static let disputedFillLayerID = "countries-disputed-fill"
    static let disputedLineLayerID = "countries-disputed-line"
    /// A feature's ISO 3166-1 alpha-2 code.
    static let codeKey = "iso_3166_1"
    static let worldviewKey = "worldview"
    static let disputedKey = "disputed"
    static let lockedKey = "locked"
    /// The one worldview shipped: Mapbox's default, the Standard base map's.
    /// A worldview by App Store region is not here (#2772).
    static let worldview = "US"

    // MARK: The look

    /// A locked country's shade: `UIColor(white: 0.05, alpha: 0.28)`.
    static let lockedFill = UIColor(white: 0.05, alpha: 0.28)
    /// A locked country's border: white at 0.55.
    static let lockedLine = UIColor.white.withAlphaComponent(0.55)
    /// An open country's border: black at 0.22.
    static let openLine = UIColor.black.withAlphaComponent(0.22)
    /// The scale the borders' widths are drawn at: a 1 pt border reads about
    /// 2.5 pt on screen, the weight the country outlines were designed at
    /// (measured on the simulator's captures, 2026-11-30).
    static let strokeScale: Double = 2.5
    /// The border, 1, as it reads on screen.
    static let lineWidth: Double = 1 * strokeScale
    /// A disputed area's dashed line: an open border's colour, its dashes and
    /// gaps in line widths.
    static let disputedDash: [Double] = [1.5, 1.5]

    // MARK: The source

    /// The tileset, its features keyed by their ISO code.
    static func source() -> VectorSource {
        var source = VectorSource(id: sourceID)
        source.url = tilesetURL
        source.promoteId2 = .byLayer([sourceLayer: .constant(codeKey)])
        return source
    }

    // MARK: The filters, as the style JSON writes them

    /// Drawn in the shipped worldview: for every worldview (`all`) or ours
    /// (`worldview` may list several, so a substring test).
    static var inWorldviewJSON: [Any] {
        ["any", ["==", ["get", worldviewKey], "all"], ["in", worldview, ["get", worldviewKey]]]
    }

    /// `disputed` as text: the tileset writes "true" or "false".
    static func disputedJSON(_ isDisputed: Bool) -> [Any] {
        [isDisputed ? "==" : "!=", ["to-string", ["get", disputedKey]], "true"]
    }

    /// The countries: in the worldview, not disputed.
    static var countryFilterJSON: [Any] { ["all", inWorldviewJSON, disputedJSON(false)] }

    /// The disputed areas: in the worldview, disputed.
    static var disputedFilterJSON: [Any] { ["all", inWorldviewJSON, disputedJSON(true)] }

    /// One country (the lift's), as the countries' filter keeps it.
    static func countryFilterJSON(code: String) -> [Any] {
        ["all", ["==", ["get", codeKey], code], inWorldviewJSON, disputedJSON(false)]
    }

    /// A filter from its JSON: the one written at run time and the one a layer
    /// is made with are the same by construction.
    static func expression(_ json: [Any]) -> Exp? {
        guard let data = try? JSONSerialization.data(withJSONObject: json) else { return nil }
        return try? JSONDecoder().decode(Exp.self, from: data)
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
        layer.sourceLayer = sourceLayer
        layer.filter = expression(countryFilterJSON)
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
        layer.sourceLayer = sourceLayer
        layer.filter = expression(countryFilterJSON)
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

    /// A disputed area, transparent: there only so a tap on it lands on
    /// nobody's land (`MapboxCanvas.installCountryTaps`) rather than falling
    /// through to the atlas's country under it.
    static func disputedFillLayer() -> FillLayer {
        var layer = FillLayer(id: disputedFillLayerID, source: sourceID)
        layer.sourceLayer = sourceLayer
        layer.filter = expression(disputedFilterJSON)
        layer.slot = .middle
        layer.fillColor = .constant(StyleColor(UIColor.clear))
        return layer
    }

    /// A disputed area's outline: a discreet dashed line, the same locked or
    /// not — no shade, no country colour, no label.
    static func disputedLineLayer() -> LineLayer {
        var layer = LineLayer(id: disputedLineLayerID, source: sourceID)
        layer.sourceLayer = sourceLayer
        layer.filter = expression(disputedFilterJSON)
        layer.slot = .middle
        layer.lineColor = .constant(StyleColor(openLine))
        layer.lineWidth = .constant(lineWidth)
        layer.lineDasharray = .constant(disputedDash)
        layer.lineEmissiveStrength = .constant(1)
        return layer
    }

    /// The layers the borders draw with, bottom to top.
    static func borderLayers() -> [any Layer] {
        [fillLayer(), lineLayer(), disputedFillLayer(), disputedLineLayer()]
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
