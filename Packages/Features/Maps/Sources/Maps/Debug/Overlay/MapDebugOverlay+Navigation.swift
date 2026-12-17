// ⚠️ THE WHOLE FILE: DEBUG only — the map's debug overlay (#2981).
#if DEBUG
import CoreGraphics
@preconcurrency import MapboxMaps
import QuartzCore
import UIKit

// The swipe reach and the gesture trace (#2981's first two layers): what
// the navigator tells, and what its own pick and ranking answer.

extension MapDebugOverlay: MapSnappedNavDebugObserving {
    /// The swipe under way, or the last one while its decision shows.
    struct Trace {
        var isDown = false
        var start: CGPoint?
        var path: [CGPoint] = []
        var translation = CGVector.zero
        var speed: CGFloat = 0
        /// The face the swipe grows (the aim's hysteresis held), and the
        /// ranking's best.
        var target: String?
        var best: String?
        var decision: String?
        var decisionColor = MapDebugPalette.text

        /// The way the focus steps: the finger's own (#2982) — the
        /// navigator's rule.
        var direction: CGVector? {
            guard hypot(translation.dx, translation.dy) > 0.5 else { return nil }
            return MapSwipeClassifier.stepDirection(forTranslation: translation)
        }
    }

    func navigatorNoted(_ event: MapNavDebugEvent) {
        switch event {
        case .swipeBegan(let point):
            trace = Trace(isDown: true, start: point, path: [point])
            MapDebugOverlayView.show(view.trace)
        case .swipeMoved(let point, let translation, let speed):
            trace.path.append(point)
            if trace.path.count > 400 { trace.path.removeFirst(trace.path.count - 400) }
            trace.translation = translation
            trace.speed = speed
            return view.redraw(onlyTrace: true)
        case .aimed(let target, let best):
            trace.target = target
            trace.best = best
            return view.redraw(onlyTrace: true)
        case .released(let release):
            released(release)
        case .stepped(let to, let post, let move, let way):
            lastStepMove = move
            let text = "\(way.text) → \(to ?? "-")\(post.map { " (post \($0))" } ?? "") \(Self.describe(move))"
            hub.record(.step, text)
            if trace.decision?.hasPrefix("STEP") == true { trace.decision = "STEP " + text }
            reachDirty = true
        case .reaching(let probes):
            hub.record(.reach, "nothing that way within reach: \(probes) regions asked, nearest first")
        case .rebounded:
            hub.record(.reach, "nothing on the whole map: rebound")
            trace.decision = "REBOUND: nothing on the whole map"
        case .wentFree:
            hub.record(.mode, "free: the halo out")
            reachDirty = true
        case .snappedAgain(let focus, let why):
            hub.record(.mode, "snapped on \(focus ?? "the largest face") (\(why))")
            reachDirty = true
        }
        view.redraw()
    }

    private func released(_ release: MapNavDebugEvent.Release) {
        trace.isDown = false
        let reach = MapStepScrub.reach
        switch release {
        case .committed(let distance, let speed):
            trace.decision = "STEP (\(Int(distance)) pt, \(Int(speed)) pt/s)"
            trace.decisionColor = MapDebugPalette.grew
        case .rewound(let distance, let speed):
            let projected = Double(distance) + Double(speed) * MapStepScrub.projection
            let text = String(format: "%.0f + %.0f × %.1f = %.0f < %.0f pt", distance, speed, MapStepScrub.projection,
                              projected, reach)
            trace.decision = "REWIND: " + text
            trace.decisionColor = MapDebugPalette.shrank
            hub.record(.rewind, text)
        case .tooShort(let distance, let speed):
            let text = "\(Int(distance)) pt, \(Int(speed)) pt/s: "
                + Self.stepRule(aimed: false, distance: distance, speed: speed)
            trace.decision = "NOTHING: " + text
            trace.decisionColor = MapDebugPalette.dim
            hub.record(.cancel, text)
        case .cancelled(let reason):
            trace.decision = "CANCEL: " + reason
            trace.decisionColor = MapDebugPalette.left
            hub.record(.cancel, reason)
        }
        MapDebugOverlayView.showThenFade(view.trace, hold: 1.4, fade: 0.8)
    }

    // MARK: Swipe reach

