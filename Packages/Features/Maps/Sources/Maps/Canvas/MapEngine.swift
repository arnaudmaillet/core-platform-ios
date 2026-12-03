import Foundation
import LaunchArguments

/// Which engine draws the map (#2612, step 4 of the Mapbox epic #2607): MapKit
/// (`MapKitCanvas`), or Mapbox (`MapboxCanvas`) behind the DEBUG flag
/// `-map-engine-mapbox`, for the owner to compare the two on a device.
///
/// - **Release is MapKit, always.** The Mapbox adapter is DEBUG code; Release
///   links the SDK and ships no Mapbox screen until the owner decides.
/// - **No token, no Mapbox.** A build without the public token (CI, a
///   checkout without `Config/Mapbox.local.xcconfig`) keeps MapKit with the
///   flag on, and says so once on the console.
/// - Read when the Maps tab is built: the flag applies to the next one.
enum MapEngine: Equatable, Sendable {
    case mapKit
    case mapbox

    /// The engine for a build whose flag is `flagOn` and whose Info.plist
    /// holds `token`. Pure, for tests.
    static func resolve(flagOn: Bool, token: String?, isDebugBuild: Bool) -> MapEngine {
        guard isDebugBuild, flagOn else { return .mapKit }
        return hasPublicToken(token) ? .mapbox : .mapKit
    }

    /// Whether `token` looks like a Mapbox PUBLIC token. Its value is never
    /// printed, logged or compared beyond its prefix.
    static func hasPublicToken(_ token: String?) -> Bool {
        token?.hasPrefix("pk.") == true
    }

    /// The engine this launch's Maps tab draws with.
    static func current(bundle: Bundle = .main) -> MapEngine {
        let flagOn = DebugFlags.isOn("-map-engine-mapbox")
        let token = bundle.object(forInfoDictionaryKey: "MBXAccessToken") as? String
        #if DEBUG
        let engine = resolve(flagOn: flagOn, token: token, isDebugBuild: true)
        if flagOn, engine == .mapKit {
            print("[map-engine] -map-engine-mapbox is on but the build has no Mapbox token: MapKit draws the map")
        }
        return engine
        #else
        return resolve(flagOn: flagOn, token: token, isDebugBuild: false)
        #endif
    }

    /// Whether `engine` draws the packed faces: DEBUG, Mapbox, and the flag
    /// on. MapKit, and Release, never do. Pure, for tests.
    static func packedMarkers(flagOn: Bool, engine: MapEngine, isDebugBuild: Bool) -> Bool {
        isDebugBuild && flagOn && engine == .mapbox
    }

    /// Whether the packed faces' media faces are rounded squares (#2648, the
    /// owner on the device, 2026-12-01): by default; `-map-face-circles`
    /// brings back the circles-only faces. Pure, for tests.
    static func facesAreSquares(circlesFlagOn: Bool) -> Bool {
        !circlesFlagOn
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

    /// Whether `engine` has the edge zoom (#2668): DEBUG, Mapbox, and the
    /// flag on. MapKit, and Release, never do. Pure, for tests.
    static func edgeZoom(flagOn: Bool, engine: MapEngine, isDebugBuild: Bool) -> Bool {
        isDebugBuild && flagOn && engine == .mapbox
    }

    /// Whether this launch's Mapbox map has the edge zoom (the canvas asks
    /// only once it is Mapbox's).
    static func drawsEdgeZoom() -> Bool {
        #if DEBUG
        // `-map-edge-zoom`: a one-thumb zoom along either edge (#2668).
        edgeZoom(flagOn: DebugFlags.isOn("-map-edge-zoom"), engine: .mapbox, isDebugBuild: true)
        #else
        false
        #endif
    }

    /// Whether `engine` tilts with the zoom (#2668, part 2): DEBUG, Mapbox,
    /// and the flag on. MapKit, and Release, never do. Pure, for tests.
    static func zoomTilt(flagOn: Bool, engine: MapEngine, isDebugBuild: Bool) -> Bool {
        isDebugBuild && flagOn && engine == .mapbox
    }

    /// Whether this launch's Mapbox map tilts with the zoom (the canvas asks
    /// only once it is Mapbox's).
    static func drawsZoomTilt() -> Bool {
        #if DEBUG
        // `-map-zoom-tilt`: flat to Neighbourhood, 45° at Street (#2668).
        zoomTilt(flagOn: DebugFlags.isOn("-map-zoom-tilt"), engine: .mapbox, isDebugBuild: true)
        #else
        false
        #endif
    }

    /// Whether this launch's Mapbox map draws the packed faces (the canvas
    /// asks only once it is Mapbox's).
    static func drawsPackedMarkers() -> Bool {
        #if DEBUG
        // `-map-packed-markers`: the faces drawn in Metal (#2628).
        packedMarkers(flagOn: DebugFlags.isOn("-map-packed-markers"), engine: .mapbox, isDebugBuild: true)
        #else
        false
        #endif
    }
}
