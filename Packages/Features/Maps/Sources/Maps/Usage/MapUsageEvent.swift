import Foundation

// The map's usage measure (#2935, epic #2920; NOT behind `-map-mvp`: it
// measures the map with the flag on and off, to compare them). One small set
// of events, recorded only with the account's analytics consent, carrying no
// post content and no place — post ids at most, and none for 13–17, whose
// events only ever feed aggregates (`MapUsageRecorder`). Until
// arnaudmaillet/core-platform-backend#1008 they stay on the device, in debug
// builds only.

/// One thing the viewer did on the map, or the map did to them (#2935).
public enum MapUsageEvent: Codable, Equatable, Sendable {
    /// What moved the camera.
    public enum CameraCause: String, Codable, Sendable, CaseIterable {
        /// The viewer's fingers: a pan, a pinch, a rotation, the edge zoom,
        /// a double tap — and a free pan's inertia.
        case finger
        /// A step between posts (#2803, #2924): the glide, the reach, the
        /// rebound — the viewer's flick, so the finger's in the review's
        /// numbers (`MapUsageNumbers.notFingerPerMinute`).
        case step
        /// A cut: the calm camera's dip (#2923), for a far reach or any far
        /// automatic move.
        case cut
        /// Every other move the app started: a selection's flight, a place,
        /// the stories' landing (#2934), the snap-back with the flag off.
        case app
    }

    /// The map came on screen: a session starts.
    case sessionStarted
    /// The viewer left it: another tab, or the app in the background.
    case sessionEnded
    /// One camera move, from its start to its rest: its cause, how long it
    /// lasted, the zoom it rested at, and whether it tilted or turned the map
    /// when the viewer didn't ask (#2923: the target is none).
    case cameraMoved(
        cause: CameraCause, seconds: Double, zoom: Double, unrequestedTilt: Bool, unrequestedRotation: Bool
    )
    /// A finger landed within a second of a move the app started (or during
    /// it): the viewer fought the camera.
    case fight
    /// A double tap on the ground zoomed in (#2924), from `zoom`.
    case doubleTapped(zoom: Double)
    /// A step between posts.
    case stepped
    /// A scrubbed step released (#2931): `short`, it rewound.
    case scrubReleased(short: Bool)
    /// The step's rebound: with the MVP, the small wordless rubber band of
    /// an empty map — no other post at all (#2923, revision 2); with the
    /// flag off, nothing that way on the whole map.
    case rebounded
    /// An edge-zoom grab (#2668) ended, `seconds` after it began.
    case edgeZoomGrabbed(seconds: Double)
    /// A post was heard on the map for `seconds` (#2769): the time the map
    /// showed it, none while covered (`MapUsageHeardClock`). Its id, or nil
    /// for 13–17.
    case heard(post: String?, seconds: Double)
    /// The heard post was opened.
    case heardOpened(post: String?)
    /// A reader opened from the map closed: the posts shown in it (#2926),
    /// and whether the last was watched in full.
    case readerClosed(posts: Int, lastFull: Bool)
    /// A seam crossed (#2927): the map or a reader came into a new
    /// neighbourhood or city. No name, no place.
    case seamCrossed
    /// A person's face in the row tapped (#2934); `ringed`, it wore the ring.
    case rowTapped(ringed: Bool)
    /// The row's stories closed (#2934): `fullWatch`, every new post of the
    /// person tapped was shown — their ring emptied.
    case storyEnded(fullWatch: Bool)
    /// The faces on the map as the session opened: their post ids (none for
    /// 13–17 once folded, `anonymised`).
    case opening(faces: [String])

    /// The event as a 13–17 account's is kept (#2933's rule): no post id.
    var anonymised: MapUsageEvent {
        switch self {
        case .heard(_, let seconds): .heard(post: nil, seconds: seconds)
        case .heardOpened: .heardOpened(post: nil)
        case .opening: .opening(faces: [])
        default: self
        }
    }
}

/// What every event is read by (#2935): the flag, the audience, the light,
/// the build.
public struct MapUsageDimensions: Codable, Hashable, Sendable {
    /// `-map-mvp` on.
    public var mvp: Bool
    /// A 13–17 account (`TeenProtections.isMinor`).
    public var teen: Bool
    /// Dark Mode.
    public var dark: Bool
    /// The app's version (`CFBundleShortVersionString`).
    public var appVersion: String

    public init(mvp: Bool, teen: Bool, dark: Bool, appVersion: String) {
        self.mvp = mvp
        self.teen = teen
        self.dark = dark
        self.appVersion = appVersion
    }
}

/// One event as kept: when, what, read by what.
public struct MapUsageRecord: Codable, Equatable, Sendable {
    public var at: Date
    public var event: MapUsageEvent
    public var dimensions: MapUsageDimensions

    public init(at: Date, event: MapUsageEvent, dimensions: MapUsageDimensions) {
        self.at = at
        self.event = event
        self.dimensions = dimensions
    }
}

/// Where the map's usage goes (#2935): one recorder, built by the
/// composition root and handed to the map through its builder. In Release,
/// `MapUsageOff`: nothing is recorded until the backend's need lands
/// (arnaudmaillet/core-platform-backend#1008).
@MainActor
public protocol MapUsageRecording: AnyObject {
    func record(_ event: MapUsageEvent, dimensions: MapUsageDimensions)
}

/// Records nothing: Release, and a map built without the measure.
@MainActor
public final class MapUsageOff: MapUsageRecording {
    public init() {}
    public func record(_ event: MapUsageEvent, dimensions: MapUsageDimensions) {}
}
