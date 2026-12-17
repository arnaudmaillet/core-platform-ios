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
// - **In a crown** (the owner 2026-12-16), a fixed 3×3 grid (#2994, the
//   owner 2026-12-17: the same eight places for every heard post): each
//   sits on its way's cell round the heard face and its pill, `PlacementConfig
//   .satelliteCrownGap` off, at the crown's one size, whatever its true
//   distance (`PlacementSatellites.Grid`), and glides there with the rest
//   of the layout; drawn past `satelliteTetherShift` from its true point, that
//   point shows with a faint tether (`MapFlowerShadows`,
//   `PlacementLayout.tethers`). Resting, nothing else moves them.
// - **While a finger aims**, nothing moves; the target grows over every
//   face, but never over the heard face: it grows outward from its seat, its
//   edge keeping its crown gap from the heard face (`aimNudge`).
// - **At the commit** the new heard face glides to its true point, not its
//   seat (`pinFocus`), and its own crown forms round it in the same layout.
// - **A seat never moves** (#2994): the lens seats each way's satellite on
//   its grid cell, clear of the free map's edge and the chrome, or gives
//   the way to its next reserve, or leaves it empty, a gap in the grid; and
//   drops a satellite another lies on the path to (r22, the owner: a target
//   is never reachable past another on its path). The targets and the overlay read
//   the crown as drawn (`activeSatellites`), the placement the frozen one
//   (`frozenSatellites`).

extension MapFacesScene {
    /// The tops the placement lays (#2982): the heard face alone.
    var placedTops: [String] { Array(topIDs.prefix(1)) }

    /// The satellites as frozen, while they are the heard face's: what
    /// the placement seats.
    var frozenSatellites: MapSatellites? {
        guard let satellites, satellites.heard == topIDs.first else { return nil }
        return satellites
    }

    /// The satellites as drawn (#2982, r22): the frozen crown's faces the
    /// last layout seated on their way's axis round this heard face — what
    /// a step reaches and the debug overlay rings. Empty till a layout
    /// seats them.
    var activeSatellites: MapSatellites? {
        guard let frozen = frozenSatellites else { return nil }
        let crown = lastLayout?.crown
        return frozen.drawn(crown?.heard == frozen.heard ? crown?.seated ?? [:] : [:])
    }

    /// What a pass is laid for: the heard face and its satellites, with
    /// their ways (the axes they sit on), their reserves and the heard
    /// pill. A change runs a pass, or relenses a held layout
    /// (`PlacementSchedule`, `PlacementHold`).
    var placementKey: [String] {
        guard let frozen = frozenSatellites else { return placedTops }
        guard !haloSuppressed else { return placedTops + Self.crownKey(frozen) }
        let pill = heardPill.map { "pill:\(Int($0.width.rounded()))x\(Int($0.height.rounded()))" }
        return placedTops + Self.crownKey(frozen) + ["crown keep-out"] + (pill.map { [$0] } ?? [])
    }

    private static func crownKey(_ crown: MapSatellites) -> [String] {
        crown.satellites.map { "satellite:\($0.id)@\($0.way)" }.sorted()
            + crown.reserves.map { "reserve:\($0.id)@\($0.way)" }.sorted()
    }

    /// The satellites the placement reads (#2982): the others keep out of
    /// their crown, and the satellites off the heard pill, only while
    /// snapped — free, the halo is out (`haloSuppressed`) and no step reads
    /// the crown.
    var placedSatellites: PlacementSatellites? {
        guard var placement = frozenSatellites?.placement else { return nil }
        placement.keepsOut = !haloSuppressed
        placement.pill = haloSuppressed ? nil : heardPill
        return placement
    }

    /// The heard pill's size is `size` now (#2948): the crown keeps off it.
    func setHeardPill(_ size: CGSize?) {
        let rounded = size.map { CGSize(width: $0.width.rounded(), height: $0.height.rounded()) }
        guard rounded != heardPill else { return }
        heardPill = rounded
        setNeedsFrame()
    }

