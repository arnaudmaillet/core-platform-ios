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
    /// rule (one fewer at a time, two at least). The anchor first, then its
    /// posts by priority, every one at a face's default size: the same posts
    /// give the same flower whoever is selected (#2829). Returns the hidden
    /// posts placed; none, and the face stays where the pass put it, when no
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
        // A focused petal whose held flower is laid again (the zoom moved
        // on): it is laid at a petal's size like the others, then grows in
        // place (`settle`).
        let focus = order.first { id in
            placedAt[id].map { held.contains($0.slot) && topTiers[$0.slot] == .topFirst } ?? false
        }
        // The face's own footprint is the dot's room now: it moves into the
        // flower, or comes back if no flower fits.
        let footprint = footprints[anchor.slot]
        if let footprint { grid.retire(footprint) }
        let faceOutline = outline(slot: anchor.slot, tier: face.tier)
        // The anchor, packed first, faces the most room, measured past any
        // flower's reach.
        let headings = PlacementSpread.headings(
            room: headingRoom(around: around, reach: max(faceOutline.halfWidth, faceOutline.halfHeight),
                              farthest: 240, neighbours: neighbours),
            towards: spread.freeArea.map { CGVector(dx: $0.midX - anchor.point.x, dy: $0.midY - anchor.point.y) }
        )
        let rules = packing(spread)
        // The most petals first; for each count, the preferred heading
        // first, then the others while the anchor finds no spot (a border or
        // the chrome on one side turns the flower rather than thin it). A
        // later petal refused searched every ray already: one petal fewer.
        // The faces' cap holds: a petal is a face.
        var count = min(spread.maxPetals, 1 + order.count, 1 + max(config.maxFaces - faces, 0))
        while count >= 2 {
            let ids = [face.id] + order.prefix(count - 1)
            let outlines = ids.map { id in
                id == face.id ? faceOutline : petalOutline(slot: placedAt[id]?.slot ?? anchor.slot, focused: false)
            }
            for heading in headings {
                let packed = PlacementSpread.pack(outlines, heading: heading, rules: rules) { index, offset in
                    petalAllowed(
                        at: CGPoint(x: around.dot.x + offset.dx, y: around.dot.y + offset.dy),
                        outline: outlines[index], around: around, neighbours: neighbours
                    )
                }
                guard case let .spots(spots) = packed else {
                    if case let .refused(turn) = packed, turn > 0 { break }
                    continue
                }
                let laid = PlacementSpread.Flower(
                    petals: ids, spots: Dictionary(uniqueKeysWithValues: zip(ids, spots)),
                    outlines: Dictionary(uniqueKeysWithValues: zip(ids, outlines)),
                    scale: Self.localScale(at: around.mapAnchor, point: anchor.point, projection: projection) ?? 1,
                    allowance: spread.allowance
                )
                // The focus past the flower's count joins it where it fits.
                var guest: CGVector?
                if let focus, !ids.contains(focus), let slot = placedAt[focus]?.slot {
                    let outline = petalOutline(slot: slot, focused: false)
                    guest = PlacementSpread.added(
                        outline, to: zip(outlines, spots).map { (outline: $0, spot: $1) }, heading: heading,
                        rules: rules
                    ) { offset in
                        petalAllowed(
                            at: CGPoint(x: around.dot.x + offset.dx, y: around.dot.y + offset.dy), outline: outline,
                            around: around, neighbours: neighbours
                        )
                    }
                }
                return settle(
                    laid, petals: ids, Settling(face: face.id, anchor: anchor, tier: face.tier, replacingFace: true),
                    focus: focus, guest: guest, spread: spread, placedAt: placedAt
                )
            }
            count -= 1
        }
        if let footprint { grid.restore(footprint) }
        return []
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
        Self.isFree(outline, at: CGVector(dx: spot.x, dy: spot.y), in: grid)
    }

    /// Whether `outline` at `centre` clears every marker in `grid` (a touch
    /// is the most refused).
    private static func isFree(
        _ outline: PlacementSpread.Outline, at centre: CGVector, in grid: PlacementCollisionGrid
    ) -> Bool {
        let shape = footprintShape(outline)
        return grid.isFree(
            x: centre.dx, y: centre.dy, radius: shape.radius, corner: shape.corner, halves: shape.halves,
            clearance: PlacementSpread.touch
        )
    }

    /// Files `outline` at `centre` in `grid`.
    private static func file(
        _ outline: PlacementSpread.Outline, at centre: CGVector, in grid: inout PlacementCollisionGrid
    ) {
        let shape = footprintShape(outline)
        grid.insert(x: centre.dx, y: centre.dy, radius: shape.radius, corner: shape.corner, halves: shape.halves)
    }

    /// `outline` as the grid reads it: a circle, a rounded square or a
    /// rounded rectangle.
    private static func footprintShape(
        _ outline: PlacementSpread.Outline
    ) -> (radius: Double, corner: Double?, halves: (width: Double, height: Double)?) {
        let square = abs(outline.halfWidth - outline.halfHeight) < 1e-9
        let round = square && outline.corner >= outline.halfWidth - 1e-9
        return (
            max(outline.halfWidth, outline.halfHeight), round ? nil : outline.corner,
            square ? nil : (outline.halfWidth, outline.halfHeight)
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

    /// A held flower that stands as it was laid: its anchor, the flower as
    /// laid, and the petals it keeps (on the screen, in no flower before
    /// it).
    struct Holding {
        let face: String
        let flower: PlacementSpread.Flower
        let petals: [String]
    }

    /// The held flowers, and every petal's footprint as laid (its laid
    /// outline where it stands at this bloom, from the screen's origin).
    struct Held {
        var flowers: [Holding] = []
        var laid: [(outline: PlacementSpread.Outline, centre: CGVector)] = []
    }

    /// The flowers the last layout laid that hold (#2829), read as they were
    /// laid, so whoever is selected (the owner 2026-12-12: a change of
    /// selection lays no flower again and drops no petal): `anchors` in
    /// their priority order, each whose flower still holds
    /// (`PlacementSpread.holds`), whose anchor is on the screen within
    /// `frozenScales` of the scale it was laid at, that keeps two petals,
    /// and whose petals, at the sizes and spots they were laid, clear the
    /// flowers before it and their dots. Any other is laid again: the zoom
    /// brought two together, a pan took a dot away. A face grown since
    /// (the focus, a top) never counts here.
    func holding(
        _ spread: PlacementSpread, anchors: [String], placedAt: [String: SpreadPlace], projection: PlacementProjection
    ) -> Held {
        var room = grid
        var held = Held()
        var taken: Set<String> = []
        for face in anchors where !taken.contains(face) {
            guard let flower = spread.memory.flowers[face], spread.holds(flower), let anchor = placedAt[face],
                  let local = Self.localScale(
                      at: candidates[anchor.slot].anchor, point: anchor.point, projection: projection
                  ),
                  PlacementSpread.frozenScales.contains(local / flower.scale) else { continue }
            let petals = flower.petals.filter { $0 == face || (placedAt[$0] != nil && !taken.contains($0)) }
            guard petals.count >= 2, petals.first == face else { continue }
            let footprints = petals.compactMap { id -> (outline: PlacementSpread.Outline, centre: CGVector)? in
                guard let at = placedAt[id], let spot = flower.spots[id], let outline = flower.outlines[id] else {
                    return nil
                }
                let stand = PlacementSpread.bloomed(
                    own: at.point, spot: CGPoint(x: anchor.point.x + spot.dx, y: anchor.point.y + spot.dy),
                    bloom: spread.bloom
                )
                return (outline, CGVector(dx: stand.x, dy: stand.y))
            }
            guard footprints.count == petals.count,
                  footprints.allSatisfy({ Self.isFree($0.outline, at: $0.centre, in: room) }) else { continue }
            for footprint in footprints { Self.file(footprint.outline, at: footprint.centre, in: &room) }
            room.insert(x: anchor.point.x, y: anchor.point.y, radius: PlacementSpread.dotDiameter / 2 * anchor.scale)
            taken.formUnion(petals)
            held.flowers.append(Holding(face: face, flower: flower, petals: petals))
            held.laid += footprints
        }
        return held
    }

    /// The held flower `focus` joins (#2863): when it is a petal of none,
    /// cannot stand on its own point at a petal's size for their petals as
    /// laid, and stands inside one of them (`PlacementSpread.encloses`:
    /// another post of that place, by its dot). Nil: the pass places it, as
    /// any top. No flower is laid again for it.
    func host(of focus: String, in held: Held, placedAt: [String: SpreadPlace]) -> String? {
        guard let own = placedAt[focus], !held.flowers.contains(where: { $0.petals.contains(focus) }) else {
            return nil
        }
        let outline = petalOutline(slot: own.slot, focused: false)
        let point = CGVector(dx: own.point.x, dy: own.point.y)
        guard held.laid.contains(where: {
            PlacementSpread.gap(outline, at: point, $0.outline, at: $0.centre) < PlacementSpread.touch
        }) else { return nil }
        return held.flowers.first { one in
            placedAt[one.face].map { PlacementSpread.encloses(one.flower, dot: $0.point, point: own.point) } ?? false
        }?.face
    }

    /// A held flower placed as it was laid, before every marker that is in
    /// none (the owner 2026-12-11: steps must be predictable, no petal comes
    /// or goes): each petal on its spot round the dot, at the bloom the zoom
    /// allows now, through a little zoom at its size on the screen. Nothing
    /// is laid again and no petal drops for a change of selection
    /// (`settle`): the selected face grows in place and pushes the others
    /// straight out, even where that crowds the room. `focus` joins it when
    /// `guest` (`host(of:in:placedAt:)`), on the nearest free spot among its
    /// petals as laid (`PlacementSpread.added`), off the other flowers
    /// (`laid`) and the chrome where it can.
    mutating func placeHeld(
        _ spread: PlacementSpread, _ holding: Holding, focus: String?, guest: Bool, placedAt: [String: SpreadPlace],
        laid: [(outline: PlacementSpread.Outline, centre: CGVector)]
    ) -> Frozen {
        let face = holding.face, flower = holding.flower
        var frozen = Frozen(faces: [face])
        guard let anchor = placedAt[face] else { return frozen }
        scale = anchor.scale
        let faceTier = topTiers[anchor.slot] ?? ceiling(of: anchor.slot)
        let focused = focus.flatMap { $0 != face && (guest || holding.petals.contains($0)) ? $0 : nil }
        var spot: CGVector?
        if guest, let focused, let slot = placedAt[focused]?.slot {
            let outline = petalOutline(slot: slot, focused: false)
            let freeArea = spread.freeArea
            let others = holding.petals.compactMap { id -> (outline: PlacementSpread.Outline, spot: CGVector)? in
                guard let size = flower.outlines[id], let there = flower.spots[id] else { return nil }
                return (size, there)
            }
            spot = PlacementSpread.added(
                outline, to: others, heading: PlacementSpread.heading(of: flower.spots[face]), rules: packing(spread)
            ) { offset in
                let centre = CGVector(dx: anchor.point.x + offset.dx, dy: anchor.point.y + offset.dy)
                return Self.onFreeMap(outline, at: offset, freeArea: freeArea, dot: anchor.point)
                    && laid.allSatisfy { PlacementSpread.gap(outline, at: centre, $0.outline, at: $0.centre) >= 0 }
            }
        }
        let placed = settle(
            flower, petals: holding.petals, Settling(face: face, anchor: anchor, tier: faceTier, replacingFace: false),
            focus: focused, guest: spot, spread: spread, placedAt: placedAt
        )
        frozen.slots.insert(anchor.slot)
        for id in placed {
            if let slot = placedAt[id]?.slot { frozen.slots.insert(slot) }
            frozen.members.insert(id)
            frozen.spreadOf[id] = face
        }
        return frozen
    }

    /// A flower's anchor as `settle` files it: where it stands (its point
    /// is the dot), at what tier, and whether its entry is the pass's, moved
    /// into the flower, or a new one.
    private struct Settling {
        let face: String
        let anchor: SpreadPlace
        let tier: PlacementTier
        let replacingFace: Bool
    }

    /// `flower` as laid round its dot, at the sizes its petals are drawn now
    /// (#2829, #2863), filed (`lay`): a petal drawn smaller than laid (an
    /// anchor that left the three, a petal laid as the focus) slides in
    /// along its ray as near as the others let it (`shrunk`); one drawn
    /// larger (the focus, an anchor become a top) grows in place and pushes
    /// the others straight out, nearest the dot first, just enough
    /// (`grown`). Both read the flower as laid, so a face the selection
    /// leaves takes its laid spot back, and so do the petals it pushed.
    /// `focus` at its top size; when it is none of `petals`, it joins them
    /// at `guest` (nil: it does not join). Remembered as laid. Returns the
    /// hidden posts placed.
    private mutating func settle(
        _ flower: PlacementSpread.Flower, petals: [String], _ settling: Settling, focus: String?, guest: CGVector?,
        spread: PlacementSpread, placedAt: [String: SpreadPlace]
    ) -> [String] {
        let face = settling.face
        var all = petals
        var laidSpots = flower.spots
        var laidOutlines = flower.outlines
        if let focus, let guest, !all.contains(focus), let slot = placedAt[focus]?.slot {
            all.append(focus)
            laidSpots[focus] = guest
            laidOutlines[focus] = petalOutline(slot: slot, focused: false)
        }
        let focused = focus.flatMap { $0 != face && all.contains($0) ? $0 : nil }
        // Each petal at the size it is DRAWN now: the anchor at its tier, the
        // focus at its top size, one laid as the focus back at a petal's.
        var now = laidOutlines
        now[face] = outline(slot: settling.anchor.slot, tier: settling.tier)
        for id in all where id != face {
            guard let slot = placedAt[id]?.slot else { continue }
            let drawn = petalOutline(slot: slot, focused: id == focused)
            if id == focused || now[id].map({ $0.exceeds(drawn) }) ?? true { now[id] = drawn }
        }
        let rules = packing(spread)
        var held = flower
        held.petals = all
        held.spots = PlacementSpread.grown(
            PlacementSpread.shrunk(laidSpots, petals: all, now: now, laid: laidOutlines, rules: rules),
            petals: all, now: now, laid: laidOutlines, gap: rules.gap, clearance: rules.clearance, dot: rules.dot
        )
        held.outlines = now
        let placed = lay(
            held, face: face, focus: focused, dot: settling.anchor.point, bloom: spread.bloom, placedAt: placedAt,
            faceTier: settling.tier, replacingFace: settling.replacingFace
        )
        // Remembered as it was laid: not as it grew, nor with a guest.
        spreadMemory.flowers[face] = flower
        return placed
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

    /// A face's hidden posts in the order they spread: the priority's (a
    /// slot is its rank), whoever is selected — not the group's, which
    /// follows the placement order and so puts the top three first (#2829:
    /// a flower laid again with a petal focused packs the same flower);
    /// between two of equal priority, the nearer the face first.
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
            // A post off the screen last: it never spreads.
            guard let left = placedAt[lhs.element]?.slot, let right = placedAt[rhs.element]?.slot else {
                let onLeft = placedAt[lhs.element] != nil, onRight = placedAt[rhs.element] != nil
                return onLeft != onRight ? onLeft : lhs.offset < rhs.offset
            }
            if candidates[left].priority == candidates[right].priority {
                let near = distance(lhs.element), far = distance(rhs.element)
                if near != far { return near < far }
            }
            return left != right ? left < right : lhs.offset < rhs.offset
        }.map(\.element)
    }
}
