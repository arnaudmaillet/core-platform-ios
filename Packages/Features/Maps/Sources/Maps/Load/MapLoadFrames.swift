#if DEBUG || LOAD_SUITE
import Foundation

/// The frames of one stretch of the endurance journey (#3128), by the time
/// between them. Pure.
struct MapLoadFrames: Equatable {
    /// Each frame's time since the one before, in ms.
    private(set) var intervals: [Double] = []
    /// The time lost to late frames, in ms: what a frame took past the time
    /// it was due (Apple's hitch time).
    private(set) var late: Double = 0

    /// One frame, `interval` seconds after the last, due after `expected`.
    mutating func add(_ interval: Double, expected: Double) {
        guard interval > 0 else { return }
        intervals.append(interval * 1000)
        if expected > 0, interval > expected * 1.5 { late += (interval - expected) * 1000 }
    }

    /// The seconds the frames cover.
    var seconds: Double { intervals.reduce(0, +) / 1000 }

    var fps: Double { seconds > 0 ? Double(intervals.count) / seconds : 0 }

    /// The slowest hundredth of the frames, their mean time in ms: at least
    /// one frame.
    var worstHundredth: Double {
        guard !intervals.isEmpty else { return 0 }
        let slowest = intervals.sorted(by: >).prefix(max(1, intervals.count / 100))
        return slowest.reduce(0, +) / Double(slowest.count)
    }

    /// The ms lost to late frames in each second.
    var hitch: Double { seconds > 0 ? late / seconds : 0 }
}

/// One line of the journey's log (#3128): what a minute cost, and what was
/// alive at its end. The first lines are the reference the last ones are read
/// against, so every minute plays the same lap.
struct MapLoadLine: Codable, Equatable {
    /// The minute, from 1.
    var minute: Int
    /// Panning and zooming: the frames a second, the slowest hundredth's
    /// mean time in ms, and the ms lost to late frames each second.
    var movingFPS: Double
    var movingWorst: Double
    var movingHitch: Double
    /// The longest the posts that came or went held the main thread, in ms
    /// (#3238, `MapLoadBlock`).
    var postsBlock: Double
    /// The posts that came during the minute.
    var postsCame: Int
    /// The main thread's CPU, in ms each second, over the whole minute; the
    /// app's, in percent of a core, at its end.
    var mainThread: Double
    var cpu: Double
    /// The whole map's GPU time a frame, in ms: mean and 95th percentile.
    var gpuMean: Double
    var gpuP95: Double
    /// Our own code in the map's frame, in ms: mean and 95th percentile.
    var facesMean: Double
    var facesP95: Double
    /// One layout of the faces, asked to applied, in ms: 95th percentile.
    var placementP95: Double
    /// The most faces and dots one frame drew, and the records a frame walked
    /// to draw them (`MapFaceWork`).
    var drawn: Int
    var walked: Int
    /// The frames the map drew over the whole minute, and those that blurred
    /// the map under a bare face.
    var frames: Int
    var blurred: Int
    /// The frames the map drew each second while nothing moved: a clip
    /// heard, a post with no moving picture, and the app untouched (30 s,
    /// when decoration rests).
    var stillClipFPS: Double
    var stillQuietFPS: Double
    var stillCalmFPS: Double
    /// The memory iOS counts against the app, in MB.
    var memory: Double
    /// The most it has been since the launch, in MB (#3166).
    var memoryPeak: Double
    /// iOS's thermal level: 0 nominal, 1 fair, 2 serious, 3 critical.
    var thermal: Int
    var lowPower: Bool
    /// The posts opened and closed, and those that never came back.
    var opened: Int
    var stuck: Int
    /// `LiveCensus`, at the end of the minute, back on the first city.
    var counts: [String: Int]
}

/// The log's first line: what ran, on what.
struct MapLoadHeader: Codable, Equatable {
    var label: String
    var device: String
    var system: String
    var build: String
    var startedAt: String
    var arguments: [String]
}
#endif
