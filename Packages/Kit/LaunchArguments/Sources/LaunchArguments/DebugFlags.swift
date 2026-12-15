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
        Flag(argument: "-post-comment-bell", title: "Post comment bell",
             detail: "A text post's top bar gets a bell that follows its new comments, every post menu a "
                + "\"Turn on / off notifications\" row, and commenting turns the bell on (#2715)",
             appliesAtLaunch: true),
        Flag(argument: "-snap-layout-classic", title: "Snap: classic layout",
             detail: "A media post's full-screen page as it was before #2651: the like pill and the emote wheel in "
                 + "the column, the danmaku on the page, the author and actions in the toolbar",
             appliesAtLaunch: false),
        Flag(argument: "-snap-dark-reader", title: "Snap: dark reader",
             detail: "The full-screen reader is dark on every post: a text post on a dark ground, the bars dark "
                + "throughout, the sheets and the composer opened from it dark too (#2879)",
             appliesAtLaunch: false),
        Flag(argument: "-profile-many-tabs", title: "Profile: many tabs",
             detail: "Every profile gets six demo tabs (empty pages) beside its real ones, to see the selector "
                + "with many tabs: four slots, the arrows, the snap (#2694)",
             appliesAtLaunch: true),
        Flag(argument: "-map-edge-zoom", title: "Map: edge zoom",
             detail: "Slide up or down along either edge of the Mapbox map to zoom, a ruler of ticks and the level's "
                + "name in a glass bubble while you slide (#2668)",
             appliesAtLaunch: true),
        Flag(argument: "-map-zoom-tilt", title: "Map: zoom tilt",
             detail: "The Mapbox map tilts as you zoom in: flat to Neighbourhood, 45° at Street, the 3D buildings "
                + "only while tilted; zooming out lays it flat (#2668)",
             appliesAtLaunch: true),
        Flag(argument: "-map-snapped-nav", title: "Map: snapped navigation",
             detail: "A short swipe on the Mapbox map steps the halo, its sound and its preview to the next post in "
                + "that direction; a long drag pans freely, and snapped comes back after a second at rest (#2803)",
             appliesAtLaunch: true),
        Flag(argument: "-tab-swipe", title: "Swipe between tabs",
             detail: "Past the ends of Messages' and Profile's tabs, and from the map's right edge, a swipe brings "
                + "the tab beside, on black with the display's rounded corners (#2821)",
             appliesAtLaunch: true),
        Flag(argument: "-map-heard-media-large", title: "Map: the heard media large",
             detail: "The map's heard post, when it is a media, takes a third of the screen's width (4:5); the "
                + "other two of the top three a quarter more (#2811)",
             appliesAtLaunch: true),
        Flag(argument: "-map-spread-hidden", title: "Map: hidden posts spread",
             detail: "At region zoom, the posts a city's face hides spread into the free room around it, the most "
                + "popular nearest, never past a border or onto another place; they glide back as the map zooms in "
                + "(#2822)",
             appliesAtLaunch: true),
        Flag(argument: "-map-mvp", title: "Map: MVP",
             detail: "One gesture, one light, one focus (#2920): a quiet base map, the camera moves only for you, "
                + "one finger one meaning, authors on faces, next in the reader; overrides the free mode, the "
                + "automatic tilt and the snap-back",
             appliesAtLaunch: true),
        Flag(argument: "-map-style-picker", title: "Map: style picker",
             detail: "A small button on the map switches the base map's look live: Mapbox's styles, Standard's "
                + "themes and lights, our palette's steps, a Studio URL; a label names the choice (#2932)",
             appliesAtLaunch: false),
        Flag(argument: "-map-swipe-target", title: "Map: the swipe's target",
             detail: "While a snapped swipe is read, its target face lifts and the halo leans to it; a target off "
                + "the screen gets a short arc of the edge light (#2832)",
             appliesAtLaunch: true),
        Flag(argument: "-map-swipe-draw", title: "Map: draw the bow",
             detail: "A longer snapped swipe aims farther, one post per detent, a tick at each; a flick still "
                + "steps to the neighbour (#2832)",
             appliesAtLaunch: true),
        Flag(argument: "-map-swipe-target-tick", title: "Map: tick on the swipe's target",
             detail: "A tick each time the swipe's target changes under the finger (#2832)",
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
