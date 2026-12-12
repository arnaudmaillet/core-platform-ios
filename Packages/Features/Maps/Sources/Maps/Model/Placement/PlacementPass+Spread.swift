import CoreGraphics
import CoreLocation
import Foundation

// The spread (#2822, #2863): a place's hidden posts round its true point as
// a flower (`PlacementSpread`), laid after every other marker so it never
// moves one; and a flower held as it was laid (#2829), laid before them.

extension PlacementPass {
    /// Where a considered candidate stands: its slot, its point, its scale.
    typealias SpreadPlace = (slot: Int, point: CGPoint, scale: Double)

    /// Lays each face's hidden posts out round its true point
    /// (`PlacementSpread`), after every other marker, so it never moves one:
    /// for each post spread, the anchor it is of. `slots`, `points` and
    /// `scales` are the considered candidates in placement order; `groups`,
    /// what each face hides. `held`: the top three's slots that stood as
    /// petals, left out of the pass (`PlacementSpread.held`).
    mutating func spread(
        _ spread: PlacementSpread, groups: [String: [String]], slots: [Int], points: [CGPoint], scales: [Double],
        projection: PlacementProjection, held: Set<Int> = []
    ) -> [String: String] {
        guard spread.bloom > 0, spread.maxPetals > 1, !groups.isEmpty else { return [:] }
        var placedAt: [String: SpreadPlace] = [:]
        for index in slots.indices {
            placedAt[candidates[slots[index]].id] = (slots[index], points[index], scales[index])
        }
        let anchors = entries.filter(\.tier.isFace)
        let neighbours = Self.spreadNeighbours(groups: groups, faces: anchors, placedAt: placedAt)
        var spreadOf: [String: String] = [:]
        for face in anchors {
            guard let members = groups[face.id], let anchor = placedAt[face.id] else { continue }
            for member in flower(
                face, anchor: anchor, members: members, spread: spread, placedAt: placedAt,
                neighbours: neighbours, projection: projection, held: held
            ) {
                spreadOf[member] = face.id
            }
        }
        return spreadOf
    }

    /// Every considered post by the face it belongs to: a face owns itself
    /// and its group.
    private static func spreadNeighbours(
        groups: [String: [String]], faces: [PlacementEntry], placedAt: [String: SpreadPlace]
    ) -> PlacementSpreadNeighbours {
        var neighbours = PlacementSpreadNeighbours()
        for face in faces {
            if let own = placedAt[face.id] { neighbours.insert(own.point, owner: face.id) }
            for member in groups[face.id] ?? [] {
                if let at = placedAt[member] { neighbours.insert(at.point, owner: face.id) }
            }
        }
        return neighbours
    }

