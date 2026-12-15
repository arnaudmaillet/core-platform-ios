import Foundation

/// The Mapbox map's launch checks. Its behaviour flags are gone: snapped
/// navigation, the zoom tilt, the large heard media, the edge zoom and the
/// flower are the map's own since #2944, and the MVP is the map since #2945.
enum MapFlags {
    /// Whether `token` looks like a Mapbox PUBLIC token. Its value is never
    /// printed, logged or compared beyond its prefix.
    static func hasPublicToken(_ token: String?) -> Bool {
        token?.hasPrefix("pk.") == true
    }
}
