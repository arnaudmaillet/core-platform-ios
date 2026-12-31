// ⚠️ THE WHOLE FILE: DEBUG only — the map's debug overlay (#2981).
#if DEBUG
import CoreGraphics
import UIKit

// The last glide's decision (#3213): where it would have stopped, the circle
// looked in, and the post it curved onto. Kept on the ground, so the marks
// ride with the map and stay to be read once it rests.

extension MapDebugOverlay {
    func glideDecided(_ decision: MapGlideDecision) {
        lastGlide = decision
        let what = decision.steered.map { glide in
            String(format: "onto %@, along %.0f aside %.0f in %.2f s", glide.id, glide.arc.along, glide.arc.side,
                   glide.arc.duration) + (decision.isRing ? ", a short swipe's" : "")
        } ?? "free"
        hub.record(.mode, String(format: "glide, circle %.0f pt: ", Double(decision.radius)) + what)
        view.redraw()
    }

    func drawGlide(_ drawing: inout MapDebugDrawing, _ canvas: MapboxCanvas) {
        guard let glide = lastGlide else { return }
        let stop = canvas.glidePoint(for: glide.freeStop.coordinate)
        if glide.radius > 0 {
            drawing.circle(stop, glide.radius, MapDebugPalette.glide, dash: [6, 4], outlined: true)
        }
        drawing.circle(stop, 3, MapDebugPalette.glide, fill: MapDebugPalette.glide)
        drawing.label("free stop", at: CGPoint(x: stop.x, y: stop.y + 4), MapDebugPalette.glide, below: true)
        guard let steered = glide.steered else { return }
        let end = canvas.glidePoint(for: steered.point.coordinate)
        drawing.arrow(stop, end, MapDebugPalette.glide)
        drawing.circle(end, 6, MapDebugPalette.glide, width: 2, outlined: true)
        drawing.label("steered stop", at: CGPoint(x: end.x, y: end.y - 14), MapDebugPalette.glide)
    }
}
#endif
