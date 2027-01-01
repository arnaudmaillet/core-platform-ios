import Foundation

// ⚠️ THE WHOLE FILE: DEBUG only — the map's style picker (#2932) is a tool to
// choose the base map by eye, never part of the shipped app.
#if DEBUG

/// One look of the base map the debug style picker can show (#2932): a
/// Mapbox style, and for the Standard styles a theme and a light.
/// Pure, for tests; `MapStylePicker` applies it to the map.
///
/// The shipped look (`shipped(for:)`) is exactly the map's configuration
/// without the picker (`MapboxBaseStyle.configuration(dark:)`), key by key.
struct MapStylePick: Equatable, Sendable {
    /// A Mapbox style.
    enum Style: Equatable, Sendable {
        /// Mapbox's recommended, configurable styles: they take our
        /// configuration (the light, the labels).
        case standard, standardSatellite
        /// The classic styles, no longer maintained by Mapbox: their own
        /// labels and roads, none of our configuration. To compare looks.
        case streets, outdoors, light, dark, satellite, satelliteStreets, navigationDay, navigationNight
        /// A style made in Mapbox Studio, by its URL.
        case url(String)

        static let listed: [Style] = [
            .standard, .standardSatellite, .streets, .outdoors, .light, .dark, .satellite, .satelliteStreets,
            .navigationDay, .navigationNight,
        ]

        /// The style's URL.
        var uri: String {
            switch self {
            case .standard: "mapbox://styles/mapbox/standard"
            case .standardSatellite: "mapbox://styles/mapbox/standard-satellite"
            case .streets: "mapbox://styles/mapbox/streets-v12"
            case .outdoors: "mapbox://styles/mapbox/outdoors-v12"
            case .light: "mapbox://styles/mapbox/light-v11"
            case .dark: "mapbox://styles/mapbox/dark-v11"
            case .satellite: "mapbox://styles/mapbox/satellite-v9"
            case .satelliteStreets: "mapbox://styles/mapbox/satellite-streets-v12"
            case .navigationDay: "mapbox://styles/mapbox/navigation-day-v1"
            case .navigationNight: "mapbox://styles/mapbox/navigation-night-v1"
            case .url(let url): url
            }
        }

        /// The word a launch argument and the saved choice use.
        var token: String {
            switch self {
            case .standard: "standard"
            case .standardSatellite: "standard-satellite"
            case .streets: "streets"
            case .outdoors: "outdoors"
            case .light: "light"
            case .dark: "dark"
            case .satellite: "satellite"
            case .satelliteStreets: "satellite-streets"
            case .navigationDay: "navigation-day"
            case .navigationNight: "navigation-night"
            case .url(let url): url
            }
        }

        init?(token: String) {
            if token.contains("://") {
                self = .url(token)
                return
            }
            guard let style = Self.listed.first(where: { $0.token == token }) else { return nil }
            self = style
        }

        var title: String {
            switch self {
            case .standard: "Standard"
            case .standardSatellite: "Standard Satellite"
            case .streets: "Streets"
            case .outdoors: "Outdoors"
            case .light: "Light"
            case .dark: "Dark"
            case .satellite: "Satellite"
            case .satelliteStreets: "Satellite Streets"
            case .navigationDay: "Navigation Day"
            case .navigationNight: "Navigation Night"
            case .url(let url): "Studio " + Self.shortName(url)
            }
        }

        /// A Studio URL's `user/style`, or its host and last path component:
        /// never its query, where an access token may ride.
        static func shortName(_ url: String) -> String {
            guard let parsed = URL(string: url) else { return "style" }
            if parsed.scheme == "mapbox" {
                return parsed.pathComponents.filter { $0 != "/" }.suffix(2).joined(separator: "/")
            }
            return [parsed.host ?? "", parsed.lastPathComponent].filter { !$0.isEmpty }.joined(separator: "/")
        }

