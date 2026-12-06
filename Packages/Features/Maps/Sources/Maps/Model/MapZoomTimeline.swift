#if DEBUG
import Foundation
import LaunchArguments
import QuartzCore

/// The zoom's timeline (#2758, `-maps-zoom-timeline`): every step from the
/// fingers to the faces, in ms since the gesture began and since it ended —
/// what the PR's before/after numbers are read from. To stderr, unbuffered.
///
/// ```
/// [zoom] +0 / -1450 gesture began
/// [zoom] +312 / -1138 query sent z=5
/// [zoom] +1450 / +0 gesture ended
/// [zoom] +1502 / +52 tile answered pins=212
/// ```
@MainActor
enum MapZoomTimeline {
    private static var began: CFTimeInterval = 0
    private static var ended: CFTimeInterval?
    private static let isOn = LaunchArgument.mapsZoomTimeline.isPassed()

    static func gestureBegan() {
        guard isOn else { return }
        began = CACurrentMediaTime()
        ended = nil
        mark("gesture began")
    }

    static func gestureEnded() {
        guard isOn else { return }
        ended = CACurrentMediaTime()
        mark("gesture ended")
    }

    static func mark(_ event: String, _ detail: String = "") {
        guard isOn else { return }
        let now = CACurrentMediaTime()
        let sinceEnd = ended.map { String(format: "%+.0f", (now - $0) * 1000) } ?? "-"
        let line = String(format: "[zoom] +%.0f / %@ %@ %@\n", (now - began) * 1000, sinceEnd, event, detail)
        FileHandle.standardError.write(Data(line.utf8))
    }
}
#endif