    /// Every post a flick reaches from the focused face, coloured by the
    /// octant that reaches it most, with the share of the turn that lands
    /// there; an arrow per octant to its pick, with its score; the trail's
    /// way back and forward; the satellites ringed with their way (#2982).
    func drawReach(_ drawing: inout MapDebugDrawing, _ canvas: MapboxCanvas) {
        let navigator = canvas.snappedNav
        guard !navigator.mode.isFree else {
            drawing.label("free: no step until the halo hops back", at: canvas.snappedFocusSpot, MapDebugPalette.dim)
            return
        }
        let origin = navigator.focusedID.flatMap { slot($0)?.centre } ?? canvas.snappedFocusSpot
        if reachDirty || reach == nil {
            // The faces the swipe aims at: held still while it does (#2982).
            let candidates = navigator.aimCandidates()
            // The faces off the screen, read once for the whole turn.
            var offScreen: [MapSnappedPick.Candidate]?
            let held = { () -> [MapSnappedPick.Candidate] in
                if let offScreen { return offScreen }
                let read = canvas.snappedOffscreenCandidates()
                offScreen = read
                return read
            }
            let swept = MapDebugReach.sweep { navigator.debugPick($0, candidates: candidates, offScreen: held) }
            var scores: [Int: String] = [:]
            for arrow in swept.arrows {
                guard case .face(let face) = arrow.pick else { continue }
                scores[arrow.octant] = navigator.debugRanking(arrow.direction, candidates: candidates, offScreen: held)
                    .first { $0.candidate.id == face.id }.map(Self.why)
            }
            reach = (swept.arrows, swept.reached, scores)
            reachDirty = false
            reachAt = CACurrentMediaTime()
        }
        guard let reach else { return }
        for post in reach.reached {
            guard let slot = slot(post.id) else { continue }
            let color = MapDebugPalette.direction(post.octant)
            drawing.rect(outline(slot, inset: 3), color, corner: CGFloat(slot.corner) + 3, width: 2,
                         dash: post.byTrail ? [4, 3] : [])
            drawing.label(String(format: "%.0f°", post.span), at: CGPoint(x: slot.centre.x, y: outline(slot, inset: 3).maxY),
                          color, below: true)
        }
        let bounds = canvas.container.bounds.insetBy(dx: 10, dy: 10)
        for arrow in reach.arrows {
            let color = MapDebugPalette.direction(arrow.octant)
            let glyph = MapDebugReach.glyphs[arrow.octant]
            switch arrow.pick {
            case .face(let face):
                let target = slot(face.id)?.centre ?? face.centre
                let score = reach.scores[arrow.octant].map { " " + $0 } ?? ""
                if bounds.contains(target) {
                    drawing.arrow(origin, shortened(origin, target, by: 10), color)
                    drawing.label(glyph + score, at: along(origin, target, 0.55), color)
                } else if let edge = MapSnappedAim.edgePoint(
                    from: origin, direction: CGVector(dx: target.x - origin.x, dy: target.y - origin.y), in: bounds,
                    corner: 0
                ) {
                    drawing.arrow(origin, edge, color, dash: [6, 3])
                    drawing.label("\(glyph) off \(face.id)\(score)", at: edge, color)
                }
            case .retrace(let retrace, let drawn):
                let way = retrace.backwards ? "back" : "fwd"
                if let target = (drawn?.id ?? retrace.target.face).flatMap({ slot($0)?.centre }) ?? drawn?.centre {
                    drawing.arrow(origin, shortened(origin, target, by: 10), color, dash: [3, 3])
                    drawing.label("\(glyph) \(way)", at: along(origin, target, 0.55), color)
                } else {
                    drawing.label("\(glyph) \(way): far", at: along(origin, offset(origin, arrow.direction, 60), 1), color)
                }
            case .reach:
                let end = offset(origin, arrow.direction, 44)
                drawing.arrow(origin, end, color, width: 1, dash: [2, 3])
                drawing.label("\(glyph) reach", at: offset(origin, arrow.direction, 58), color)
            }
        }
        // The trail (#2924): the post a flick back returns to, and forward —
        // the way back only when it is first on the way (#2982).
        let trail = navigator.trail
        let retraced = Set(reach.reached.filter(\.byTrail).map(\.id))
        for (face, name) in [(trail.behind.last?.from.face, "back"), (trail.ahead.last?.to.face, "fwd")] {
            guard let face, let point = slot(face)?.centre else { continue }
            let applies = retraced.contains(face)
            let color = applies ? MapDebugPalette.finger : MapDebugPalette.dim
            drawing.line(origin, point, color, width: 1.5, dash: [1, 4], outlined: applies)
            drawing.label(applies ? (name == "back" ? "⟲ back" : "⟳ fwd") : "\(name): a face on the way", at: point,
                          color, below: true)
        }
        drawSatellites(&drawing, navigator.satellites, layout: canvas.faces.lastLayout)
        drawing.circle(origin, 4, MapDebugPalette.finger, fill: MapDebugPalette.finger)
    }

