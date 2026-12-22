import AVFoundation
import os

/// The players' side of a full-screen reader trace (#3052, part A): the
/// subsystem and category the reader's page change is signposted under
/// (`SnapPageSignposts` in Feed), shared with the bar's live backdrop
/// (PostGrid), so one os_signpost lane shows the whole page change.
///
/// Cheap and inert unless Instruments records: `OSSignposter` checks first.
public enum PlaybackSignposts {
    public static let signposter = OSSignposter(subsystem: "cn.wynn.core-platform-ios", category: "ReaderPageChange")
}

extension VideoPlaybackController {
    /// A player for a new item: the idle cache's, else a new one.
    ///
    /// Each loan is an event, `idle` or `minted`: a `minted` one during a
    /// swipe is the idle-cache miss #3052 asks a trace to show before the
    /// pool is grown or reserved — and not otherwise.
    func loanIdlePlayer() -> AVPlayer {
        if let idle = idlePlayers.popLast() {
            PlaybackSignposts.signposter.emitEvent("player loan", "idle")
            return idle
        }
        PlaybackSignposts.signposter.emitEvent("player loan", "minted")
        return AVQueuePlayer()
    }
}
