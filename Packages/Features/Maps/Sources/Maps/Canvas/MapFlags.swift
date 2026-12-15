import Foundation
import LaunchArguments

/// The Mapbox map's behaviour flags: each a DEBUG flag that Release never
/// turns on. Snapped navigation, the zoom tilt, the large heard media, the
/// edge zoom and the flower are no flag since #2944: they are the map's own.
enum MapFlags {
    /// Whether `token` looks like a Mapbox PUBLIC token. Its value is never
    /// printed, logged or compared beyond its prefix.
    static func hasPublicToken(_ token: String?) -> Bool {
        token?.hasPrefix("pk.") == true
    }

    /// Whether a snapped swipe shows its target while the finger is down
    /// (#2832, `-map-swipe-target`): the target wears a quiet pre-halo and a
    /// dotted bridge runs to it from the selection (#2906); an arc of the
    /// edge light points to one off the screen, the bridge running to it.
    /// With the MVP (#2924) always: the target is predictable, and shown.
    static func swipeTarget() -> Bool {
        #if DEBUG
        DebugFlags.isOn("-map-swipe-target") || mvp
        #else
        false
        #endif
    }

    /// Whether a longer snapped swipe aims farther, one candidate per detent
    /// (#2832, `-map-swipe-draw`: drawing the bow), a tick at each.
    static func swipeDraw() -> Bool {
        #if DEBUG
        DebugFlags.isOn("-map-swipe-draw")
        #else
        false
        #endif
    }

    /// Whether the swipe's target ticks at each change (#2832,
    /// `-map-swipe-target-tick`).
    static func swipeTargetTick() -> Bool {
        #if DEBUG
        DebugFlags.isOn("-map-swipe-target-tick")
        #else
        false
        #endif
    }

    /// Whether the map runs the MVP (#2920, `-map-mvp`): one gesture, one
    /// light, one focus. THE ONE ACCESSOR every MVP piece (#2921–#2928)
    /// reads, so making it the default, then removing the old paths, is one
    /// search. Read once per launch. While on, it overrides what it
    /// replaces: #2809's lasting free mode and #2803's snap-back. The
    /// teen-safety pieces (#2929, #2930) are NOT behind it.
    static let mvp: Bool = {
        #if DEBUG
        DebugFlags.isOn("-map-mvp")
        #else
        false
        #endif
    }()
}
