import Foundation
import LaunchArguments

/// The Mapbox map's behaviour flags. Mapbox is the map's only engine since
/// #2675, and each flag keeps the meaning it had: a DEBUG flag that Release
/// never turns on. Whether one becomes the default is its own decision. The
/// packed faces are no flag since #2676: they are the map's markers.
enum MapFlags {
    /// Whether `token` looks like a Mapbox PUBLIC token. Its value is never
    /// printed, logged or compared beyond its prefix.
    static func hasPublicToken(_ token: String?) -> Bool {
        token?.hasPrefix("pk.") == true
    }

    /// Whether the map has the edge zoom (#2668): DEBUG and the flag on.
    /// Pure, for tests.
    static func edgeZoom(flagOn: Bool, isDebugBuild: Bool) -> Bool {
        isDebugBuild && flagOn
    }

    /// Whether the map tilts with the zoom (#2668, part 2): DEBUG and the
    /// flag on. Pure, for tests.
    static func zoomTilt(flagOn: Bool, isDebugBuild: Bool) -> Bool {
        isDebugBuild && flagOn
    }

    /// Whether the map has snapped navigation between posts (#2803): DEBUG
    /// and the flag on. Pure, for tests.
    static func snappedNav(flagOn: Bool, isDebugBuild: Bool) -> Bool {
        isDebugBuild && flagOn
    }

    /// Whether the map steps between posts: its flag, or the MVP (#2923:
    /// one finger steps, the MVP's grammar). Pure, for tests.
    static func snappedNavs(flagOn: Bool, mvp: Bool) -> Bool {
        flagOn || mvp
    }

    /// Whether the map tilts with the zoom: its flag, never with the MVP
    /// (#2923: tilt only on request). Pure, for tests.
    static func zoomTilts(flagOn: Bool, mvp: Bool) -> Bool {
        flagOn && !mvp
    }

    /// Whether this launch's map steps between posts.
    static func drawsSnappedNav() -> Bool {
        #if DEBUG
        // `-map-snapped-nav`: a short swipe steps post to post (#2803).
        snappedNav(flagOn: snappedNavs(flagOn: DebugFlags.isOn("-map-snapped-nav"), mvp: mvp), isDebugBuild: true)
        #else
        false
        #endif
    }

    /// Whether the map's top three take the heard size when their post is a
    /// media (#2811, `-map-heard-media-large`): the first a third of the
    /// screen's width.
    static func heardMediaLarge() -> Bool {
        #if DEBUG
        DebugFlags.isOn("-map-heard-media-large")
        #else
        false
        #endif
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
    /// search. Read once per launch. While on, it overrides the flags it
    /// replaces: #2809's lasting free mode, `-map-zoom-tilt`'s automatic
    /// tilt and #2803's snap-back. The teen-safety pieces (#2929, #2930)
    /// are NOT behind it.
    static let mvp: Bool = {
        #if DEBUG
        DebugFlags.isOn("-map-mvp")
        #else
        false
        #endif
    }()

    /// Whether a city's hidden posts spread round its true point at region
    /// zoom, as a flower (#2822, #2863, `-map-spread-hidden`).
    static func spreadHidden() -> Bool {
        #if DEBUG
        DebugFlags.isOn("-map-spread-hidden")
        #else
        false
        #endif
    }

    /// Whether this launch's map has the edge zoom.
    static func drawsEdgeZoom() -> Bool {
        #if DEBUG
        // `-map-edge-zoom`: a one-thumb zoom along either edge (#2668).
        edgeZoom(flagOn: DebugFlags.isOn("-map-edge-zoom"), isDebugBuild: true)
        #else
        false
        #endif
    }

    /// Whether this launch's map tilts with the zoom.
    static func drawsZoomTilt() -> Bool {
        #if DEBUG
        // `-map-zoom-tilt`: flat to Neighbourhood, 45° at Street (#2668).
        zoomTilt(flagOn: zoomTilts(flagOn: DebugFlags.isOn("-map-zoom-tilt"), mvp: mvp), isDebugBuild: true)
        #else
        false
        #endif
    }
}
