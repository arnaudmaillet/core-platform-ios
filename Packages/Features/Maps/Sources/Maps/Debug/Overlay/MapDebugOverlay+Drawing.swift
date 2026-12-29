// ⚠️ THE WHOLE FILE: DEBUG only — the map's debug overlay (#2981).
#if DEBUG
import CoreGraphics
@preconcurrency import MapboxMaps
import QuartzCore
import UIKit

// What the overlay draws (#2981), layer by layer, from the map's state at
// each draw: every point is where the faces are drawn now (the last frame's
// projection), so the marks ride with the map.

extension MapDebugOverlay {
    // MARK: - Where things are

    /// Face `id`'s slot as drawn now.
    func slot(_ id: String) -> MapFaceSlot? {
        guard let faces = canvas?.faces, let frame = faces.lastFrame else { return nil }
        return faces.model.slot(of: id, placing: { frame.placed($0) })
    }

    /// Where face `id`'s post truly stands, on the screen now.
    func anchorPoint(_ id: String) -> CGPoint? {
        guard let faces = canvas?.faces, let frame = faces.lastFrame,
              let record = faces.model.records[id] else { return nil }
        return frame.screenPoint(record.anchor)
    }

    /// A slot's outline grown by `inset`.
    func outline(_ slot: MapFaceSlot, inset: CGFloat) -> CGRect {
        let halves = PlacementShape.halves(radius: slot.radius, aspect: slot.aspect)
        let width = CGFloat(halves.width) + inset, height = CGFloat(halves.height) + inset
        return CGRect(x: slot.centre.x - width, y: slot.centre.y - height, width: width * 2, height: height * 2)
    }

    // MARK: - The base: groups, the three, status, log

    func buildBase() -> MapDebugDrawing {
        var drawing = MapDebugDrawing()
        guard let canvas, isOn else { return drawing }
        if hub.isOn(.groups) { drawGroups(&drawing, canvas) }
        if hub.isOn(.top) { drawTopThree(&drawing, canvas) }
        if hub.isOn(.glide) { drawGlide(&drawing, canvas) }
        var lines: [(text: String, color: UIColor)] = []
        if hub.isOn(.status) { lines += statusLines(&drawing, canvas) }
        if hub.isOn(.top) { lines.append(("latch: \(latch)", MapDebugPalette.top)) }
        if hub.switches.freeze {
            let since = frozenSince.map { CACurrentMediaTime() - $0 } ?? 0
            lines.append((String(format: "FROZEN: placement passes held (%.0f s)", since), MapDebugPalette.left))
        }
        let free = canvas.topThreeViewport
        drawing.plate(lines, at: CGPoint(x: free.minX + 4, y: free.minY + 4))
        if hub.isOn(.log) {
            let start = hub.log.events.first?.time
            let events = hub.log.last(6).map { event in
                let since = start.map { event.time.timeIntervalSince($0) } ?? 0
                return (text: String(format: "%7.2f %@ %@", since, event.kind.rawValue, String(event.text.prefix(64))),
                        color: MapDebugPalette.dim)
            }
            drawing.plate(events, at: CGPoint(x: free.minX + 4, y: free.maxY - 4), fromBottom: true)
        }
        return drawing
    }

    // MARK: Status

    /// The status strip's lines, and the focus spot's line with the
    /// viewfinder.
    private func statusLines(_ drawing: inout MapDebugDrawing, _ canvas: MapboxCanvas) -> [(text: String, color: UIColor)] {
        let state = canvas.map.cameraState
        let navigator = canvas.focusNav
        let free = canvas.topThreeViewport
        let spot = canvas.focusSpot
        drawing.line(CGPoint(x: free.minX, y: spot.y), CGPoint(x: free.maxX, y: spot.y), MapDebugPalette.focus, width: 1,
                     dash: [8, 4])
        drawing.circle(spot, 5, MapDebugPalette.focus, width: 1.5)
        // The viewfinder (#3067): a face's plain outline within the inner
        // circle is heard, the heard one kept to the outer.
        let viewfinder = navigator.tuning.viewfinder
        for reach in [viewfinder.reach, viewfinder.reach + viewfinder.keepMargin] where reach > 0 {
            drawing.circle(spot, reach, MapDebugPalette.focus.withAlphaComponent(0.5), width: 1)
        }
        drawing.label("focus spot", at: CGPoint(x: free.maxX - 50, y: spot.y), MapDebugPalette.focus, below: true)
        let mode = navigator.mode.isFree ? "free" : "heard"
        return [
            (String(format: "zoom %.2f  pitch %.0f°  %@  focus %@", Double(state.zoom), Double(state.pitch), mode,
                    navigator.focusedID ?? "-"), MapDebugPalette.text),
            ("move: \(cameraLine)", MapDebugPalette.text),
            ("pass #\(passes): churn \(churn.text)", churn.total > 0 ? MapDebugPalette.shrank : MapDebugPalette.text),
        ]
    }

    // MARK: - Geometry

    func along(_ from: CGPoint, _ to: CGPoint, _ share: CGFloat) -> CGPoint {
        CGPoint(x: from.x + (to.x - from.x) * share, y: from.y + (to.y - from.y) * share)
    }

    func shortened(_ from: CGPoint, _ to: CGPoint, by points: CGFloat) -> CGPoint {
        let length = hypot(to.x - from.x, to.y - from.y)
        guard length > points * 2 else { return to }
        return along(from, to, (length - points) / length)
    }

    func offset(_ point: CGPoint, _ direction: CGVector, _ distance: CGFloat) -> CGPoint {
        let length = max(hypot(direction.dx, direction.dy), 1e-6)
        return CGPoint(x: point.x + direction.dx / length * distance, y: point.y + direction.dy / length * distance)
    }
}
#endif
