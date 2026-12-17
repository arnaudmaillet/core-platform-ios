import Foundation
import LaunchArguments

/// The Mapbox map's launch checks. Its behaviour flags are gone: snapped
/// navigation, the zoom tilt, the large heard media, the edge zoom and the
/// flower are the map's own since #2944, and the MVP is the map since #2945.
/// One DEBUG comparison remains, `freeNav`.
enum MapFlags {
    /// Whether `token` looks like a Mapbox PUBLIC token. Its value is never
    /// printed, logged or compared beyond its prefix.
    static func hasPublicToken(_ token: String?) -> Bool {
        token?.hasPrefix("pk.") == true
    }

    /// Whether the map navigates freely (`-map-free-nav`, the owner
    /// 2026-12-17, to compare with snapped navigation): one finger pans
    /// (`installFreeNav`), no swipe steps, no satellites (`freezeSatellites`),
    /// no ghost thumb; no face heard while it moves (at once), and at the
    /// pan's lift the halo hops to the post the glide will stop nearest the
    /// focus spot — the free map's centre, under a reticle — or
    /// `MapFreeNav.restDelay` after any other move rests (#2923). DEBUG
    /// only, read once at launch; Release never.
    static let freeNav: Bool = {
        #if DEBUG
        DebugFlags.isOn("-map-free-nav")
        #else
        false
        #endif
    }()
}
