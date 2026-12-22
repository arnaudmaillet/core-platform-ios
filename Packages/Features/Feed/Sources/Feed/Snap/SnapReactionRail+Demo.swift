#if DEBUG
import EmoteKit
import Foundation

/// `-reaction-rail-demo`'s steps once the ♥ is held (#3077, #3078): the rail
/// and the panel driven as a finger would, for the recordings compared with
/// Telegram's (the simulator takes no injected touch).
extension SnapReactionRail {
    /// What follows the hold: `react`, `like` (❤️, the page's like),
    /// `close` (the default), `stay` on the rail, `liked` (#3088: stays,
    /// ❤️ given, its tint at the rail's leading end; `likedexpand`: then the
    /// panel opens, and closes back into the rail; `likedswipe`: closed by
    /// the finger in step, which goes back up; `likedrelease`: let go past
    /// halfway, the spring shuts it; `likedopen`: the panel stays open),
    /// `scroll` (#3086: the row to its end, then back, then the close), or
    /// `back` / `backhalf`
    /// (#3088: a swipe down home, or short of halfway and back); `pull`
    /// (up, since #3088), `pullback`, `expand`, `panelreact`, `panellike` or
    /// `panelback` (the swipe down through the panel, then home) for the
    /// panel.
    func playDemo(_ step: String) {
        guard step != "stay", let overlay = debugOverlay else { return }
        let like = overlay.rail.likeIndex
        // The first emote that is not ❤️, and ❤️.
        let emote = like == 0 ? 1 : 0
        switch step {
        case "liked", "likedopen", "likedexpand", "likedswipe", "likedrelease":
            let count = like.flatMap { overlay.rail.items[$0].count } ?? 0
            after(0.4) { overlay.setLike(count: count + 1, isMine: true) }
            guard step != "liked" else { return }
            after(1.2) { overlay.expand() }
            closePanel(step, overlay)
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
        case "back", "backhalf":
            let travel: CGFloat = step == "back" ? 220 : 60
            after(1.2) { overlay.debugScriptSwipeBack(to: travel, over: 0.45) }
            if step == "backhalf" { after(2.6) { overlay.debugTapOutside() } }
        case "panelback":
            after(0.6) { overlay.expand() }
            after(1.6) { overlay.debugScriptSwipeBack(to: 600, over: 0.9) }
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

    /// The ways the panel closes back into the rail (#3088).
    private func closePanel(_ step: String, _ overlay: ReactionRailOverlay) {
        switch step {
        case "likedopen":
            break
        case "likedswipe":
            for tick in 1...20 { after(2.4 + Double(tick) * 0.03) { overlay.debugSwipeBack(by: CGFloat(tick) * 30) } }
            after(3.2) {
                overlay.debugSwipeBack(by: 0)
                overlay.debugEndSwipeBack(velocity: -800)
            }
        case "likedrelease":
            after(2.4) {
                overlay.debugSwipeBack(by: 20)
                overlay.debugEndSwipeBack(velocity: 900)
            }
        default:
            after(2.6) { overlay.debugScriptSwipeBack(to: 600, over: 1.4) }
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