    /// One face's flower: the face and the first of its hidden posts packed
    /// round its true point (`PlacementSpread.pack`), as many as keep every
    /// rule (one fewer at a time, two at least). Returns the hidden posts
    /// placed; none, and the face stays where the pass put it, when no
    /// flower fits.
    private mutating func flower(
        _ face: PlacementEntry, anchor: SpreadPlace, members: [String], spread: PlacementSpread,
        placedAt: [String: SpreadPlace], neighbours: PlacementSpreadNeighbours, projection: PlacementProjection,
        held: Set<Int>
    ) -> [String] {
        scale = anchor.scale
        let land: SpreadLand?
        if let lands = spread.land {
            // A face on the sea, or a camera flat there, spreads nothing.
            guard let found = Self.spreadLand(
                lands, at: candidates[anchor.slot].anchor, point: anchor.point, projection: projection
            ) else { return [] }
            land = found
        } else {
            land = nil
        }
        let around = SpreadAround(
            face: face.id, dot: anchor.point, mapAnchor: candidates[anchor.slot].anchor, freeArea: spread.freeArea,
            land: land
        )
        let order = Self.spreadOrder(members, of: anchor.point, placedAt: placedAt, candidates: candidates)
            .filter { placedAt[$0] != nil }
        guard !order.isEmpty else { return [] }
        let focus = order.first { id in
            placedAt[id].map { held.contains($0.slot) && topTiers[$0.slot] == .topFirst } ?? false
        }
        // The face's own footprint is the dot's room now: it moves into the
        // flower, or comes back if no flower fits.
        let footprint = footprints[anchor.slot]
        if let footprint { grid.retire(footprint) }
        let faceOutline = outline(slot: anchor.slot, tier: face.tier)
        // The first petal packed (the focus, else the anchor) faces the most
        // room, measured past any flower's reach.
        let first = focus.flatMap { placedAt[$0] }.map { petalOutline(slot: $0.slot, focused: true) } ?? faceOutline
        let headings = PlacementSpread.headings(
            room: headingRoom(around: around, reach: max(first.halfWidth, first.halfHeight),
                              farthest: 240, neighbours: neighbours),
            towards: spread.freeArea.map { CGVector(dx: $0.midX - anchor.point.x, dy: $0.midY - anchor.point.y) }
        )
        let rules = packing(spread)
        // The most petals first; for each count, the preferred heading
        // first, then the others while the first petal finds no spot (a
        // border or the chrome on one side turns the flower rather than thin
        // it); then the focus grown in place. A later petal refused searched
        // every ray already: one petal fewer. The faces' cap holds: a petal
        // is a face.
        var count = min(spread.maxPetals, 1 + order.count, 1 + max(config.maxFaces - faces, 0))
        while count >= 2 {
            var others = Array(order.prefix(count - 1))
            // The focus stays in its flower: a crowded one drops another
            // petal, never it (it would go back under the flower, small).
            if let focus, !others.contains(focus), let last = others.indices.last { others[last] = focus }
            let ids = [face.id] + others
            let outlines = ids.map { id in
                id == face.id
                    ? faceOutline : petalOutline(slot: placedAt[id]?.slot ?? anchor.slot, focused: id == focus)
            }
            let focusIndex = focus.flatMap { ids.firstIndex(of: $0) }
            let packOrder = PlacementSpread.packingOrder(count: ids.count, focus: focusIndex)
            let growths: [Int?] = focusIndex.map { [nil, $0] } ?? [nil]
            tries: for grows in growths {
                for heading in headings {
                    let packed = petalSpots(
                        outlines, order: packOrder, heading: heading, rules: rules, around: around,
                        neighbours: neighbours, grows: grows
                    )
                    guard case let .spots(spots) = packed else {
                        if case let .refused(turn) = packed, turn > 0 { break tries }
                        continue
                    }
                    let laid = PlacementSpread.Flower(
                        petals: ids, spots: Dictionary(uniqueKeysWithValues: zip(ids, spots)),
                        outlines: Dictionary(uniqueKeysWithValues: zip(ids, outlines)),
                        scale: Self.localScale(at: around.mapAnchor, point: anchor.point, projection: projection) ?? 1,
                        allowance: spread.allowance
                    )
                    return lay(laid, face: face.id, focus: focus, dot: anchor.point, bloom: spread.bloom,
                               placedAt: placedAt, faceTier: face.tier, replacingFace: true)
                }
            }
            count -= 1
        }
        if let footprint { grid.restore(footprint) }
        return []
    }

    /// Where `outlines`' petals stand round the dot, packed in `order` from
    /// `heading` (`PlacementSpread.pack`), each where `petalAllowed` takes
    /// it; the focus at `grows` grows in place on the free map if nothing
    /// takes it.
    private func petalSpots(
        _ outlines: [PlacementSpread.Outline], order: [Int], heading: Double, rules: PlacementSpread.Packing,
        around: SpreadAround, neighbours: PlacementSpreadNeighbours, grows: Int?
    ) -> PlacementSpread.Packed {
        PlacementSpread.pack(
            outlines, order: order, heading: heading, rules: rules,
            allowed: { index, offset in
                petalAllowed(
                    at: CGPoint(x: around.dot.x + offset.dx, y: around.dot.y + offset.dy), outline: outlines[index],
                    around: around, neighbours: neighbours
                )
            },
            grows: grows,
            onMap: { index, offset in Self.onFreeMap(outlines[index], at: offset, around: around) }
        )
    }