    /// The heard face's satellites are `new` now: the next frame lays them.
    func setSatellites(_ new: MapSatellites?) {
        guard new != satellites else { return }
        satellites = new
        setNeedsFrame()
    }

    /// The satellites the pass lays no more (#2982, the owner after r21),
    /// each with the face hiding it, if any: absent from its layout before
    /// the lens (`laidLayout`) — hidden in a neighbour's group (`groups`),
    /// gone from the data — or off the map's projection. No layout draws
    /// them (the lens never drops a satellite it is given): their axis
    /// points to nothing. Not counted: a picture not landed yet (it lands a
    /// frame or so later, drawn from the marker's own card), a seat past
    /// the screen's edge (any face on that axis would sit there).
    func unlaidSatellites() -> [(id: String, hider: String?)] {
        guard let crown = frozenSatellites, let frame = lastFrame, let laid = laidLayout else { return [] }
        let ids = Set(laid.entries.map(\.id))
        return crown.satellites.compactMap { satellite -> (id: String, hider: String?)? in
            let id = satellite.id
            if ids.contains(id), let record = model.records[id], !record.isLeaving,
               frame.screenPoint(record.anchor) != nil { return nil }
            return (id: id, hider: laid.groups.first { $0.value.contains(id) }?.key)
        }
    }

    /// The faces drawn on `screen` now (#2982, after r21): in the layout
    /// drawn, a face or a dot the crown's keep-out made of one, standing
    /// inside it, open, staying — what a satellite the pass no longer lays
    /// gives its axis to.
    func shownFaceIDs(on screen: CGRect) -> Set<String> {
        guard let frame = lastFrame, let layout = lastLayout else { return [] }
        return Set(layout.entries.compactMap { entry -> String? in
            guard let record = model.records[entry.id], !record.isLeaving, !record.isLocked,
                  let anchor = frame.screenPoint(record.anchor),
                  screen.contains(CGPoint(x: anchor.x + entry.offset.dx, y: anchor.y + entry.offset.dy))
            else { return nil }
            return entry.id
        })
    }

    /// How far the aimed `id`, drawn now, slides so it never covers the
    /// heard face (#2982): out along its way's axis when it is a satellite,
    /// else straight away from the heard face's centre, just enough to keep
    /// `aimRoom` from it — its crown seat's gap, so it grows outward from
    /// its seat (r26) — zero when it clears. The aimed target's only: a
    /// resting satellite never slides.
    func aimNudge(of id: String) -> CGVector {
        guard let frame = lastFrame, let heard = haloID ?? topIDs.first, heard != id,
              let record = model.records[id],
              let mine = model.slot(of: id, includingHidden: true, placing: { frame.placed($0) }),
              let theirs = model.slot(of: heard, includingHidden: true, placing: { frame.placed($0) }),
              !theirs.isDot else { return .zero }
        // Where it stands without the slide.
        let shift = record.visualOffset
        let centre = CGPoint(x: mine.centre.x - shift.dx, y: mine.centre.y - shift.dy)
        let way = activeSatellites?.satellites.first(where: { $0.id == id })?.way
        let axis = way.map { MapSatellites.ways[$0].vector }
        return Self.nudge(
            Self.outline(mine), at: centre, clearOf: Self.outline(theirs), at: theirs.centre, gap: aimRoom(of: id),
            along: axis
        )
    }

    /// `own` at `centre` moved the least to keep `gap` from `other` at
    /// `there`: out along the unit `axis` when given (a satellite's way),
    /// else straight away from `there`. Pure.
    nonisolated static func nudge(
        _ own: PlacementSpread.Outline, at centre: CGPoint, clearOf other: PlacementSpread.Outline, at there: CGPoint,
        gap: Double, along axis: CGVector? = nil
    ) -> CGVector {
        let from = CGVector(dx: there.x, dy: there.y)
        let startX = Double(centre.x), startY = Double(centre.y)
        let dx = axis.map { Double($0.dx) } ?? startX - Double(there.x)
        let dy = axis.map { Double($0.dy) } ?? startY - Double(there.y)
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
