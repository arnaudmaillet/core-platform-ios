import Foundation
import LaunchArguments

/// What the Mapbox engine's base map looks like (#2612, epic #2607): Mapbox's
/// Standard style, plainer — a muted base (#2582).
///
/// - **Theme:** `faded` by default; `monochrome` with `-mapbox-theme
///   monochrome`. The owner chooses between the two.
/// - **Off:** points of interest, transit, and 3D objects (buildings,
///   landmarks, trees). The map is about the posts on it. With the zoom tilt
///   (#2668, `-map-zoom-tilt`), the buildings come up while the map is
///   tilted (`objects(shown:)`), in the theme's own quiet greys, with the
///   landmarks' models and the trees (#2747, the owner's pick); no facades.
/// - **Road labels:** on, for the owner to judge; `-mapbox-road-labels-off`
///   takes them away.
/// - **Light:** `day`, or `night` in dark mode (`lightPreset`), switched on
///   every trait change.
///
/// The globe at world zoom is the Standard style's own projection, stated by
/// the adapter.
///
/// **The MVP's diet** (#2921, `-map-mvp`, `isCalm`): no road or place labels
/// of Mapbox's, our own by zoom, and a palette clear of the halo's hues
/// (`MapboxCalmBase`). The flag off, the base is as above.
struct MapboxBaseStyle: Equatable, Sendable {
    enum Theme: String, CaseIterable, Sendable {
        /// Standard's own colours: the debug style picker's (#2932), or
        /// `-mapbox-theme default`.
        case `default`
        case faded
        case monochrome
    }

    /// One of the Standard style's configuration values.
    enum Value: Equatable, Sendable {
        case string(String)
        case bool(Bool)

        var any: Any {
            switch self {
            case .string(let text): text
            case .bool(let flag): flag
            }
        }
    }

    /// The Standard style's import in every Mapbox style that uses it.
    static let importID = "basemap"

    var theme: Theme = .faded
    var showsRoadLabels = true
    /// The MVP's diet (#2921): `MapboxCalmBase` over the base.
    var isCalm = false

    /// The base this launch asked for. Pure over `arguments` and `mvp`, for
    /// tests.
    static func launch(
        arguments: [String] = ProcessInfo.processInfo.arguments, mvp: Bool = MapFlags.mvp
    ) -> MapboxBaseStyle {
        MapboxBaseStyle(
            theme: LaunchArgument.mapboxTheme.value(in: arguments).flatMap(Theme.init(rawValue:)) ?? .faded,
            showsRoadLabels: !LaunchArgument.mapboxRoadLabelsOff.isPassed(in: arguments),
            isCalm: mvp
        )
    }

    /// The light the map is lit by, light or dark.
    static func lightPreset(dark: Bool) -> String { dark ? "night" : "day" }

    /// The 3D objects while the map is tilted (#2668): the buildings, in the
    /// theme's colours — faded or monochrome, lit by the day or the night
    /// like the rest of the base — with the landmarks' artist-made models
    /// and the trees (the owner's pick on the device, 2026-12-06, #2747:
    /// "landmarks par défaut"). The facades stay off: only a few cities'
    /// centres have them, and they cost the most.
    ///
    /// Flat, the master switch alone takes every object away: the others
    /// keep their tilted values, unseen.
    ///
    /// Set apart from `configuration(dark:)`, key by key: a key the served
    /// Standard does not know fails its own call, never the base's. None of
    /// these keys is the theme, the light or a label's, so a switch leaves
    /// those as they are.
    static func objects(shown: Bool) -> [String: Value] {
        guard shown else { return ["show3dObjects": .bool(false)] }
        return [
            "show3dObjects": .bool(true),
            "show3dTrees": .bool(true),
            "show3dLandmarks": .bool(true),
            "show3dFacades": .bool(false),
        ]
    }

    /// The 3D objects while tilted, or none once flat.
    func tiltObjects(shown: Bool) -> [String: Value] {
        Self.objects(shown: shown)
    }

    /// Every configuration property the base sets, for the appearance.
    func configuration(dark: Bool) -> [String: Value] {
        let base: [String: Value] = [
            "theme": .string(theme.rawValue),
            "lightPreset": .string(Self.lightPreset(dark: dark)),
            "showPointOfInterestLabels": .bool(false),
            "showTransitLabels": .bool(false),
            "show3dObjects": .bool(false),
            "showRoadLabels": .bool(showsRoadLabels),
            "showPlaceLabels": .bool(true),
            // The countries' borders are ours alone (#2772, the owner).
            "showAdminBoundaries": .bool(false),
        ]
        guard isCalm else { return base }
        return base.merging(MapboxCalmBase.configuration(dark: dark)) { _, calm in calm }
    }
}
