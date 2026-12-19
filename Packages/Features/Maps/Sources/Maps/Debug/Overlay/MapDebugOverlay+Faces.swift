// ⚠️ THE WHOLE FILE: DEBUG only — the map's debug overlay (#2981).
#if DEBUG
import CoreGraphics
@preconcurrency import MapboxMaps
import QuartzCore
import UIKit

// The face changes and the groups (#2981's third and fourth layers): each
// layout as it lands, against the last.

extension MapDebugOverlay {
    /// A face the last pass took off the map, where it stood (a departure).
    struct Departure {
        let id: String
        let anchor: MapFaceAnchor
        let offset: CGVector
        let radius: CGFloat
        let reason: String
    }

    func layoutWillApply(_ layout: PlacementLayout) {
        guard let canvas else { return }
        let faces = canvas.faces
        let (found, counted) = MapDebugFaceChanges.diff(from: faces.lastLayout, to: layout, config: faces.model.placement)
        passes += 1
        changes = found
        churn = counted
        // Where each face that leaves stands now, before the springs take it.
        departures = []
        if let frame = faces.lastFrame {
            for change in found where change.kind == .left {
                guard let record = faces.model.records[change.id],
                      let slot = faces.model.slot(of: change.id, placing: { frame.placed($0) }),
                      let anchor = frame.screenPoint(record.anchor) else { continue }
                departures.append(Departure(
                    id: change.id, anchor: record.anchor,
                    offset: CGVector(dx: slot.centre.x - anchor.x, dy: slot.centre.y - anchor.y),
                    radius: CGFloat(slot.radius), reason: change.reason.text
                ))
            }
        }
        let faceCount = layout.entries.count { $0.tier.isFace }
        hub.record(.pass, "#\(passes) churn \(counted.text); \(faceCount) faces, \(layout.entries.count - faceCount) dots")
        if hub.isOn(.changes), !found.isEmpty {
            MapDebugOverlayView.showThenFade(view.changes, hold: 0.5, fade: 1)
        }
        view.redraw()
    }


    // MARK: - Face changes

    /// Each face the last pass changed, outlined by what happened to it,
    /// with its tiers and the reason; a dashed ring where each face that left
    /// stood.
    func buildChanges() -> MapDebugDrawing {
        var drawing = MapDebugDrawing()
        guard isOn, hub.isOn(.changes), let frame = canvas?.faces.lastFrame else { return drawing }
        for change in changes where change.kind != .left {
            guard let slot = slot(change.id) else { continue }
            let color = Self.color(of: change.kind)
            let box = outline(slot, inset: 2)
            drawing.rect(box, color, corner: CGFloat(slot.corner) + 2, width: 2.5)
            let tiers = "\(MapDebugFaceChanges.name(change.from))→\(MapDebugFaceChanges.name(change.to))"
            drawing.label("\(tiers) \(change.reason.text)", at: CGPoint(x: box.midX, y: box.maxY), color, below: true)
        }
        for departure in departures {
            guard let anchor = frame.screenPoint(departure.anchor) else { continue }
            let centre = CGPoint(x: anchor.x + departure.offset.dx, y: anchor.y + departure.offset.dy)
            drawing.circle(centre, max(departure.radius, 3), MapDebugPalette.left, width: 1.5, dash: [3, 2],
                           fill: MapDebugPalette.left.withAlphaComponent(0.25))
            drawing.label("left: \(departure.reason)", at: CGPoint(x: centre.x, y: centre.y + departure.radius), MapDebugPalette.left,
                          below: true)
        }
        return drawing
    }

    static func color(of kind: MapDebugFaceChanges.Kind) -> UIColor {
        switch kind {
        case .grew: MapDebugPalette.grew
        case .shrank: MapDebugPalette.shrank
        case .appeared: MapDebugPalette.appeared
        case .left: MapDebugPalette.left
        }
    }

    // MARK: Groups

    /// The posts each face hides (+n, a line to each true point), the
    /// flowers' petals tethered to theirs, and every face's reserved room.
    func drawGroups(_ drawing: inout MapDebugDrawing, _ canvas: MapboxCanvas) {
        let faces = canvas.faces
        guard let layout = faces.lastLayout, let frame = faces.lastFrame else { return }
        let config = faces.model.placement
        for entry in layout.entries where entry.tier.isFace {
            guard let record = faces.model.records[entry.id], let anchor = frame.placed(record.anchor) else { continue }
            let radius = entry.diameter.map { $0 / 2 } ?? config.radius(of: entry.tier, shape: record.placementShape)
            let laid = CGPoint(x: anchor.point.x + entry.offset.dx, y: anchor.point.y + entry.offset.dy)
            drawing.circle(laid, CGFloat((radius + config.spacing) * anchor.scale), MapDebugPalette.room, width: 0.75,
                           dash: [2, 3], outlined: true)
        }
        for face in layout.groups.keys.sorted() {
            guard let hidden = layout.groups[face], let centre = slot(face)?.centre else { continue }
            for id in hidden.prefix(40) {
                guard let point = anchorPoint(id) else { continue }
                drawing.line(centre, point, MapDebugPalette.group.withAlphaComponent(0.5), width: 0.75)
                drawing.circle(point, 2, MapDebugPalette.group, fill: MapDebugPalette.group)
            }
            drawing.label("+\(hidden.count)", at: CGPoint(x: centre.x, y: centre.y - 14), MapDebugPalette.group)
        }
        for anchorID in layout.flowers.keys.sorted() {
            guard let members = layout.flowers[anchorID] else { continue }
            for petal in members.dropFirst() {
                guard let centre = slot(petal)?.centre, let point = anchorPoint(petal) else { continue }
                drawing.line(centre, point, MapDebugPalette.group, width: 1.25)
                drawing.circle(point, 2.5, MapDebugPalette.group, fill: MapDebugPalette.group)
            }
            if let centre = slot(anchorID)?.centre {
                drawing.label("✿\(members.count - 1)", at: CGPoint(x: centre.x, y: centre.y + 14), MapDebugPalette.group)
            }
        }
    }

}
#endif