    /// The heard face's satellites as drawn (#2982, `MapSatellites`): the
    /// crown's grid (#2994, `PlacementSatellites.Grid`), each way's cell a
    /// thin dashed square — an empty way's names it — and each satellite
    /// ringed, with the axis it sits on — the faces the
    /// arrows step to — its true bearing's angle off that axis and its
    /// face, as the `MAPFACES satellites` lines print it (`NE Δ23° m42`),
    /// and a thin line from its post's true point to where it is drawn,
    /// with how far the lens moved it there (`PlacementLayout.crownShifts`).
    /// A face the lens left out says why: `✕ SW no seat`, `⛔ S blocked <m62`.
    private func drawSatellites(
        _ drawing: inout MapDebugDrawing, _ satellites: MapSatellites?, layout: PlacementLayout?
    ) {
        let shifts = layout?.crownShifts ?? [:]
        if let crown = layout?.crown, crown.heard == satellites?.heard {
            func way(_ axis: CGVector) -> String { MapSatellites.ways.first { $0.vector == axis }?.name ?? "?" }
            let taken = Set(crown.seated.values.map { way($0) })
            for (name, vector) in MapSatellites.ways {
                guard let cell = crown.grid?.frame(vector) else { continue }
                drawing.rect(cell, MapDebugPalette.focus.withAlphaComponent(0.45), width: 1, dash: [3, 3])
                if !taken.contains(name) {
                    drawing.label("□ \(name)", at: CGPoint(x: cell.midX, y: cell.midY), MapDebugPalette.dim)
                }
            }
            let misses = crown.unseated.map { ($0.id, "✕ \(way($0.axis)) no seat (\($0.by ?? "-"))") }
                + crown.blocked.map { ($0.id, "⛔ \(way($0.axis)) blocked <\($0.by ?? "-")") }
            for (id, text) in misses where crown.seated[id] == nil {
                guard let slot = slot(id) else { continue }
                let below = CGPoint(x: slot.centre.x, y: outline(slot, inset: 0).maxY)
                drawing.label("\(text) \(id)", at: below, MapDebugPalette.left, below: true)
            }
        }
        guard let satellites else { return }
        for satellite in satellites.satellites {
            guard let slot = slot(satellite.id) else { continue }
            let ring = outline(slot, inset: 7)
            drawing.rect(ring, MapDebugPalette.focus, corner: CGFloat(slot.corner) + 7, width: 2.5)
            let way = MapSatellites.ways[satellite.way].name
            let off = String(format: " Δ%.0f°", satellite.offAxis * 180 / .pi)
            let shift = shifts[satellite.id].map { String(format: " ↦%.0f", hypot($0.dx, $0.dy)) } ?? ""
            drawing.label(
                "◎ \(way)\(off) \(satellite.id)\(shift)", at: CGPoint(x: ring.midX, y: ring.minY), MapDebugPalette.focus
            )
            guard let truth = anchorPoint(satellite.id) else { continue }
            drawing.line(truth, slot.centre, MapDebugPalette.focus, width: 1, dash: [2, 2])
            drawing.circle(truth, 2.5, MapDebugPalette.focus, fill: MapDebugPalette.focus)
        }
    }

    // MARK: - The gesture

