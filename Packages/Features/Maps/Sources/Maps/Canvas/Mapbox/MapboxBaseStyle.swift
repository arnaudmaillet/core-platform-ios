import Foundation
import LaunchArguments

/// What the Mapbox engine's base map looks like (#2612, epic #2607): Mapbox's
/// Standard style, plainer — a muted base (#2582).
///
/// - **Theme:** `faded` by default; `monochrome` with `-mapbox-theme
///   monochrome`. The owner chooses between the two.
/// - **Off:** points of interest, transit, and 3D objects (buildings,
///   landmarks, trees). The map is about the posts on it. With the zoom tilt
///   (#2668, `-map-zoom-tilt`), the buildings alone come up while the map is
///   tilted (`objects(shown:level:)`), in the theme's own quiet greys;
///   `-mapbox-3d landmarks|all` brings richer objects with them (#2747).
/// - **Road labels:** on, for the owner to judge; `-mapbox-road-labels-off`
///   takes them away.
/// - **Light:** `day`, or `night` in dark mode (`lightPreset`), switched on
///   every trait change.
///
/// The globe at world zoom is the Standard style's own projection, stated by
/// the adapter.
struct MapboxBaseStyle: Equatable, Sendable {
    enum Theme: String, Sendable {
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

    /// What comes up with the buildings while the map is tilted (#2747,
    /// `-mapbox-3d <level>`), for the owner to compare on the device. The
    /// level the owner picks becomes the default, and the flag goes.
    enum ThreeDLevel: String, Sendable, CaseIterable {
        /// The buildings alone: plain extrusions (today, the default).
        case plain
        /// The buildings, the landmarks' artist-made models and the trees.
        case landmarks
        /// Everything in `landmarks`, and the facades: windows, roof shapes
        /// and ground floors, only in a few cities' centres.
        case all

        /// The level `argument` names; anything else is `plain`.
        init(argument: String?) {
            self = argument.flatMap(Self.init(rawValue:)) ?? .plain
        }

        var showsLandmarks: Bool { self != .plain }
        var showsTrees: Bool { self != .plain }
        var showsFacades: Bool { self == .all }
    }

    /// The Standard style's import in every Mapbox style that uses it.
    static let importID = "basemap"

    var theme: Theme = .faded
    var showsRoadLabels = true
    var threeD: ThreeDLevel = .plain

    /// The base this launch asked for. Pure over `arguments`, for tests.
    static func launch(arguments: [String] = ProcessInfo.processInfo.arguments) -> MapboxBaseStyle {
        MapboxBaseStyle(
            theme: LaunchArgument.mapboxTheme.value(in: arguments).flatMap(Theme.init(rawValue:)) ?? .faded,
            showsRoadLabels: !LaunchArgument.mapboxRoadLabelsOff.isPassed(in: arguments),
            threeD: ThreeDLevel(argument: LaunchArgument.mapbox3D.value(in: arguments))
        )
    }

    /// The light the map is lit by, light or dark.
    static func lightPreset(dark: Bool) -> String { dark ? "night" : "day" }

    /// The 3D objects while the map is tilted (#2668): the buildings, in the
    /// theme's colours — faded or monochrome, lit by the day or the night
    /// like the rest of the base. At the `plain` level the trees, the
    /// landmarks' coloured models and the facades stay off: the map stays
    /// quiet under the posts. `landmarks` and `all` bring them in (#2747).
    ///
    /// Flat, the master switch alone takes every object away, whatever the
    /// level: the others keep their tilted values, unseen.
    ///
    /// Set apart from `configuration(dark:)`, key by key: a key the served
    /// Standard does not know fails its own call, never the base's. None of
    /// these keys is the theme, the light or a label's, so a switch leaves
    /// those as they are.
    static func objects(shown: Bool, level: ThreeDLevel = .plain) -> [String: Value] {
        guard shown else { return ["show3dObjects": .bool(false)] }
        return [
            "show3dObjects": .bool(true),
            "show3dTrees": .bool(level.showsTrees),
            "show3dLandmarks": .bool(level.showsLandmarks),
            "show3dFacades": .bool(level.showsFacades),
        ]
    }

    /// The 3D objects at this base's level.
    func tiltObjects(shown: Bool) -> [String: Value] {
        Self.objects(shown: shown, level: threeD)
    }

    /// Every configuration property the base sets, for the appearance.
    func configuration(dark: Bool) -> [String: Value] {
        [
            "theme": .string(theme.rawValue),
            "lightPreset": .string(Self.lightPreset(dark: dark)),
            "showPointOfInterestLabels": .bool(false),
            "showTransitLabels": .bool(false),
            "show3dObjects": .bool(false),
            "showRoadLabels": .bool(showsRoadLabels),
            "showPlaceLabels": .bool(true),
        ]
    }
}
