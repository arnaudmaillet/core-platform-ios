import AVFoundation
import CoreModels
import UIKit

/// What the pool holds while the app is not active (#3175).
@MainActor
final class AwayHold {
    /// The players that would run: held where they are, and run again after.
    var owed: [ObjectIdentifier: AVPlayer] = [:]
    /// Where those that ran were stopped. Their own, not the pause's
    /// (`pausedAnchors`): a clip started meanwhile has none, its start may
    /// still be on its way.
    var anchors: [ObjectIdentifier: CMTime] = [:]
    /// The heard one, going out before it is paused.
    weak var goingOut: AVPlayer?
    /// The clip its screen keeps for Background Play, asked as the app leaves.
    var kept: (@MainActor () -> VideoRenderView?)?
}

/// EVERY CLIP OF THE POOL HOLDS WHILE THE APP IS NOT ACTIVE (#3175): the
/// reader's, the grids', the bubbles', the map's, the editor's. From the start of
/// the swipe, on its last frame, its sound out in a tenth of a second; it runs
/// again from there when the app is back.
///
/// ⚠️ A REASON TO HOLD, AND A LEVEL BELOW THE SCREENS'. To its owner the clip is
/// still playing (`isPaused(in:)` answers what was asked): no paused mark, and a
/// screen that pauses it meanwhile, a finger, a sheet, a voice, has its say when
/// the app comes back. Whoever pauses a player takes it off the owed ones, so
/// two reasons at once never undo each other.
///
/// ⚠️ NEVER WHAT GOES ON OUTSIDE OF THE APP. Picture in Picture opens its window
/// from a clip it sees PLAYING, and Background Play keeps the clip that is
/// heard: those two are not paused, not for an instant.
extension VideoPlaybackController {
    /// The app is not active: what would start is owed its start.
    var isAway: Bool { !activity.isActive }

    /// The clip a screen keeps playing in the background, asked as the app leaves:
    /// never paused first. Nil: none.
    public func keepWhenAway(_ clip: (@MainActor () -> VideoRenderView?)?) { away.kept = clip }

    /// ⚠️ THE ONLY DOOR TO `AVPlayer.play()` IN THE POOL. While the app is not
    /// active the player decodes its picture and stands on it.
    func run(_ player: AVPlayer) {
        player.play()
        guard isAway, !goesOnOutside(player) else { return }
        away.owed[ObjectIdentifier(player)] = player
        player.pause()
    }

    /// Somebody paused `player`, or gave it back: nothing is owed to it.
    func forgetAway(_ player: AVPlayer) {
        if away.goingOut === player { holding.fade.finish() }
        away.owed.removeValue(forKey: ObjectIdentifier(player))
        away.anchors.removeValue(forKey: ObjectIdentifier(player))
    }

    /// Whether `player` stands still for the app only: playing, to its owner.
    func isOwedRun(_ player: AVPlayer) -> Bool { away.owed[ObjectIdentifier(player)] != nil }

    func followActivity() {
        activity.follow(self) { [weak self] from, state in
            guard let self else { return }
            switch state {
            case .inactive: if from == .active { holdForAway() }
            // The display link of a fade stops with the screen.
            case .background: holding.fade.finish()
            case .active: resumeFromAway()
            }
        }
    }

    private func holdForAway() {
        // A clip on its way to another hold lands first.
        holding.fade.finish()
        for player in runningPlayers where !goesOnOutside(player) {
            let key = ObjectIdentifier(player)
            away.owed[key] = player
            guard fades(player) else {
                away.anchors[key] = player.currentTime()
                player.pause()
                continue
            }
            away.goingOut = player
            holding.fade.fade(to: 0, over: Self.soundOut, apply: { [weak self] _ in self?.applyHeardLevel() }) { [weak self] in
                guard let self else { return }
                if let player = away.goingOut {
                    away.anchors[ObjectIdentifier(player)] = player.currentTime()
                    player.pause()
                }
                away.goingOut = nil
                holding.fade.fade(to: 1, over: 0) { [weak self] _ in self?.applyHeardLevel() }
            }
        }
    }

    private func resumeFromAway() {
        holding.fade.finish()
        let owed = away.owed.values, anchors = away.anchors
        (away.owed, away.anchors) = ([:], [:])
        for player in owed {
            // An adaptive stream does not come back where it stopped (`setPaused`).
            if let anchor = anchors[ObjectIdentifier(player)], anchor.isValid {
                let drift = (player.currentTime() - anchor).seconds
                if drift.isFinite, abs(drift) > 0.15 {
                    player.seek(to: anchor, toleranceBefore: .zero, toleranceAfter: .zero)
                }
            }
            guard fades(player) else { player.play(); continue }
            holding.fade.fade(to: 0, over: 0) { [weak self] _ in self?.applyHeardLevel() }
            player.play()
            holding.fade.fade(to: 1, over: Self.soundIn) { [weak self] _ in self?.applyHeardLevel() }
        }
    }

    /// Each player bound, once, that runs.
    private var runningPlayers: [AVPlayer] {
        var seen: Set<ObjectIdentifier> = []
        return (Array(activePlayers.values) + [parked?.player].compactMap { $0 })
            .filter { $0.rate > 0 && seen.insert(ObjectIdentifier($0)).inserted }
    }

    /// Whether `player` goes on when the app leaves: readied for the floating
    /// window or in it, kept in the background, or about to be.
    private func goesOnOutside(_ player: AVPlayer) -> Bool {
        if pictureInPicture?.player === player || backgroundPlayer === player { return true }
        guard let kept = away.kept?() else { return false }
        return player === surfaceHeardPlayer && !player.isMuted && watchedPlayer(in: kept) === player
    }
}