    /// The finger's path and speed, the scrub's rings (18 pt: the aim
    /// starts; 40: a plain step's distance, no face aimed; 120: the reach,
    /// a face aimed), the release projected with its speed; the live target
    /// and its runner-up with what ranked them; the cones when the reach
    /// layer is on; the release's decision.
    func buildTrace() -> MapDebugDrawing {
        var drawing = MapDebugDrawing()
        guard let canvas, isOn, hub.isOn(.trace) || hub.isOn(.reach), let start = trace.start else { return drawing }
        let navigator = canvas.snappedNav
        // The navigator's own: the swipe's corridor starts where the aim
        // began, over the faces as they stood then (#2982).
        let origin = navigator.aimOrigin(navigator.aimCandidates())
        let direction = trace.direction
        if hub.isOn(.reach), let direction {
            drawAimGeometry(&drawing, navigator, origin: origin, direction: direction, side: canvas.container.bounds)
        }
        guard hub.isOn(.trace) else { return drawing }
        let finger = trace.path.last ?? start
        let rings = [
            (MapStepScrub.start, "aim"), (MapSnappedNavTuning.standard.stepMinDistance, "plain step"),
            (MapStepScrub.reach, "reach"),
        ]
        for (radius, name) in rings {
            drawing.circle(start, radius, MapDebugPalette.threshold, width: 1, dash: name == "reach" ? [] : [3, 3],
                           outlined: true)
            drawing.label("\(Int(radius)) \(name)", at: CGPoint(x: start.x, y: start.y - radius), MapDebugPalette.dim)
        }
        if trace.path.count > 1 {
            let path = CGMutablePath()
            path.addLines(between: trace.path)
            drawing.stroke(path, MapDebugPalette.finger, width: 2.5, outlined: true)
        }
        let distance = hypot(trace.translation.dx, trace.translation.dy)
        if distance > 0.5 {
            let projected = distance + trace.speed * CGFloat(MapStepScrub.projection)
            let unit = CGVector(dx: trace.translation.dx / distance, dy: trace.translation.dy / distance)
            let mark = CGPoint(x: start.x + unit.dx * projected, y: start.y + unit.dy * projected)
            drawing.line(finger, mark, MapDebugPalette.threshold, width: 1, dash: [2, 2], outlined: true)
            drawing.circle(mark, 3, projected >= MapStepScrub.reach ? MapDebugPalette.grew : MapDebugPalette.shrank)
        }
        drawing.circle(finger, 6, MapDebugPalette.finger, width: 2, outlined: true)
        let rule = Self.stepRule(aimed: trace.target != nil, distance: distance, speed: trace.speed)
        let speedLine = String(format: "%.0f pt · %.0f pt/s", distance, trace.speed) + " (" + rule + ")"
        drawing.label(speedLine, at: CGPoint(x: finger.x, y: finger.y + 10), MapDebugPalette.finger, below: true)
        if let direction, distance >= MapStepScrub.start {
            drawTarget(&drawing, canvas, origin: origin, direction: direction)
        }
        if let decision = trace.decision {
            drawing.plate([(decision, trace.decisionColor)], at: CGPoint(x: max(8, finger.x - 120), y: finger.y + 30))
        }
        return drawing
    }

    /// The step's rule as the release applies it (#2982): a face aimed, the
    /// reach crossed, or projected past it with the speed
    /// (`MapStepScrub.commits`); none aimed, a plain step's distance or
    /// speed (`MapSwipeClassifier.isStep`).
    nonisolated static func stepRule(aimed: Bool, distance: CGFloat, speed: CGFloat) -> String {
        guard !aimed else {
            let projected = Double(distance) + Double(speed) * MapStepScrub.projection
            return String(
                format: "a face aimed: a step at ≥%.0f pt projected %.1f s, now %.0f pt",
                Double(MapStepScrub.reach), MapStepScrub.projection, projected
            )
        }
        let tuning = MapSnappedNavTuning.standard
        return String(
            format: "no face aimed: a step at ≥%.0f pt or ≥%.0f pt/s",
            Double(tuning.stepMinDistance), Double(tuning.stepMinSpeed)
        )
    }

