import CoreGraphics

// The heard face's satellites on the faces (#2982, the owner 2026-12-16: a
// magnifier round the heard face; `MapSatellites`, `PlacementSatellites`).
//
// - **One seat.** The top three are no longer a size: the placement reads
//   the heard face alone as a top (`placedTops`); the pick's second and third
//   are laid as any face, or as satellites if they are. "Bigger" means a face
//   a step reaches from here.
// - **The satellites** grow round the heard face in the same layout as its
//   own growth — one spring, one timing — and the last heard face's shrink
//   back in it. They change only when the canvas freezes new ones
//   (`setSatellites`): never from a layout they changed.
// - **On their way's axis** (the owner 2026-12-16): each turns round the
//   heard face onto its way's ray, by `PlacementConfig.satelliteAxisCap` at
//   most (`PlacementSatellites.seat`), and glides there with the rest of the
//   layout; turned past `satelliteTetherShift`, its true point shows with
//   a faint tether (`MapFlowerShadows`, `PlacementLayout.tethers`).
// - **While a finger aims**, nothing moves; the target grows over every
//   face, but never over the heard face: it slides straight away from it
//   just enough (`aimNudge`).

extension MapFacesScene {
    /// The tops the placement lays (#2982): the heard face alone.
    var placedTops: [String] { Array(topIDs.prefix(1)) }

    /// The satellites, while they are the heard face's.
    var activeSatellites: MapSatellites? {
        guard let satellites, satellites.heard == topIDs.first else { return nil }
        return satellites
    }

    /// What a pass is laid for: the heard face and its satellites, with
    /// their ways (the axes they sit on). A change of either runs a pass, or
    /// relenses a held layout (`PlacementSchedule`, `PlacementHold`).
    var placementKey: [String] {
        placedTops + (activeSatellites?.satellites.map { "satellite:\($0.id)@\($0.way)" }.sorted() ?? [])
    }

    /// The heard face's satellites are `new` now: the next frame lays them.
    func setSatellites(_ new: MapSatellites?) {
        guard new != satellites else { return }
        satellites = new
        setNeedsFrame()
    }

    /// How far the aimed `id`, drawn now, slides so it never covers the
    /// heard face (#2982): straight away from the heard face's centre, just
    /// enough to keep `PlacementLens.Rules.gap` from it; zero when it clears.
    func aimNudge(of id: String) -> CGVector {
        guard let frame = lastFrame, let heard = haloID ?? topIDs.first, heard != id,
              let record = model.records[id],
              let mine = model.slot(of: id, includingHidden: true, placing: { frame.placed($0) }),
              let theirs = model.slot(of: heard, includingHidden: true, placing: { frame.placed($0) }),
              !theirs.isDot else { return .zero }
        // Where it stands without the slide.
        let shift = record.visualOffset
        let centre = CGPoint(x: mine.centre.x - shift.dx, y: mine.centre.y - shift.dy)
        return Self.nudge(
            Self.outline(mine), at: centre, clearOf: Self.outline(theirs), at: theirs.centre,
            gap: PlacementLens.Rules.standard.gap
        )
    }

    /// `own` at `centre` moved straight away from `other` at `there` the
    /// least to keep `gap` from it. Pure.
    nonisolated static func nudge(
        _ own: PlacementSpread.Outline, at centre: CGPoint, clearOf other: PlacementSpread.Outline, at there: CGPoint,
        gap: Double
    ) -> CGVector {
        let from = CGVector(dx: there.x, dy: there.y)
        let startX = Double(centre.x), startY = Double(centre.y)
        let dx = startX - Double(there.x), dy = startY - Double(there.y)
        let length = (dx * dx + dy * dy).squareRoot()
        let unitX = length > 0.5 ? dx / length : 0, unitY = length > 0.5 ? dy / length : -1
        func clears(_ distance: Double) -> Bool {
            let spot = CGVector(dx: startX + unitX * distance, dy: startY + unitY * distance)
            return PlacementSpread.gap(own, at: spot, other, at: from) >= gap
        }
        guard !clears(0) else { return .zero }
        var high = 8.0
        while !clears(high), high < 4096 { high *= 2 }
        var low = 0.0
        for _ in 0..<20 {
            let middle = (low + high) / 2
            if clears(middle) { high = middle } else { low = middle }
        }
        return CGVector(dx: unitX * high, dy: unitY * high)
    }

    /// A slot's outline: its halves and its corner.
    private static func outline(_ slot: MapFaceSlot) -> PlacementSpread.Outline {
        let halves = slot.halves
        return PlacementSpread.Outline(halfWidth: halves.width, halfHeight: halves.height, corner: slot.corner)
    }
}
