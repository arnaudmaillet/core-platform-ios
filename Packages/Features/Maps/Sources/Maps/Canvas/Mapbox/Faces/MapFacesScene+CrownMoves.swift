import QuartzCore

// A satellite changing seat stays in its own sector (#2992,
// `MapCrownSeatMove`): when a layout changes the crown round the same heard
// face — its one settle, a satellite replaced, a reserve held — each face
// whose move would cross another way's cell or the heard face fades out
// where it stood and in at its new place, its springs carrying it unseen
// under the visual layers; every other glides as before. Under Reduce
// Motion every seat change fades. A finger aiming ends the fades at once.

extension MapFacesScene {
    /// Before `layout` is drawn: the faces whose seat it changes round the
    /// same heard face, and that must not glide there, begin to fade.
    func noteCrownMoves(to layout: PlacementLayout) {
        guard let old = lastLayout?.crown, let heard = layout.crown.heard, old.heard == heard,
              let grid = layout.crown.grid, let frame = lastFrame else { return }
        let now = CACurrentMediaTime()
        for id in Set(layout.crown.seated.keys).union(old.seated.keys) {
            let before = old.seated[id], after = layout.crown.seated[id]
            guard before != after, let record = model.records[id], !record.isLeaving,
                  record.current.opacity > 0.01, record.current.scale > 0.001,
                  let entry = layout.entries.first(where: { $0.id == id }),
                  let anchor = frame.placed(record.anchor)?.point else { continue }
            let drawn = record.drawn
            let from = CGPoint(x: Double(anchor.x) + drawn.dx, y: Double(anchor.y) + drawn.dy)
            let to = CGPoint(x: anchor.x + entry.offset.dx, y: anchor.y + entry.offset.dy)
            let motion = MapCrownSeatMove.motion(
                from: from, to: to, side: grid.cell, grid: grid, own: [before, after].compactMap { $0 },
                reducesMotion: model.reduceMotion
            )
            guard motion == .fade else { continue }
            seatFades.begin(id, from: CGVector(dx: drawn.dx, dy: drawn.dy), at: now)
        }
    }

    /// One frame: each fading face drawn where its fade puts it, at its
    /// opacity; faded in and its springs at rest, its own again.
    func stepSeatFades(at now: CFTimeInterval) {
        guard !seatFades.isEmpty else { return }
        for (id, fade) in seatFades.fades {
            guard !aimHeld, let record = model.records[id], !record.isLeaving else {
                finishSeatFade(id)
                continue
            }
            let goal = record.motion.target
            let look = MapCrownSeatFades.look(of: fade, target: CGVector(dx: goal.dx, dy: goal.dy), at: now)
            let current = record.current
            let shift = CGVector(dx: Double(look.offset.dx) - current.dx, dy: Double(look.offset.dy) - current.dy)
            model.setVisualOffset(shift, of: id)
            model.setVisualAlpha(look.alpha, of: id)
            if MapCrownSeatFades.isFadedIn(fade, at: now), record.motion.isSettled(at: now) { finishSeatFade(id) }
        }
    }

    private func finishSeatFade(_ id: String) {
        seatFades.end(id)
        model.setVisualOffset(.zero, of: id)
        model.setVisualAlpha(1, of: id)
    }
}
