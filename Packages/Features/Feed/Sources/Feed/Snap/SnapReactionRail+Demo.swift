#if DEBUG
import EmoteKit
import Foundation

/// `-reaction-rail-demo`'s steps once the ♥ is held (#3077, #3078): the rail
/// and the panel driven as a finger would, for the recordings compared with
/// Telegram's (the simulator takes no injected touch).
extension SnapReactionRail {
    /// What follows the hold: `react`, `like` (❤️, the page's like),
    /// `close` (the default), `stay` on the rail, or `scroll` (#3086: the
    /// row to its end, then back, then the close); `pull`, `pullback`,
    /// `expand`, `panelreact` or `panellike` for the panel.
    func playDemo(_ step: String) {
        guard step != "stay", let overlay = debugOverlay else { return }
        let like = overlay.rail.likeIndex
        // The first emote that is not ❤️, and ❤️.
        let emote = like == 0 ? 1 : 0
        switch step {
        case "pull", "pullback", "panelreact", "panellike":
            // Telegram's pull took ~0.8 s; ours reaches its threshold sooner.
            let travel = step == "pullback" ? 40 : 2 * overlay.debugThresholdTravel
            after(0.6) { overlay.debugScriptPull(to: travel, over: 0.5, releases: true) }
            let then = step.hasPrefix("panel") ? 2.0 : 2.8
            after(0.6 + then) {
                switch step {
                case "panelreact": overlay.debugPick(at: IndexPath(item: like == 2 ? 3 : 2, section: 0))
                case "panellike": overlay.debugPick(at: IndexPath(item: like ?? 0, section: 0))
                default: overlay.debugTapOutside()
                }
                self.logLike(step)
            }
        case "expand":
            after(0.6) { overlay.expand() }
            after(2.6) { overlay.debugTapOutside() }
        case "scroll":
            after(0.8) { overlay.rail.debugScrollRow(to: .greatestFiniteMagnitude, animated: true) }
            after(2.0) { overlay.rail.debugScrollRow(to: 0, animated: true) }
            after(3.2) { overlay.debugTapOutside() }
        default:
            after(1.6) {
                switch step {
                case "react": overlay.rail.debugTap(emote)
                case "like": overlay.rail.debugTap(like ?? emote)
                default: overlay.debugTapOutside()
                }
                self.logLike(step)
            }
        }
    }

    /// ❤️ as the rail shows it, for the recording's log.
    private func logLike(_ step: String) {
        guard let rail = debugOverlay?.rail, let like = rail.likeIndex.map({ rail.items[$0] }) else { return }
        print("[qa] -reaction-rail-demo: \(step), ❤️ \(like.count ?? 0) mine=\(like.isMine)")
    }

    private func after(_ delay: TimeInterval, _ body: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            body()
        }
    }
}
#endif
