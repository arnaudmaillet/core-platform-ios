import DesignSystem
import Foundation

/// The heard pill's age stays alive (#3028): "now" turns into "1m" on the
/// minute clock's tick. The pill at rest is dressed again with its post's
/// words read now — the same path as a post heard again at rest, so its
/// width follows its words; a pill riding a step or hidden waits for its
/// next dressing.
extension MapsViewController: TimeTicking {
    func timeDidTick(now: Date) {
        guard mvp.pillMotion.phase == .rest, let pill = mvp.heardPill, !pill.isHidden,
              let mapbox = canvas as? MapboxCanvas, let marker = mapbox.heardMarker,
              let content = pillContent(for: marker), content != pill.content else { return }
        dressHeardPill(pill, content, marker: marker, face: nil)
    }
}