    /// The corridor (#2982): the band a face wide along the way from the
    /// focused face's drawn centre, the fallback's ±45° cone, and the reach
    /// of the faces off the screen.
    private func drawAimGeometry(
        _ drawing: inout MapDebugDrawing, _ navigator: MapSnappedNavigator, origin: CGPoint, direction: CGVector,
        side bounds: CGRect
    ) {
        let length = hypot(direction.dx, direction.dy)
        guard length > 0 else { return }
        let tuning = navigator.tuning
        let far = max(bounds.width, bounds.height) * 1.2
        let color = MapDebugPalette.direction(MapDebugReach.octant(of: direction))
        let ux = direction.dx / length, uy = direction.dy / length
        let half = tuning.corridorHalfWidth
        let band = CGMutablePath()
        band.addLines(between: [
            CGPoint(x: origin.x - uy * half, y: origin.y + ux * half),
            CGPoint(x: origin.x - uy * half + ux * far, y: origin.y + ux * half + uy * far),
            CGPoint(x: origin.x + uy * half + ux * far, y: origin.y - ux * half + uy * far),
            CGPoint(x: origin.x + uy * half, y: origin.y - ux * half),
        ])
        band.closeSubpath()
        drawing.stroke(band, color, width: 1.5, fill: color.withAlphaComponent(0.12))
        drawing.wedge(origin, direction: direction, half: tuning.fallbackCone, radius: far,
                      color.withAlphaComponent(0.6), width: 1, dash: [4, 3])
        let reach = tuning.offscreenReach * navigator.host.snappedViewSide
        drawing.circle(origin, reach, color.withAlphaComponent(0.5), width: 1, dash: [10, 6])
        let cones = tuning.cones.map { "\(Int($0))" }.joined(separator: "/")
        drawing.label("corridor ±\(Int(half)) pt · else nearest ±\(Int(tuning.fallbackCone))° · off-screen: aim "
                      + "±\(Int(tuning.aimCone))°, cones ±\(cones)° within \(Int(reach)) pt",
                      at: offset(origin, direction, 190), color)
    }

    /// Why the ranking put a face where it did (#2982), in a few letters:
    /// where the corridor meets it, the fallback's distance, or off the
    /// screen the aim cone's distance or the cones' score.
    static func why(_ ranked: MapSnappedAim.Ranked) -> String {
        switch ranked.stage {
        case .corridor: String(format: "⟂%.0f", ranked.key)
        case .fallback: String(format: "±45 d%.0f", ranked.key)
        case .offScreen(_, let aimed) where aimed: String(format: "off d%.0f", ranked.key)
        case .offScreen(let cone, _): String(format: "off ±%.0f s%.0f", cone, ranked.key)
        }
    }

    /// The live target and its runner-up, with what ranked them, and what
    /// holds the target when it is not the best.
    private func drawTarget(
        _ drawing: inout MapDebugDrawing, _ canvas: MapboxCanvas, origin: CGPoint, direction: CGVector
    ) {
        let navigator = canvas.snappedNav
        // The frames the aim reads: as they stood when it began (#2982).
        let candidates = navigator.aimCandidates()
        let ranking = navigator.debugRanking(direction, candidates: candidates)
        if let retrace = navigator.retrace(direction) {
            let face = retrace.target.face ?? "a post"
            let applies = navigator.plannedRetrace(direction, onto: ranking.first?.candidate.id) != nil
            let way = retrace.backwards ? "back" : "forward"
            let text = applies ? "the trail: \(way) to \(face)" : "the trail's \(way) (\(face)): not first on the way"
            drawing.label(text, at: offset(origin, direction, 30), applies ? MapDebugPalette.finger : MapDebugPalette.dim)
        }
        let color = MapDebugPalette.direction(MapDebugReach.octant(of: direction))
        for (index, ranked) in ranking.prefix(2).enumerated() {
            let target = slot(ranked.candidate.id)?.centre ?? ranked.candidate.aimCentre
            let text = String(format: "%@ %@ %@ (a%.0f° d%.0f)", index == 0 ? "best" : "2nd", ranked.candidate.id,
                              Self.why(ranked), ranked.angle * 180 / .pi, ranked.distance)
            if index == 0 {
                drawing.arrow(origin, shortened(origin, target, by: 8), color, width: 3)
            } else {
                drawing.arrow(origin, shortened(origin, target, by: 8), color.withAlphaComponent(0.7), width: 1.5,
                              dash: [5, 4])
            }
            drawing.label(text, at: along(origin, target, index == 0 ? 0.7 : 0.45), index == 0 ? color : MapDebugPalette.dim)
        }
        if ranking.isEmpty {
            drawing.label("nothing in reach that way: the map reaches farther", at: offset(origin, direction, 50), color)
        }
        if let target = trace.target, let best = trace.best, target != best {
            let margin = Int(MapStepScrub.hysteresis)
            drawing.label("held: \(target) (±\(margin)° before it switches)",
                          at: offset(origin, direction, -30), MapDebugPalette.shrank)
        }
    }

}
#endif