    /// The packing's rules at this map's scale.
    private func packing(_ spread: PlacementSpread) -> PlacementSpread.Packing {
        PlacementSpread.Packing(
            gap: spread.petalGap * scale, clearance: spread.dotClearance * scale,
            dot: PlacementSpread.dotDiameter / 2 * scale, petalSize: config.largeDiameter * scale / 2
        )
    }

    /// A flower's petals filed: each on the line from its own true point to
    /// its spot round the dot, `bloom` along it; the face's entry moved there,
    /// the dot kept clear. Remembered as laid. Returns the hidden posts
    /// placed.
    private mutating func lay(
        _ flower: PlacementSpread.Flower, face: String, focus: String?, dot: CGPoint, bloom: Double,
        placedAt: [String: SpreadPlace], faceTier: PlacementTier, replacingFace: Bool
    ) -> [String] {
        var placed: [String] = []
        for id in flower.petals {
            guard let at = placedAt[id], let offset = flower.spots[id] else { continue }
            let spot = CGPoint(x: dot.x + offset.dx, y: dot.y + offset.dy)
            let stand = PlacementSpread.bloomed(own: at.point, spot: spot, bloom: bloom)
            let moved = CGVector(dx: stand.x - at.point.x, dy: stand.y - at.point.y)
            scale = at.scale
            if id == face {
                if replacingFace {
                    move(face, slot: at.slot, tier: faceTier, offset: moved, anchor: at.point)
                } else {
                    commit(slot: at.slot, tier: faceTier, offset: moved, anchor: at.point)
                }
            } else if id == focus {
                commit(slot: at.slot, tier: .topFirst, offset: moved, anchor: at.point)
                placed.append(id)
            } else if let outline = flower.outlines[id] {
                commitPetal(slot: at.slot, at: stand, anchor: at.point, outline: outline)
                placed.append(id)
            }
            if id != face {
                spreadMemory.offsets[id] = moved
                spreadMemory.faceOf[id] = face
            }
        }
        // Nothing stands on the dot.
        grid.insert(x: dot.x, y: dot.y, radius: PlacementSpread.dotDiameter / 2 * scale)
        spreadMemory.flowers[face] = flower
        laidFlowers[face] = flower.petals.filter { $0 == face || placed.contains($0) }
        return placed
    }

    /// The room each heading leaves the face from its true point, in points:
    /// how far a disc of `reach` may go that way (to `farthest`, at least
    /// where the anchor stands) before a marker, the chrome, the border or
    /// the sea stops it.
    private func headingRoom(
        around: SpreadAround, reach: Double, farthest: Double, neighbours: PlacementSpreadNeighbours
    ) -> [Double] {
        let step = 4.0
        return (0..<PlacementSpread.headings).map { index in
            let angle = Double(index) * 2 * Double.pi / Double(PlacementSpread.headings)
            let unit = PlacementSpread.spot(angle: angle, radius: 1)
            var room = 0.0
            var distance = reach + step
            while distance <= farthest {
                let point = CGPoint(
                    x: around.dot.x + unit.dx * CGFloat(distance), y: around.dot.y + unit.dy * CGFloat(distance)
                )
                guard petalAllowed(at: point, outline: .circle(reach), around: around, neighbours: neighbours)
                else { break }
                room = distance
                distance += step
            }
            return room
        }
    }

    /// A petal's outline at its default size (the satellite's): its shape's
    /// corner for a media post; the focus at its top size.
    private func petalOutline(slot: Int, focused: Bool) -> PlacementSpread.Outline {
        if focused { return outline(slot: slot, tier: .topFirst) }
        let radius = config.largeDiameter * scale / 2
        let shape = candidates[slot].shape
        return PlacementSpread.Outline(
            halfWidth: radius, halfHeight: radius, corner: shape.isCircle ? radius : radius * shape.corner
        )
    }

