import Foundation

/// The app's DEBUG feature switches (#2132): what used to be a launch
/// argument alone — `-viewport-share`, `-idle-calm-off`, … — read in one
/// place, so the debug dashboard can turn each on for good.
///
/// - **The launch argument wins** when it is passed: a QA run, a script and
///   a UI test behave exactly as before.
/// - **DEBUG:** without the argument, the dashboard's persisted switch.
/// - **Release:** the argument alone, as before — nothing persisted is read.
public enum DebugFlags {
    public struct Flag: Sendable, Identifiable, Equatable {
        /// The launch argument, `-viewport-share`.
        public let argument: String
        public let title: String
        /// What turning it on does, in a line.
        public let detail: String
        /// Read once at launch (a `static let`, the app's environment): the
        /// switch takes effect on the next launch.
        public let appliesAtLaunch: Bool
        public var id: String { argument }
    }

    /// Every switchable flag. A flag read anywhere else than through
    /// `isOn(_:)` cannot be switched, so a new one is added here and read
    /// through it.
    public static let all: [Flag] = [
        Flag(argument: "-group-chats", title: "Group chats",
             detail: "Groups in Messages: create, inbox rows, senders, the info screen (#2211)", appliesAtLaunch: true),
        Flag(argument: "-channels", title: "Channels",
             detail: "Channels: in Chats, made from the + menu and the inbox search, and their showcases on the feed and the map (#2211)",
             appliesAtLaunch: true),
        Flag(argument: "-voice-posts", title: "Voice posts",
             detail: "A text post's caption can be a voice: drawn on every surface, recorded in the composer (#2204)",
             appliesAtLaunch: true),
        Flag(argument: "-snap-layout-classic", title: "Snap: classic layout",
             detail: "A media post's full-screen page as it was before #2651: the like pill and the emote wheel in "
                 + "the column, the danmaku on the page, the author and actions in the toolbar",
             appliesAtLaunch: false),
        Flag(argument: "-map-emphasis-default", title: "Map: default emphasis",
             detail: "The map's base keeps MapKit's default colours instead of the muted ones, to compare (#2582)",
             appliesAtLaunch: true),
        Flag(argument: "-map-engine-mapbox", title: "Map: Mapbox engine",
             detail: "The Explore map draws with Mapbox instead of MapKit, for the comparison (#2607). Needs the Mapbox token in the build",
             appliesAtLaunch: true),
        Flag(argument: "-map-packed-markers", title: "Map: packed faces",
             detail: "Mapbox's markers become packed faces and dots drawn in Metal, reflowing on springs "
                + "(#2628); a media post's face a rounded square, the others round (#2648); the three most popular "
                + "in view bigger by rank, videos animated from their sheets, and no featured preview (#2637, "
                + "#2645). Needs the Mapbox engine",
             appliesAtLaunch: true),
        Flag(argument: "-map-face-circles", title: "Map: face circles",
             detail: "The packed faces are all circles, as before #2648: no rounded square for a media post (the "
                + "default). Needs the packed faces",
             appliesAtLaunch: true),
        Flag(argument: "-map-edge-zoom", title: "Map: edge zoom",
             detail: "Slide up or down along either edge of the Mapbox map to zoom, a ruler of ticks and the level's "
                + "name in a glass bubble while you slide (#2668). Needs the Mapbox engine",
             appliesAtLaunch: true),
        Flag(argument: "-map-zoom-tilt", title: "Map: zoom tilt",
             detail: "The Mapbox map tilts as you zoom in: flat to Neighbourhood, 45° at Street, the 3D buildings "
                + "only while tilted; zooming out lays it flat (#2668). Needs the Mapbox engine",
             appliesAtLaunch: true),
        Flag(argument: "-viewport-share", title: "Viewport share trace",
             detail: "Logs the half-the-display playback measure (#1914)", appliesAtLaunch: false),
        Flag(argument: "-pull-refresh-trace", title: "Pull to refresh trace",
             detail: "Logs each pull's overscroll and finger travel at the full ring, the tick and the refresh (#2235)",
             appliesAtLaunch: true),
        Flag(argument: "-still-video-backdrop", title: "Still video backdrops",
             detail: "Video tiles' frosted backdrop stays a still", appliesAtLaunch: false),
        Flag(argument: "-text-reveal-plain", title: "Plain text-post push",
             detail: "Text posts open with the native push, no window", appliesAtLaunch: false),
        Flag(argument: "-top-fade-trace", title: "Titled top-edge trace",
             detail: "Logs each titled list's first content against the soft fade, and the fade's frames (#2240)",
             appliesAtLaunch: false),
        Flag(argument: "-top-fade-clearance-off", title: "Titled top-edge clearance off",
             detail: "Titled lists start at the bar again, inside the soft fade: the before of #2240",
             appliesAtLaunch: true),
        Flag(argument: "-idle-calm-off", title: "Idle calm off",
             detail: "Endless decoration never rests when untouched (#580)", appliesAtLaunch: true),
        Flag(argument: "-video-cache-remote", title: "Remote mock clips",
             detail: "The mock serves its clips from the network", appliesAtLaunch: true),
        Flag(argument: "-sound-cache-remote", title: "Remote mock sounds",
             detail: "The mock serves its songs from the network", appliesAtLaunch: true),
        Flag(argument: "-console-capture", title: "Console capture from launch",
             detail: "Logs keeps print, stdout and stderr from the first line", appliesAtLaunch: true),
        Flag(argument: "-use-local-fleet", title: "Local fleet",
             detail: "Talks to a local backend instead of the mock", appliesAtLaunch: true),
    ]

    /// Whether `argument` is on: passed at launch, or (DEBUG) switched on.
    public static func isOn(_ argument: String, arguments: [String] = ProcessInfo.processInfo.arguments,
                            defaults: UserDefaults = .standard) -> Bool {
        if arguments.contains(argument) { return true }
        #if DEBUG
        return defaults.bool(forKey: key(argument))
        #else
        return false
        #endif
    }

    #if DEBUG
    /// Whether the launch argument itself turns it on: the switch cannot
    /// turn it off.
    public static func isPassedAtLaunch(_ argument: String,
                                        arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        arguments.contains(argument)
    }

    public static func set(_ argument: String, on: Bool, defaults: UserDefaults = .standard) {
        if on {
            defaults.set(true, forKey: key(argument))
        } else {
            defaults.removeObject(forKey: key(argument))
        }
    }

    /// Every switch back to off.
    public static func reset(defaults: UserDefaults = .standard) {
        all.forEach { defaults.removeObject(forKey: key($0.argument)) }
    }
    #endif

    static func key(_ argument: String) -> String { "debugFlag\(argument)" }
}