        /// The Standard style's whole configuration: the theme and the light.
        var isStandard: Bool { self == .standard }

        /// Whether the style takes a configuration of ours at all: the
        /// Standard styles, and a Studio style (most import Standard; a key
        /// it does not know fails its own call).
        var isConfigurable: Bool {
            switch self {
            case .standard, .standardSatellite, .url: true
            default: false
            }
        }
    }

    /// The light the Standard styles are lit by.
    enum Light: String, CaseIterable, Sendable {
        /// The map's own rule: day, or night in dark mode.
        case automatic = "auto"
        case dawn, day, dusk, night
    }

    var style: Style
    var theme: MapboxBaseStyle.Theme
    var light: Light

    /// The look the map ships with for `base`: Standard, its theme, its own
    /// light.
    static func shipped(for base: MapboxBaseStyle) -> MapStylePick {
        MapStylePick(style: .standard, theme: base.theme, light: .automatic)
    }

    /// Mapbox Studio's style, by its URL.
    var isStudio: Bool {
        if case .url = style { return true }
        return false
    }

    // MARK: Token

    /// `style,theme,light`: `standard,default,dusk`, or a Studio URL first.
    /// What the launch argument takes and the choice is saved as.
    var token: String {
        [style.token, theme.rawValue, light.rawValue].joined(separator: ",")
    }

    /// The pick `token` names; a missing or unknown word keeps `shipped`'s.
    static func parse(_ token: String, shipped: MapStylePick) -> MapStylePick {
        let words = token.split(separator: ",", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        func word(_ index: Int) -> String { words.indices.contains(index) ? words[index] : "" }
        return MapStylePick(
            style: Style(token: word(0)) ?? shipped.style,
            theme: MapboxBaseStyle.Theme(rawValue: word(1)) ?? shipped.theme,
            light: Light(rawValue: word(2)) ?? shipped.light
        )
    }

    // MARK: What the map shows

    /// "Standard · default · dusk": the panel's and the bug report's words.
    /// Only the style for one that takes none of the rest.
    var label: String {
        switch style {
        case .standard:
            [style.title, theme.rawValue, light.rawValue].joined(separator: " · ")
        case .standardSatellite, .url:
            [style.title, light.rawValue].joined(separator: " · ")
        default:
            style.title
        }
    }

    /// The keys Standard Satellite takes (Mapbox 11.36,
    /// `MapStyle.standardSatellite`): the light, the labels, the roads.
    static let satelliteKeys: Set<String> = [
        "lightPreset", "showPointOfInterestLabels", "showTransitLabels", "showPlaceLabels", "showRoadLabels",
        "showPedestrianRoads", "showAdminBoundaries"
    ]

    /// The style's configuration for this pick over `base`, light or dark:
    /// `base`'s labels and switches, this pick's theme and light.
    /// Empty for a style that takes none.
    func configuration(base: MapboxBaseStyle, dark: Bool) -> [String: MapboxBaseStyle.Value] {
        guard style.isConfigurable else { return [:] }
        var configs = base.configuration(dark: dark)
        configs["theme"] = .string(theme.rawValue)
        if light != .automatic { configs["lightPreset"] = .string(light.rawValue) }
        guard style == .standardSatellite else { return configs }
        return configs.filter { Self.satelliteKeys.contains($0.key) }
    }

    /// The keys to set to go from the configuration `applied` to `target`.
    ///
    /// ⚠️ ONE KEY AT A TIME: the batch setter puts the rest of the import back
    /// to Standard's defaults (Mapbox 11.36, the trap in
    /// `MapboxCanvas+ZoomTilt`) — the 3D objects among them.
    static func changes(from applied: [String: MapboxBaseStyle.Value], to target: [String: MapboxBaseStyle.Value])
        -> [String: MapboxBaseStyle.Value] {
        target.filter { applied[$0.key] != $0.value }
    }
}

#endif
