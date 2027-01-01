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
        Flag(argument: "-snap-dark-reader", title: "Snap: dark reader",
             detail: "The full-screen reader is dark on every post: a text post on a dark ground, the bars dark "
                + "throughout, the sheets and the composer opened from it dark too (#2879)",
             appliesAtLaunch: false),
        Flag(argument: "-economy", title: "Economy: stakes, balance, Shop, country unlocks",
             detail: "Paused by default (#3094): a like is free and every country is open. On: a like stakes a point, "
                + "and the balance, the claim, the wallet, the Shop and the countries' locks are back",
             appliesAtLaunch: true),
        Flag(argument: "-reaction-toggle", title: "Economy: one stake per viewer",
             detail: "With the economy on: a tap on ♥ or on an emote gives it, a second takes it back, the like still "
                + "costing its point (#3084). Paused, this is always so, and free (#3095): the switch does nothing",
             appliesAtLaunch: false),
        Flag(argument: "-sheet-pace-off", title: "Sheets: UIKit's pace",
             detail: "Every sheet the app sets up is back on UIKit's spring, instead of opening in 0.2 s and "
                + "closing in 0.16 s on one curve (#3018)",
             appliesAtLaunch: false),
        Flag(argument: "-motion-pace-off", title: "Motion: each its old time",
             detail: "Toasts, the voice take, select mode, floating controls and the feed's side list are back on "
                + "their own times, instead of 0.2 s in and 0.16 s out for all (#3140)",
             appliesAtLaunch: false),
        Flag(argument: "-hero-split", title: "Hero: opening measure",
             detail: "Each post opened by a tap adds a line to a file: where the time goes from the finger's lift to "
                + "the first frame that moves. Performance > Share the Hero Log. Turn it off after (#3206)",
             appliesAtLaunch: true),
        Flag(argument: "-snap-sharp-settle-off", title: "Snap: UIKit's page landing",
             detail: "The full-screen reader's media pages are back on UIKit's paging spring, instead of the "
                + "reader's own landing: a burst as the finger lifts, then a brake (#3052, #3141)",
             appliesAtLaunch: false),
        Flag(argument: "-profile-many-tabs", title: "Profile: many tabs",
             detail: "Every profile gets twelve demo tabs (empty pages) beside its real ones, to see the selector "
                + "with too many tabs to fit: the scroll, the selection brought in (#2694, #2953)",
             appliesAtLaunch: true),
        Flag(argument: "-map-style-picker", title: "Map: style picker",
             detail: "A small button on the map switches the base map's look live: Mapbox's styles, Standard's "
                + "themes and lights, our palette's steps, a Studio URL; a label names the choice (#2932)",
             appliesAtLaunch: false),
        Flag(argument: "-map-text-hero", title: "Map: text posts through the hero",
             detail: "A text post opened on the map grows out of its marker and goes back into it, as a photo does, "
                + "instead of the push from the right; the row's text stories too (#3229)",
             appliesAtLaunch: false),
        Flag(argument: "-map-place-outlined", title: "Map: outlined place name",
             detail: "The place's name in the map's top bar wears the danmaku's outlined letters over a clear map, "
                + "instead of UIKit's own title on its soft edge (#3240). Taken at the map's next rest",
             appliesAtLaunch: false),
        Flag(argument: "-map-live-preview", title: "Map: preview while dragging",
             detail: "The preview opens as soon as the map slows down, even with the finger still down, and stays on "
                + "its post till the lift, instead of waiting for it (#3249)",
             appliesAtLaunch: false),
        Flag(argument: "-media-wall", title: "Map: the wall of media",
             detail: "A small button on the map opens a wall of media: three columns, up and down freely, to the "
                + "side by one or two columns. The way in from the globe comes later (#3244)",
             appliesAtLaunch: false),
        Flag(argument: "-trigger-button", title: "Debug button: toasts and notifications",
             detail: "A small button over every screen, to drag where it is out of the way. Its menu fires the app's "
                + "toasts and local notifications on the screen under test, now or after a delay (#3223)",
             appliesAtLaunch: false),
        Flag(argument: "-viewport-share", title: "Viewport share trace",
             detail: "Logs the half-the-display playback measure (#1914)", appliesAtLaunch: false),
        Flag(argument: "-pull-refresh-trace", title: "Pull to refresh trace",
             detail: "Logs each pull's overscroll and finger travel at the full ring, the tick and the refresh (#2235)",
             appliesAtLaunch: true),
        Flag(argument: "-media-cover-spin", title: "Snap: turning sound cover",
             detail: "A media page's sound cover is round and turns while the sound plays, instead of a still "
                + "rounded square (#3143)",
             appliesAtLaunch: false),
        Flag(argument: "-still-video-backdrop", title: "Still video backdrops",
             detail: "Video tiles' frosted backdrop stays a still", appliesAtLaunch: false),
        Flag(argument: "-top-fade-trace", title: "Titled top-edge trace",
             detail: "Logs each titled list's first content against the soft fade, and the fade's frames (#2240)",
             appliesAtLaunch: false),
        Flag(argument: "-idle-calm-off", title: "Idle calm off",
             detail: "Endless decoration never rests when untouched (#580)", appliesAtLaunch: true),
        Flag(argument: "-mock-new-account", title: "Mock: new account",
             detail: "Your own profile lists none of the mock's posts, as on the day an account is made: the "
                + "invitation to a first post (#3115). What you publish shows",
             appliesAtLaunch: false),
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
