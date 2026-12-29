#if DEBUG
import EmoteKit
import Foundation

/// `-reaction-rail-demo`'s steps once the ♥ is held (#3077, #3078): the rail
/// and the panel driven as a finger would, for the
/// recordings (the simulator takes no injected touch).
extension SnapReactionRail {
    /// What follows the hold: `react`, `like` (❤️, the page's like),
    /// `close` (the default), `stay` on the rail, `scroll` (#3086: the row to
    /// its end, then back, then the close); a drag toward the library
    /// (#3215), in points per finger: `drag` (all the way, then back),
    /// `dragturn` (turned round halfway); `home` (away from it, off the rail),
    /// `homehalf` (short of halfway, and back); `expand` (the arrow's tap,
    /// then its tap again), `library` (stays grown), `librarylow` (its grid
    /// scrolled, then folded by the arrow), `panelreact`, `panellike` (a pick
    /// in it).
    func playDemo(_ step: String) {
        guard step != "stay", let overlay = debugOverlay else { return }
        let like = overlay.rail.likeIndex
        // The first emote that is not ❤️, and ❤️.
        let emote = like == 0 ? 1 : 0
        let way = max(120, (overlay.debugPlacement?.panel.height ?? 0) - (overlay.debugPlacement?.rail.height ?? 0))
        switch step {
        case "drag":
            after(1.0) { overlay.debugScriptDrag(way, over: 0.8) }
            after(3.2) { overlay.debugScriptDrag(-way, over: 0.8) }
            after(5.4) { overlay.debugTapOutside() }
        case "dragturn":
            after(1.0) { overlay.debugScriptDrag(way * 0.1, through: way * 0.55, over: 0.8) }
            after(4.0) { overlay.debugTapOutside() }
        case "home", "homehalf":
            after(1.2) { overlay.debugScriptDrag(step == "home" ? -220 : -60, over: 0.45) }
            if step == "homehalf" { after(2.6) { overlay.debugTapOutside() } }
        case "library":
            after(0.8) { overlay.expand() }
        case "expand":
            after(0.8) { overlay.debugTapArrow() }
            after(2.4) { overlay.debugTapArrow() }
            after(4.0) { overlay.debugTapOutside() }
        case "librarylow":
            after(0.8) { overlay.expand() }
            after(1.8) { overlay.debugScrollPanel(by: 400) }
            after(2.8) { overlay.debugTapArrow() }
            after(4.4) { overlay.debugTapOutside() }
        case "panelreact", "panellike":
            after(0.8) { overlay.expand() }
            after(2.4) {
                let item = step == "panellike" ? like ?? 0 : like == 2 ? 3 : 2
                overlay.debugPick(at: IndexPath(item: item, section: 0))
                self.logLike(step)
            }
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
