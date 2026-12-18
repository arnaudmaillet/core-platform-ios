import AVFoundation
import CoreMedia
import CoreModels

/// Loops an item on an `AVQueuePlayer` with no hole and no click at the seam
/// (#3009): a clip in the feed, a post's own track.
///
/// ⚠️ **NEVER A SEEK ON THE END NOTIFICATION.** That loop stopped the sound at
/// the item's end, waited for the main queue, then for an exact seek decoded
/// from the previous keyframe: 186 ms of silence on the owner's recording, then
/// the start at full level in two samples, which is the tick.
///
/// The treadmill instead (Apple's AVQueuePlayer loop pattern, what
/// `AVPlayerLooper` does inside): the item plays with a TWIN queued behind it,
/// the same asset. At the end the queue moves on to the twin on the player's
/// own clock, already prerolled, and the main queue only tidies up afterwards:
/// the copy that ended goes back to its start and is queued again behind the
/// one playing. Two items, recycled, so the picture's video outputs are
/// attached once per copy (`VideoFrameSource` taps every item in the queue).
///
/// Every copy fades its sound out over `fadeSeconds` (25 ms) before its end, and every
/// copy but the very first play fades in over the same after its start: a
/// clip's end and its start never meet, so even a perfect seam clicks without
/// a fade. The first start of a post keeps its attack (`fadesIn` false).
///
/// Viewer settings written on the playing copy (a bit-rate cap, a buffer) are
/// carried to the next copy at each wrap.
///
/// ⚠️ **THE QUEUE ADVANCES ONLY ONCE THE PLAYING COPY IS READY, AND NEVER
/// PAST A FAILED ONE.** With `.advance`, an `AVQueuePlayer` drops a copy that
/// fails and moves on to the twin, which fails the same way: the player is
/// left with no item at all, where an `AVPlayer` kept its failed item
/// (measured in the test host, a missing file). Everything that tells a failed
/// clip from one still loading reads `currentItem?.status` (`playingState`,
/// the lookahead, a join, the hero leases), and read `.notReady` forever.
/// So the player starts at `.none`, takes `.advance` when the copy playing is
/// ready, and goes back to `.none` as soon as any copy fails: the failed item
/// stays current, and a failed twin turns the next wrap into a seek.
///
/// ⚠️ **THE COPY THAT ENDED IS RECYCLED WHEN IT LEAVES THE QUEUE, NOT WHEN
/// THE END IS ANNOUNCED.** The main queue hears `AVPlayerItemDidPlayToEndTime`
/// BEFORE the queue's move shows in `currentItem` (measured in the app, on
/// a clip and a post's track: the copy that ended still current, past its
/// length). Read there, "still current" looked like an unarmed queue: the copy
/// was sought back in place, the queue dropped it all the same, it was never
/// queued again, and at the twin's end the queue ran dry — no item, the
/// player waiting for ever, the picture frozen and the page's line loading
/// (the owner's device, 2026-12-18). So the end notification only loops an
/// UNARMED queue (a seek, as before the queue), and the queue's own move,
/// observed on `currentItem`, takes the copy that left back to its start and
/// behind the one playing.
@MainActor
public final class SeamlessLoop {
    /// How long each side of the seam fades, in seconds: out before the end,
    /// in after the start.
    ///
    /// ⚠️ **25 MS, NOT THE 15 THE ISSUE ASKED: THE SHORTEST RAMP AN `AVAudioMix`
    /// PLAYS.** Measured on the mixed samples (`SeamlessLoopTests`): ramps of
    /// 10, 15 and 20 ms all ran 25 ms at the same slope, so a 15 ms fade out
    /// laid 15 ms before the end still played 43 % of the level on its last
    /// sample — the click again. 30 and 50 ms ran as written. Between 25 and
    /// 30 ms to tune by ear on a device; shorter needs a processing tap.
    nonisolated public static let fadeSeconds: Double = 0.025