    /// `slot`'s outline at `tier`.
    private func outline(slot: Int, tier: PlacementTier) -> PlacementSpread.Outline {
        let radius = scaledRadius(slot: slot, tier: tier)
        let half = halves(slot: slot, tier: tier) ?? (radius, radius)
        return PlacementSpread.Outline(
            halfWidth: half.width, halfHeight: half.height,
            corner: corner(slot: slot, tier: tier) ?? min(half.width, half.height)
        )
    }

    /// Files a petal at `spot`: the satellites' tier, at its outline's size
    /// (`PlacementEntry.diameter`, back at scale 1).
    private mutating func commitPetal(slot: Int, at spot: CGPoint, anchor: CGPoint, outline: PlacementSpread.Outline) {
        let radius = outline.halfWidth
        footprints[slot] = grid.insert(
            x: spot.x, y: spot.y, radius: radius,
            corner: outline.corner < radius - 1e-9 ? outline.corner : nil, halves: nil
        )
        entries.append(PlacementEntry(
            id: candidates[slot].id, tier: PlacementSpread.satelliteTier,
            offset: CGVector(dx: spot.x - anchor.x, dy: spot.y - anchor.y), diameter: 2 * radius / max(scale, 1e-6)
        ))
        faces += 1
    }

    /// Whether a petal of `outline` may stand at `spot`: on the free map,
    /// clear of every marker, no nearer another place's posts than its dot,
    /// on its dot's land.
    private func petalAllowed(
        at spot: CGPoint, outline: PlacementSpread.Outline, around: SpreadAround,
        neighbours: PlacementSpreadNeighbours
    ) -> Bool {
        guard Self.onFreeMap(
            outline, at: CGVector(dx: spot.x - around.dot.x, dy: spot.y - around.dot.y), around: around
        ) else { return false }
        guard isFree(outline, at: spot) else { return false }
        let dx = Double(spot.x - around.dot.x), dy = Double(spot.y - around.dot.y)
        let own = (dx * dx + dy * dy).squareRoot()
        guard !neighbours.hasOther(nearerThan: own, to: spot, owner: around.face) else { return false }
        guard let land = around.land else { return true }
        let offset = land.inverse.mapOffset(dx: dx, dy: dy)
        return land.test(MapPoint(x: around.mapAnchor.x + offset.dx, y: around.mapAnchor.y + offset.dy).coordinate)
    }

    /// Whether `outline` at `offset` from the dot stands wholly on the free
    /// map (off the bars, the row and the sheets). True without one.
    private static func onFreeMap(
        _ outline: PlacementSpread.Outline, at offset: CGVector, freeArea: CGRect?, dot: CGPoint
    ) -> Bool {
        guard let freeArea else { return true }
        return freeArea.insetBy(dx: CGFloat(outline.halfWidth), dy: CGFloat(outline.halfHeight))
            .contains(CGPoint(x: dot.x + offset.dx, y: dot.y + offset.dy))
    }

    private static func onFreeMap(
        _ outline: PlacementSpread.Outline, at offset: CGVector, around: SpreadAround
    ) -> Bool {
        onFreeMap(outline, at: offset, freeArea: around.freeArea, dot: around.dot)
    }

    /// Whether `outline` at `spot` clears every marker placed (a touch is
    /// the most refused): a circle, a rounded square or a rectangle.
    private func isFree(_ outline: PlacementSpread.Outline, at spot: CGPoint) -> Bool {
        let square = abs(outline.halfWidth - outline.halfHeight) < 1e-9
        let round = square && outline.corner >= outline.halfWidth - 1e-9
        return grid.isFree(
            x: spot.x, y: spot.y, radius: max(outline.halfWidth, outline.halfHeight),
            corner: round ? nil : outline.corner,
            halves: square ? nil : (outline.halfWidth, outline.halfHeight), clearance: PlacementSpread.touch
        )
    }

