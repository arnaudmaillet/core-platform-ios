import Foundation
import LaunchArguments

/// The Mapbox map's behaviour flags. Mapbox is the map's only engine since
/// #2675 — `MapEngine`, its `-map-engine-mapbox` and its MapKit fallback
/// went — and each flag keeps the meaning it had: a DEBUG flag that Release
/// never turns on. Whether one becomes the default is its own decision
/// (#2676 for the packed faces).
enum MapFlags {
    /// Whether `token` looks like a Mapbox PUBLIC token. Its value is never
    /// printed, logged or compared beyond its prefix.
    static func hasPublicToken(_ token: String?) -> Bool {
        token?.hasPrefix("pk.") == true
    }

    /// Whether the map draws the packed faces (#2628): DEBUG and the flag
    /// on. Pure, for tests.
    static func packedMarkers(flagOn: Bool, isDebugBuild: Bool) -> Bool {
        isDebugBuild && flagOn
    }

    /// Whether the packed faces' media faces are rounded squares (#2648, the
    /// owner on the device, 2026-12-01): by default; `-map-face-circles`
    /// brings back the circles-only faces. Pure, for tests.
    static func facesAreSquares(circlesFlagOn: Bool) -> Bool {
        !circlesFlagOn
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

    /// Whether this launch's packed faces draw media posts as rounded
    /// squares (the packed faces are DEBUG only).
    static func drawsSquareFaces() -> Bool {
        #if DEBUG
        // `-map-face-circles`: every face a circle, as before #2648.
        facesAreSquares(circlesFlagOn: DebugFlags.isOn("-map-face-circles"))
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
        zoomTilt(flagOn: DebugFlags.isOn("-map-zoom-tilt"), isDebugBuild: true)
        #else
        false
        #endif
    }

    /// Whether this launch's map draws the packed faces.
    static func drawsPackedMarkers() -> Bool {
        #if DEBUG
        // `-map-packed-markers`: the faces drawn in Metal (#2628).
        packedMarkers(flagOn: DebugFlags.isOn("-map-packed-markers"), isDebugBuild: true)
        #else
        false
        #endif
    }
}
