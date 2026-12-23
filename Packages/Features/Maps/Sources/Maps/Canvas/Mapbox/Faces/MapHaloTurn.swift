import Foundation

/// The halo's gradient's own clock (#3128): the frame's, stopped while the
/// app's decoration rests (`IdleCalm`), and going on from where it stopped —
/// the colours never jump as the viewer touches the map again.
struct MapHaloTurn {
    private var stopped: Double = 0
    private var restingSince: Double?

    /// The time the turn is at, on a frame drawn at `now`.
    mutating func time(at now: Double, rests: Bool) -> Double {
        if rests {
            if restingSince == nil { restingSince = now }
        } else if let since = restingSince {
            stopped += now - since
            restingSince = nil
        }
        return (restingSince ?? now) - stopped
    }
}