    /// The face's entry moved to `offset` (it stands on a petal's spot now):
    /// in its place in the entries, so it keeps its draw order, and filed in
    /// the grid there.
    private mutating func move(_ id: String, slot: Int, tier: PlacementTier, offset: CGVector, anchor: CGPoint) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else {
            return commit(slot: slot, tier: tier, offset: offset, anchor: anchor)
        }
        entries[index] = PlacementEntry(id: id, tier: tier, offset: offset)
        footprints[slot] = grid.insert(
            x: anchor.x + offset.dx, y: anchor.y + offset.dy, radius: scaledRadius(slot: slot, tier: tier),
            corner: corner(slot: slot, tier: tier), halves: halves(slot: slot, tier: tier)
        )
    }

    // MARK: - The held flower (#2829)

    /// What the held flowers placed: their anchors, their slots, their
    /// petals and the anchor each stands round.
    struct Frozen {
        var faces: Set<String> = []
        var slots: Set<Int> = []
        var members: Set<String> = []
        var spreadOf: [String: String] = [:]
    }

    /// A flower as it was laid (the owner 2026-12-11: steps must be
    /// predictable, no petal comes or goes), placed before every marker
    /// that is in none: each petal on its spot round the dot, at the bloom
    /// the zoom allows now. Nothing is laid again: a petal that grew (the
    /// focus, an anchor become a top) steps straight out from the dot, and
    /// pushes the others straight out just enough (#2829). Through a little
    /// zoom it keeps its size on the screen. Nil: its anchor is not on the
    /// screen, the zoom went past `PlacementSpread.frozenScales`, or an
    /// earlier flower took one of its spots; the pass lays it again.
    mutating func placeFrozen(
        _ spread: PlacementSpread, focus: String?, face: String, flower: PlacementSpread.Flower,
        placedAt: [String: SpreadPlace], projection: PlacementProjection, taken: Set<String> = []
    ) -> Frozen? {
        guard let anchor = placedAt[face],
              let local = Self.localScale(
                  at: candidates[anchor.slot].anchor, point: anchor.point, projection: projection
              ),
              PlacementSpread.frozenScales.contains(local / flower.scale) else { return nil }
        scale = anchor.scale
        let petals = flower.petals.filter { $0 == face || (placedAt[$0] != nil && !taken.contains($0)) }
        guard petals.count >= 2, petals.first == face else { return nil }
        let faceTier = topTiers[anchor.slot] ?? ceiling(of: anchor.slot)
        let focused = focus.flatMap { $0 != face && petals.contains($0) ? $0 : nil }
        // Each petal at the size it is DRAWN now: the anchor at its tier, the
        // focus at its top size, one laid as the focus back at a petal's.
        var now = flower.outlines
        now[face] = outline(slot: anchor.slot, tier: faceTier)
        for id in petals where id != face {
            guard let slot = placedAt[id]?.slot else { continue }
            let drawn = petalOutline(slot: slot, focused: id == focused)
            if id == focused || now[id].map({ $0.exceeds(drawn) }) ?? true { now[id] = drawn }
        }
        let rules = packing(spread)
        // The packing on the drawn size: one that shrank (an anchor that
        // left the three) slides in as near the dot as the others let it;
        // one that grew grows in place and pushes the others straight out.
        var held = flower
        held.petals = petals
        held.spots = PlacementSpread.grown(
            PlacementSpread.shrunk(flower.spots, petals: petals, now: now, laid: flower.outlines, rules: rules),
            petals: petals, now: now, laid: flower.outlines, gap: rules.gap, clearance: rules.clearance,
            dot: rules.dot
        )
        held.outlines = now
        for id in petals {
            guard let offset = held.spots[id], let outline = now[id], let laid = flower.spots[id] else { return nil }
            // No petal stranded far out, none pushed off the free map: it
            // is laid again, the focus kept in it.
            let length = Double(offset.dx * offset.dx + offset.dy * offset.dy).squareRoot()
            if length > 1e-9 {
                let unit = CGVector(dx: Double(offset.dx) / length, dy: Double(offset.dy) / length)
                guard length <= PlacementSpread.farthest(outline, along: unit, rules: rules) + 1e-6 else { return nil }
            }
            let grew = flower.outlines[id].map { outline.exceeds($0) } ?? false
            if offset != laid, !grew,
               !Self.onFreeMap(outline, at: offset, freeArea: spread.freeArea, dot: anchor.point) { return nil }
        }
        // An earlier flower stands on one of its spots: it is laid again.
        for id in petals {
            guard let at = placedAt[id], let offset = held.spots[id], let outline = now[id] else { return nil }
            let spot = PlacementSpread.bloomed(
                own: at.point, spot: CGPoint(x: anchor.point.x + offset.dx, y: anchor.point.y + offset.dy),
                bloom: spread.bloom
            )
            guard isFree(outline, at: spot) else { return nil }
        }
        let placed = lay(held, face: face, focus: focused, dot: anchor.point, bloom: spread.bloom, placedAt: placedAt,
                         faceTier: faceTier, replacingFace: false)
        // Remembered as it was laid, not as it grew.
        spreadMemory.flowers[face] = flower
        var frozen = Frozen(faces: [face])
        frozen.slots.insert(anchor.slot)
        for id in placed {
            if let slot = placedAt[id]?.slot { frozen.slots.insert(slot) }
            frozen.members.insert(id)
            frozen.spreadOf[id] = face
        }
        return frozen
    }

    // MARK: - Shared

    /// The map's scale at `mapAnchor`, which lands on `point`: screen points
    /// per map point, by area. Nil: flat there, or not visible.
    static func localScale(at mapAnchor: MapPoint, point: CGPoint, projection: PlacementProjection) -> Double? {
        let step = PlacementSpread.inverseStep
        guard let east = projection.screenPoint(MapPoint(x: mapAnchor.x + step, y: mapAnchor.y)),
              let south = projection.screenPoint(MapPoint(x: mapAnchor.x, y: mapAnchor.y + step)) else { return nil }
        let determinant = (east.x - point.x) * (south.y - point.y) - (south.x - point.x) * (east.y - point.y)
        let scale = Double(abs(determinant)).squareRoot() / step
        return scale.isFinite && scale > 0 ? scale : nil
    }

    /// A face's land and the way back from the screen to the map there.
    typealias SpreadLand = (test: @Sendable (CLLocationCoordinate2D) -> Bool, inverse: PlacementSpread.LocalInverse)

    /// What a flower's petals must keep to.
    private struct SpreadAround {
        let face: String
        /// The true point: the dot.
        let dot: CGPoint
        let mapAnchor: MapPoint
        let freeArea: CGRect?
        let land: SpreadLand?
    }

    /// The land under `mapAnchor`, and the camera's local inverse there.
    private static func spreadLand(
        _ lands: @Sendable (CLLocationCoordinate2D) -> (@Sendable (CLLocationCoordinate2D) -> Bool)?,
        at mapAnchor: MapPoint, point: CGPoint, projection: PlacementProjection
    ) -> SpreadLand? {
        let step = PlacementSpread.inverseStep
        guard let test = lands(mapAnchor.coordinate),
              let east = projection.screenPoint(MapPoint(x: mapAnchor.x + step, y: mapAnchor.y)),
              let south = projection.screenPoint(MapPoint(x: mapAnchor.x, y: mapAnchor.y + step)),
              let inverse = PlacementSpread.LocalInverse(at: point, east: east, south: south, step: step)
        else { return nil }
        return (test, inverse)
    }

    /// A face's hidden posts in the order they spread: its group's, the
    /// priority's; between two of equal priority, the nearer the face first.
    static func spreadOrder(
        _ members: [String], of point: CGPoint,
        placedAt: [String: SpreadPlace], candidates: [PlacementCandidate]
    ) -> [String] {
        func distance(_ id: String) -> Double {
            guard let at = placedAt[id] else { return .infinity }
            let dx = Double(at.point.x - point.x), dy = Double(at.point.y - point.y)
            return dx * dx + dy * dy
        }
        return members.enumerated().sorted { lhs, rhs in
            let left = placedAt[lhs.element].map { candidates[$0.slot].priority }
            let right = placedAt[rhs.element].map { candidates[$0.slot].priority }
            if let left, let right, left == right {
                let near = distance(lhs.element), far = distance(rhs.element)
                if near != far { return near < far }
            }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }
}
