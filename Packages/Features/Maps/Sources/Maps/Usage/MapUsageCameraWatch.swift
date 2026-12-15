import Foundation

/// The camera's moves as the usage measure reads them (#2935): one segment
/// from a move's start to the map's rest, with its cause; a cause that takes
/// over mid-move (a finger stopping the app's flight) closes the segment and
/// opens its own. Pure: the canvas hands it the clock and the camera.
struct MapUsageCameraWatch {
    typealias Cause = MapUsageEvent.CameraCause

    /// A touch this soon after a move the app started is a fight.
    static let fightWindow: TimeInterval = 1
    /// A change of tilt or heading smaller than this, in degrees, is none;
    /// a pitch this close to the zoom tilt's for its zoom is the curve's.
    static let turnTolerance = 1.0

    struct Camera: Equatable {
        var pitch: Double
        var bearing: Double
        var zoom: Double
    }

    /// How the map may tilt besides the app's own moves: what makes a tilt
    /// the viewer's.
    struct Tilting: Equatable {
        /// Two fingers tilt the map (`pitchEnabled`).
        var byFingers = false
        /// The pitch follows the zoom (`-map-zoom-tilt`, `MapZoomTilt`): a
        /// pitch on its curve is the viewer's zoom's, whatever moved it.
        var followsZoom = false
    }

    private struct Segment {
        let cause: Cause
        let start: TimeInterval
        let camera: Camera
    }

    private var open: Segment?
    private var lastAppEnd: TimeInterval?

    /// The open segment's cause, if the camera moves.
    var cause: Cause? { open?.cause }

    /// A move begins with `cause`: a segment opens, unless one of the same
    /// cause is open; one of another cause closes first (its event).
    mutating func began(
        _ cause: Cause, at time: TimeInterval, camera: Camera, tilting: Tilting = Tilting()
    ) -> MapUsageEvent? {
        if let open, open.cause == cause { return nil }
        let closed = close(at: time, camera: camera, tilting: tilting)
        open = Segment(cause: cause, start: time, camera: camera)
        return closed
    }

    /// The map is at rest: the segment's event.
    mutating func rested(at time: TimeInterval, camera: Camera, tilting: Tilting) -> MapUsageEvent? {
        close(at: time, camera: camera, tilting: tilting)
    }

    /// A finger landed: whether it fights a move the app started (`.app`,
    /// `.cut`), under way or ended within `fightWindow`.
    func isFight(at time: TimeInterval) -> Bool {
        if let open, Self.isApps(open.cause) { return true }
        return lastAppEnd.map { time - $0 <= Self.fightWindow } ?? false
    }

    private static func isApps(_ cause: Cause) -> Bool { cause == .app || cause == .cut }

    private mutating func close(at time: TimeInterval, camera: Camera, tilting: Tilting) -> MapUsageEvent? {
        guard let segment = open else { return nil }
        open = nil
        if Self.isApps(segment.cause) { lastAppEnd = time }
        let turned = Self.headingChange(from: segment.camera.bearing, to: camera.bearing) > Self.turnTolerance
        let byHand = segment.cause == .finger
        return .cameraMoved(
            cause: segment.cause, seconds: max(0, time - segment.start), zoom: camera.zoom,
            unrequestedTilt: Self.isUnrequestedTilt(
                from: segment.camera, to: camera, tilting: tilting, byHand: byHand
            ),
            unrequestedRotation: turned && !byHand
        )
    }

    /// Whether the move from `start` to `end` tilted the map unasked: its
    /// pitch changed, and neither the viewer's fingers (where they may tilt)
    /// nor the zoom tilt's curve (the pitch the viewer's zoom gives, within
    /// `turnTolerance`) explains it.
    static func isUnrequestedTilt(from start: Camera, to end: Camera, tilting: Tilting, byHand: Bool) -> Bool {
        guard abs(end.pitch - start.pitch) > turnTolerance else { return false }
        if byHand, tilting.byFingers { return false }
        if tilting.followsZoom, abs(end.pitch - MapZoomTilt.pitch(atZoom: end.zoom)) <= turnTolerance {
            return false
        }
        return true
    }

    /// The smallest turn between two headings, in degrees.
    static func headingChange(from: Double, to: Double) -> Double {
        let turn = abs(to - from).truncatingRemainder(dividingBy: 360)
        return min(turn, 360 - turn)
    }
}
