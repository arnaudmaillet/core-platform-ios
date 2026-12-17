// ⚠️ THE WHOLE FILE: DEBUG only — the map's debug overlay (#2981).
#if DEBUG
import CoreGraphics
@preconcurrency import MapboxMaps
import QuartzCore
import UIKit

// The top three and the halo (#2981's fifth layer): the pick's own scores,
// and the latch.

extension MapDebugOverlay {
    /// The top three's last pick, as the overlay shows it.
    struct TopThree {
        struct Row {
            let id: String
            let likes: Double
            let fade: Double
            let factor: Double
            let score: Double
            let centre: CGPoint
        }

        /// The candidates, the best score first.
        let rows: [Row]
        let viewport: CGRect
        /// What the pick wanted, what the latch let show, what showed before.
        let wanted: [String]
        let shown: [String]
        let before: [String]
    }

    /// The top three were picked (`pickTopThree`): `wanted` by the pick,
    /// `shown` once the latch had its say, over `posts` in `viewport`.
    func topThreePicked(
        posts: [PlacementTopThree.Candidate], viewport: CGRect, wanted: [String], shown: [String], before: [String],
        data: Int
    ) {
        let rows = posts.map { post in
            TopThree.Row(
                id: post.id, likes: PlacementTopThree.likes(of: post), fade: PlacementTopThree.fade(age: post.facts.age),
                factor: PlacementTopThree.centreFactor(at: post.centre, in: viewport),
                score: PlacementTopThree.score(of: post, in: viewport), centre: post.centre
            )
        }.sorted { ($0.score, $1.id) > ($1.score, $0.id) }
        topThree = TopThree(rows: rows, viewport: viewport, wanted: wanted, shown: shown, before: before)
        if let lastData, lastData != data { latchReset("the posts changed") }
        lastData = data
        if wanted != before, shown == before {
            latch = "held \(Self.list(shown)) over \(Self.list(wanted))"
            latchWasReset = false
            hub.record(.latch, latch + ": a three it showed since the last real change")
        } else if shown != before {
            latch = "moved to \(Self.list(shown))"
            latchWasReset = false
            hub.record(.pick, "\(Self.list(before)) → \(Self.list(shown))")
        }
        view.redraw()
    }

    /// The latch forgot the threes it showed: `reason`.
    func latchReset(_ reason: String) {
        guard isOn else { return }
        latch = "reset: \(reason)"
        // Once per run of resets: a camera move resets it at every frame.
        if !latchWasReset { hub.record(.latch, "reset: \(reason)") }
        latchWasReset = true
    }

    // MARK: - Drawing

    // MARK: Top three and halo

    /// The free map and its centre's ellipses, each candidate's score as
    /// the pick made it (the best dozen), the three by rank, the halo.
    func drawTopThree(_ drawing: inout MapDebugDrawing, _ canvas: MapboxCanvas) {
        guard let topThree else { return }
        let free = topThree.viewport
        drawing.rect(free, MapDebugPalette.top.withAlphaComponent(0.5), width: 1, dash: [6, 4])
        let share = CGFloat(PlacementTopThree.Weighting.shipped.centreShare)
        let centre = CGRect(
            x: free.midX - free.width * share / 2, y: free.midY - free.height * share / 2,
            width: free.width * share, height: free.height * share
        )
        drawing.stroke(CGPath(ellipseIn: centre, transform: nil), MapDebugPalette.top.withAlphaComponent(0.5), width: 1,
                       dash: [2, 4])
        drawing.stroke(CGPath(ellipseIn: free, transform: nil), MapDebugPalette.top.withAlphaComponent(0.35), width: 1,
                       dash: [2, 6])
        for row in topThree.rows.prefix(12) {
            let point = slot(row.id).map { CGPoint(x: $0.centre.x, y: $0.centre.y + CGFloat($0.radius)) } ?? row.centre
            let text = String(format: "♥%.0f ×%.2f ◎%.2f =%.1f", row.likes, row.fade, row.factor, row.score)
            drawing.label(text, at: point, MapDebugPalette.top, below: true)
        }
        for (rank, id) in topThree.shown.enumerated() {
            guard let slot = slot(id) else { continue }
            drawing.rect(outline(slot, inset: 6), MapDebugPalette.top, corner: CGFloat(slot.corner) + 6, width: 1.5)
            drawing.label("#\(rank + 1) \(id)", at: CGPoint(x: slot.centre.x, y: outline(slot, inset: 6).minY - 6),
                          MapDebugPalette.top)
        }
        let faces = canvas.faces
        if let halo = faces.haloID, let slot = slot(halo) {
            drawing.rect(outline(slot, inset: 10), MapDebugPalette.top, corner: CGFloat(slot.corner) + 10, width: 1,
                         dash: [1, 3])
            let heard = faces.heardID == halo ? "halo ♪" : "halo"
            drawing.label(heard, at: CGPoint(x: outline(slot, inset: 10).maxX, y: slot.centre.y), MapDebugPalette.top)
        }
    }

}
#endif
