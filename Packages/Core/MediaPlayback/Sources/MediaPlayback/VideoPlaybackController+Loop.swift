import AVFoundation
import CoreMedia
import Foundation

/// How a bound player starts its item again at the end.
///
/// ⚠️ **A CLIP LOOPS ON THE QUEUE, NEVER BY A SEEK (#3009).** A pooled player is
/// an `AVQueuePlayer`, and a file it plays loops through `SeamlessLoop`: a twin
/// queued behind it, taken over on the player's clock, with a 25 ms fade on
/// each side of the seam. The seek on the end notification left 186 ms of
/// silence and a click at every wrap.
///
/// An ARRANGEMENT (the editor's preview, `looping` has an entry) still loops by
/// a seek: its item carries a song bound by identity (`soundBindings`), a mix
/// the author changes live (`setMixLevels`), a composed reader and a range the
/// author moves (`setLoopRange`), all written on the one item.
extension VideoPlaybackController {
    /// Records the one thing that can move a playhead without anyone asking.
    ///
    /// ⚠️ THE OBJECTION THAT REDIRECTED THIS: a pause cannot make a video run
    /// fast. Whatever is happening is not pause-then-resume, so the remaining
    /// candidate is playback that ran out of data and jumped when it came back
    /// — which is also the only mechanism that would explain the effect showing
    /// on a long remote HLS stream and never on a short one.
    ///
    /// A stall next to a `fast` dispatch in the log is that story confirmed. A
    /// `fast` dispatch with no stall anywhere near it kills it, and the cause is
    /// ours after all. The instrument is what makes those two distinguishable
    /// instead of arguable.
    private func observeStalls(for item: AVPlayerItem, player: AVPlayer) {
        guard VideoPlaybackTrace.isEnabled else { return }
        // Keyed by player and removed with the loop observer: the diagnostic
        // must not outlive what it diagnoses. `item` is weak for the same
        // reason — the old strong capture kept every item ever played alive
        // for as long as its entry did, which used to be forever.
        stallObservers[ObjectIdentifier(player)] = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.playbackStalledNotification,
            object: item, queue: .main
        ) { [weak item] _ in
            MainActor.assumeIsolated {
                VideoPlaybackTrace.emit(
                    String(format: "STALLED at=%.3fs", item?.currentTime().seconds ?? -1)
                )
            }
        }
    }

    /// Loops `item`, which `player` has just been given as its current item.
    ///
    /// ⚠️ **AFTER `replaceCurrentItem` AND `settle`, BEFORE THE RENDERER'S
    /// `setItem`**: the twin joins the queue behind the current item, `looping`
    /// says whether the item is a file, and the renderer taps every item the
    /// queue holds.
    func installLoop(for player: AVPlayer, item: AVPlayerItem) {
        removeLoop(for: player)
        observeStalls(for: item, player: player)
        let key = ObjectIdentifier(player)
        if let queue = player as? AVQueuePlayer, looping[key] == nil, queue.currentItem === item {
            seamlessLoops[key] = SeamlessLoop(player: queue, item: item)
            return
        }
        loopObservers[key] = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self, weak player] _ in
            MainActor.assumeIsolated {
                guard let player else { return }
                // ⚠️ EXACT, OR THE LOOP SKIPS THE OPENING OF AN ARRANGEMENT. A
                // bare `seek(to:)` is tolerant, and on a composition whose first
                // piece starts between two keyframes it lands on the first
                // keyframe INSIDE that piece — measured at 0.6s late for a piece
                // cut from 1.4s of a clip keyed every two seconds. A plain file
                // starts on a keyframe, so for it this changes nothing.
                // ⚠️ AND TO THE START OF THE RANGE, WHEN ONE IS LOOPING: the item
                // ended at the range's end, not at its own.
                let start = self?.loopStart(of: player) ?? .zero
                player.seek(to: start, toleranceBefore: .zero, toleranceAfter: .zero)
                self?.run(player)
            }
        }
    }

    func removeLoop(for player: AVPlayer) {
        let key = ObjectIdentifier(player)
        seamlessLoops.removeValue(forKey: key)?.invalidate()
        if let observer = loopObservers.removeValue(forKey: key) {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = stallObservers.removeValue(forKey: key) {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    /// Where the player goes back to when its item ends.
    private func loopStart(of player: AVPlayer) -> CMTime {
        guard case .range(let range) = looping[ObjectIdentifier(player)] else { return .zero }
        return CMTime(seconds: range.lowerBound, preferredTimescale: 600)
    }
}