    private weak var player: AVQueuePlayer?
    /// The two copies, the one that started first first.
    public private(set) var items: [AVPlayerItem]
    /// How many times a copy has ended and the next one taken over.
    public private(set) var wraps = 0
    /// Told after each wrap, once the next copy is queued (a progress bar
    /// going back to its start).
    public var onWrap: (@MainActor () -> Void)?
    private let tokens = NotificationTokens()
    private var fades: Task<Void, Never>?
    /// The copies' status, which arms the queue's advance (see the type).
    private var statusObservations: [NSKeyValueObservation] = []
    /// The player's current item: the queue moving on to the next copy.
    private var queueObservation: NSKeyValueObservation?
    private var isLooping = true

    /// Loops `item`, which must be `player`'s current item, from now on.
    public init(player: AVQueuePlayer, item: AVPlayerItem) {
        self.player = player
        let twin = Self.twin(of: item)
        items = [item, twin]
        player.actionAtItemEnd = .none
        player.insert(twin, after: item)
        // ⚠️ `@Sendable` and a hop: KVO may call this off the main thread (see
        // `VideoRenderView`'s readiness observation for the trap).
        statusObservations = items.map { copy in
            copy.observe(\.status, options: [.initial, .new]) { @Sendable [weak self] _, _ in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.armAdvance() }
                }
            }
        }
        // The copy that LEFT, named by identity: an item is not `Sendable`.
        queueObservation = player.observe(\.currentItem, options: [.old]) { @Sendable [weak self] _, change in
            let left = (change.oldValue ?? nil).map(ObjectIdentifier.init)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.queueMoved(leaving: left) }
            }
        }
        for copy in items {
            tokens.add(NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime, object: copy, queue: .main
            ) { [weak self, weak copy] _ in
                MainActor.assumeIsolated {
                    guard let self, let copy else { return }
                    self.ended(copy)
                }
            })
        }
        fades = Task { [weak self] in
            let asset = item.asset
            guard let tracks = try? await asset.loadTracks(withMediaType: .audio), !tracks.isEmpty,
                  let duration = try? await asset.load(.duration), duration.seconds > 2 * Self.fadeSeconds,
                  !Task.isCancelled, let self
            else { return }
            // The first copy is the post's first start: no fade in. The twin
            // only ever plays as a loop.
            item.audioMix = Self.seamMix(tracks: tracks, duration: duration, fadesIn: false)
            twin.audioMix = Self.seamMix(tracks: tracks, duration: duration, fadesIn: true)
            self.seamFade = (tracks, duration)
        }
    }

    private var seamFade: (tracks: [AVAssetTrack], duration: CMTime)?

    /// Stops looping: the copies other than the one playing leave the queue.
    /// What the player does at the end of that one is the caller's to set.
    public func invalidate() {
        isLooping = false
        statusObservations.forEach { $0.invalidate() }
        statusObservations = []
        queueObservation?.invalidate()
        queueObservation = nil
        tokens.removeAll()
        fades?.cancel()
        fades = nil
        onWrap = nil
        guard let player else { return }
        let queued = player.items()
        for copy in items where copy !== player.currentItem && queued.contains(where: { $0 === copy }) {
            player.remove(copy)
        }
    }

    /// `.advance` while the copy playing is ready and no copy has failed;
    /// `.none` otherwise, so a failed copy stays the player's item. Re-read at
    /// delivery, never the value the KVO saw.
    private func armAdvance() {
        guard isLooping, let player else { return }
        if items.contains(where: { $0.status == .failed }) {
            player.actionAtItemEnd = .none
        } else if let playing = player.currentItem, playing.status == .readyToPlay,
                  items.contains(where: { $0 === playing }) {
            player.actionAtItemEnd = .advance
        }
    }

    /// A copy reached its end. An armed queue moves on by itself, and its
    /// move (`queueMoved`) recycles the copy — even while `currentItem` still
    /// names the copy that ended here (see the type). Unarmed, nothing moves:
    /// the loop is a seek of the copy, as it was before the queue.
    private func ended(_ copy: AVPlayerItem) {
        guard isLooping, let player, player.actionAtItemEnd != .advance, player.currentItem === copy else { return }
        wraps += 1
        if copy.status == .readyToPlay {
            copy.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) { _ in }
        }
        player.play()
        onWrap?()
    }

    /// The queue moved on from the copy `left` names: once that copy has left
    /// the queue for the next copy (or for nothing: both ended before the main
    /// queue came here), it goes back to its start and behind the one playing.
    /// A move to an item that is not a copy is a caller's replace, not a turn.
    private func queueMoved(leaving left: ObjectIdentifier?) {
        guard isLooping, let player, let left,
              let ended = items.first(where: { ObjectIdentifier($0) == left }),
              !player.items().contains(where: { $0 === ended }), ended.status != .failed
        else { return }
        let playing = player.currentItem
        if let playing, !items.contains(where: { $0 === playing }) { return }
        wraps += 1
        if let playing { Self.carry(from: ended, to: playing) }
        // From now on this copy is a loop: it fades in too.
        if let seamFade {
            ended.audioMix = Self.seamMix(tracks: seamFade.tracks, duration: seamFade.duration, fadesIn: true)
        }
        // ⚠️ QUEUED FIRST, SEEKED SECOND: an item seeks with a completion only
        // while it is ready to play, and one out of every queue is not asked.
        let last = player.items().last
        guard player.canInsert(ended, after: last) else { return }
        player.insert(ended, after: last)
        if ended.status == .readyToPlay {
            ended.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) { _ in }
        }
        // The queue ran dry (a very short clip under a stalled main thread):
        // the copy is the only one left, and starts again.
        if playing == nil { player.play() }
        onWrap?()
    }

    /// The other copy of `item`: the same asset, the same settings.
    static func twin(of item: AVPlayerItem) -> AVPlayerItem {
        let twin = AVPlayerItem(asset: item.asset)
        carry(from: item, to: twin)
        twin.audioTimePitchAlgorithm = item.audioTimePitchAlgorithm
        twin.videoComposition = item.videoComposition
        twin.forwardPlaybackEndTime = item.forwardPlaybackEndTime
        return twin
    }

    /// What a viewer may change on the copy that plays.
    private static func carry(from source: AVPlayerItem, to target: AVPlayerItem) {
        target.preferredPeakBitRate = source.preferredPeakBitRate
        target.preferredForwardBufferDuration = source.preferredForwardBufferDuration
        target.preferredMaximumResolution = source.preferredMaximumResolution
    }

    /// The fades of one copy of an item `duration` long: in over
    /// `fadeSeconds` from its start when `fadesIn`, out over `fadeSeconds` to
    /// its end — on every audio track.
    ///
    /// ⚠️ **THE LEVEL IS SET AT ZERO BEFORE THE RAMP**: a ramp starting on a
    /// track's very first sample is not enough on its own (see Platform traps,
    /// a volume ramp on a track's first sample).
    nonisolated public static func seamMix(tracks: [AVAssetTrack], duration: CMTime, fadesIn: Bool) -> AVAudioMix {
        let fade = CMTime(value: CMTimeValue((fadeSeconds * 48_000).rounded()), timescale: 48_000)
        let mix = AVMutableAudioMix()
        mix.inputParameters = tracks.map { track in
            let parameters = AVMutableAudioMixInputParameters(track: track)
            if fadesIn {
                parameters.setVolume(0, at: .zero)
                parameters.setVolumeRamp(
                    fromStartVolume: 0, toEndVolume: 1, timeRange: CMTimeRange(start: .zero, duration: fade)
                )
            }
            parameters.setVolumeRamp(
                fromStartVolume: 1, toEndVolume: 0,
                timeRange: CMTimeRange(start: CMTimeSubtract(duration, fade), duration: fade)
            )
            return parameters
        }
        return mix
    }
}
