import CoreGraphics
import CoreLocation
import Foundation

// The spread (#2822, #2863): a place's hidden posts round its true point as
// a flower (`PlacementSpread`), laid after every other marker so it never
// moves one; and a flower held as it was laid (#2829), whose room is taken
// before them and which settles after them. No face ever overlaps another
// (the owner's device 2026-12-13): every petal is filed where it is drawn.
// On the globe no petal stands past its disc (#2863, `PlacementProjection.Disc`):
// packed, held or grown, a petal is free only inside it, as #2822's
// honeycomb dropped a cell past the horizon.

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
        guard spread.isOpen, spread.maxPetals > 1, !groups.isEmpty else { return [:] }
        var placedAt: [String: SpreadPlace] = [:]
        for index in slots.indices {
            placedAt[candidates[slots[index]].id] = (slots[index], points[index], scales[index])
        }
        let anchors = entries.filter(\.tier.isFace)
        let neighbours = Self.spreadNeighbours(groups: groups, faces: anchors, placedAt: placedAt)
        var spreadOf: [String: String] = [:]
        for face in anchors {
            // A place's face never leaves its centre for a flower (#3103).
            guard let members = groups[face.id], let anchor = placedAt[face.id],
                  !standsForAPlace(anchor.slot) else { continue }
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
            .filter { id in
                guard let at = placedAt[id], !standsForAPlace(at.slot) else { return false }
                // The dot's own place only: another city's post would stand
                // under the wrong name.
                return Double(hypot(at.point.x - anchor.point.x, at.point.y - anchor.point.y))
                    <= spread.placeReach
            }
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

    /// A flower's petals filed, each on its spot round the dot at its
    /// outline in `flower` — the anchor at its tier and the focus at its top
    /// size, at `diameters` where the room held them smaller (`settle`); the
    /// face's entry moved there, the dot kept clear. Remembered as laid.
    /// Returns the hidden posts placed.
    private mutating func lay(
        _ flower: PlacementSpread.Flower, face: String, focus: String?, dot: CGPoint, diameters: [String: Double],
        placedAt: [String: SpreadPlace], faceTier: PlacementTier, replacingFace: Bool
    ) -> [String] {
        var placed: [String] = []
        for id in flower.petals {
            guard let at = placedAt[id], let offset = flower.spots[id], let outline = flower.outlines[id] else {
                continue
            }
            let stand = CGPoint(x: dot.x + offset.dx, y: dot.y + offset.dy)
            let moved = CGVector(dx: stand.x - at.point.x, dy: stand.y - at.point.y)
            scale = at.scale
            if id == face {
                fileFace(
                    slot: at.slot, tier: faceTier, offset: moved, outline: outline, diameter: diameters[id],
                    at: stand, replacing: replacingFace
                )
            } else if id == focus {
                fileFace(
                    slot: at.slot, tier: .topFirst, offset: moved, outline: outline, diameter: diameters[id],
                    at: stand, replacing: false
                )
                placed.append(id)
            } else {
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

    /// A petal's outline at its default size (the large face's): its shape's
    /// corner for a media post; the focus at its top size.
    private func petalOutline(slot: Int, focused: Bool) -> PlacementSpread.Outline {
        if focused { return outline(slot: slot, tier: .topFirst) }
        let radius = config.largeDiameter * scale / 2
        let shape = candidates[slot].shape
        return PlacementSpread.Outline(
            halfWidth: radius, halfHeight: radius,
            corner: shape.isCircle ? radius : sizedCorner(shape, shortHalf: radius),
            skirt: badgeSkirt(slot: slot, tier: PlacementSpread.petalTier, radius: radius, halfHeight: radius)
        )
    }

    /// `slot`'s round badge at `tier`, drawn at `radius` (its square's half
    /// side) and `halfHeight` (#3046, `PlacementShape.markDiameter`): what
    /// its footprint counts below it. Nil: none.
    private func badgeSkirt(
        slot: Int, tier: PlacementTier, radius: Double, halfHeight: Double
    ) -> PlacementCollisionGrid.Skirt? {
        let unscaled = scale > 0 ? radius / scale : radius
        let diameter = candidates[slot].shape.at(tier).markDiameter(at: tier, faceDiameter: 2 * unscaled) * scale
        guard diameter > 0 else { return nil }
        return PlacementCollisionGrid.Skirt(
            dy: MapFaceMark.centreOffset(halfHeight: halfHeight, diameter: diameter), radius: diameter / 2
        )
    }

    /// `slot`'s outline at `tier`.
    private func outline(slot: Int, tier: PlacementTier) -> PlacementSpread.Outline {
        outline(slot: slot, tier: tier, radius: scaledRadius(slot: slot, tier: tier))
    }

    /// `slot`'s outline at `tier`, drawn at `radius` (its square's area's
    /// half side) rather than the tier's: the shape the faces' layer gives
    /// it there, a top media's 4:5 included.
    private func outline(slot: Int, tier: PlacementTier, radius: Double) -> PlacementSpread.Outline {
        let shape = candidates[slot].shape.at(tier)
        let half = shape.aspect != 1 && tier.isTop
            ? PlacementShape.halves(radius: radius, aspect: shape.aspect) : (width: radius, height: radius)
        let short = min(half.width, half.height)
        return PlacementSpread.Outline(
            halfWidth: half.width, halfHeight: half.height,
            corner: !shape.isCircle && tier.isFace ? sizedCorner(shape, shortHalf: short) : short,
            skirt: badgeSkirt(slot: slot, tier: tier, radius: radius, halfHeight: half.height)
        )
    }

    /// `shape`'s corner, in points, `shortHalf` from its centre to its short
    /// side at the layout's scale: at its drawn size (#2949).
    private func sizedCorner(_ shape: PlacementShape, shortHalf: Double) -> Double {
        guard scale > 0 else { return shortHalf * shape.corner }
        return config.cornerRule.cornerPoints(shape.corner, shortHalf: shortHalf / scale) * scale
    }

    /// Files a petal at `spot`: the petals' tier, at its outline's size
    /// (`PlacementEntry.diameter`, back at scale 1).
    private mutating func commitPetal(slot: Int, at spot: CGPoint, anchor: CGPoint, outline: PlacementSpread.Outline) {
        let radius = outline.halfWidth
        footprints[slot] = grid.insert(
            x: spot.x, y: spot.y, radius: radius,
            corner: outline.corner < radius - 1e-9 ? outline.corner : nil, halves: nil, skirt: outline.skirt
        )
        entries.append(PlacementEntry(
            id: candidates[slot].id, tier: PlacementSpread.petalTier,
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
    /// the most refused) and stands inside the globe's disc: a circle, a
    /// rounded square or a rectangle.
    private func isFree(_ outline: PlacementSpread.Outline, at spot: CGPoint) -> Bool {
        let centre = CGVector(dx: spot.x, dy: spot.y)
        return onGlobe(outline, at: centre) && Self.isFree(outline, at: centre, in: grid)
    }

    /// Whether `outline` at `centre` stands wholly inside the globe's disc
    /// (#2863) — true on the flat map — and clear of the chrome (#2921).
    private func onGlobe(_ outline: PlacementSpread.Outline, at centre: CGVector) -> Bool {
        let point = CGPoint(x: centre.dx, y: centre.dy)
        return (disc?.contains(outline, at: point) ?? true)
            && PlacementProjection.clears(keepOut, outline, at: point, skirt: outline.skirt)
    }

    /// Whether `outline` at `centre` clears every marker in `grid` (a touch
    /// is the most refused).
    private static func isFree(
        _ outline: PlacementSpread.Outline, at centre: CGVector, in grid: PlacementCollisionGrid
    ) -> Bool {
        let shape = footprintShape(outline)
        return grid.isFree(
            x: centre.dx, y: centre.dy, radius: shape.radius, corner: shape.corner, halves: shape.halves,
            clearance: PlacementSpread.touch, skirt: outline.skirt
        )
    }

    /// Files `outline` at `centre` in `grid`. Returns its index, for
    /// `retire`.
    @discardableResult
    private static func file(
        _ outline: PlacementSpread.Outline, at centre: CGVector, in grid: inout PlacementCollisionGrid
    ) -> Int {
        let shape = footprintShape(outline)
        return grid.insert(
            x: centre.dx, y: centre.dy, radius: shape.radius, corner: shape.corner, halves: shape.halves,
            skirt: outline.skirt
        )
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

    /// A face filed where it stands in a flower: at `tier`, at `outline` in
    /// the grid, at `diameter` when the room held it smaller than its tier
    /// (`settle`). `replacing`: the pass's entry for it moves there, in its
    /// place in the entries, so it keeps its draw order.
    private mutating func fileFace(
        slot: Int, tier: PlacementTier, offset: CGVector, outline: PlacementSpread.Outline, diameter: Double?,
        at stand: CGPoint, replacing: Bool
    ) {
        let entry = PlacementEntry(id: candidates[slot].id, tier: tier, offset: offset, diameter: diameter)
        if replacing, let index = entries.firstIndex(where: { $0.id == entry.id }) {
            entries[index] = entry
        } else {
            entries.append(entry)
            faces += 1
        }
        footprints[slot] = Self.file(outline, at: CGVector(dx: stand.x, dy: stand.y), in: &grid)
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
    /// outline on its spot, from the screen's origin).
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
                guard let spot = flower.spots[id], let outline = flower.outlines[id] else { return nil }
                return (outline, CGVector(dx: anchor.point.x + spot.dx, dy: anchor.point.y + spot.dy))
            }
            // Laid again when the globe turned a petal past its limb.
            guard footprints.count == petals.count, footprints.allSatisfy({
                Self.isFree($0.outline, at: $0.centre, in: room) && onGlobe($0.outline, at: $0.centre)
            }) else { continue }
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

    /// The held flowers' room, taken before every other marker (`reserve`),
    /// and what they settle with once the others stand (`settleHeld`).
    struct Reserved {
        let spread: PlacementSpread
        let held: Held
        /// The selected post, and the held flower it joins as a guest.
        let focus: String?
        let host: String?
        let placedAt: [String: SpreadPlace]
        /// Each held flower's footprints in the grid, its dot's last, by its
        /// anchor.
        var footprints: [String: [Int]] = [:]
        /// The slots the held flowers take, the guest's included: the pass
        /// leaves them out.
        var slots: Set<Int> = []
        /// Where their entries go: before every other marker's, so they
        /// keep their draw order.
        var entryIndex = 0
    }

    /// Takes each held flower's room in the grid, as it was laid (the owner
    /// 2026-12-13: a held flower's petals are faces the others keep off):
    /// every petal's laid outline on its spot, and its dot. Nothing is
    /// filed as an entry yet: the flowers settle once the other markers
    /// stand (`settleHeld`), so the selected face grows only into the room
    /// they leave.
    mutating func reserve(
        _ spread: PlacementSpread, _ held: Held, focus: String?, host: String?, placedAt: [String: SpreadPlace]
    ) -> Reserved {
        var reserved = Reserved(
            spread: spread, held: held, focus: focus, host: host, placedAt: placedAt, entryIndex: entries.count
        )
        for holding in held.flowers {
            guard let anchor = placedAt[holding.face] else { continue }
            var filed: [Int] = []
            for id in holding.petals {
                guard let at = placedAt[id], let spot = holding.flower.spots[id],
                      let outline = holding.flower.outlines[id] else { continue }
                let centre = CGVector(dx: anchor.point.x + spot.dx, dy: anchor.point.y + spot.dy)
                filed.append(Self.file(outline, at: centre, in: &grid))
                reserved.slots.insert(at.slot)
            }
            filed.append(grid.insert(
                x: anchor.point.x, y: anchor.point.y, radius: PlacementSpread.dotDiameter / 2 * anchor.scale
            ))
            reserved.footprints[holding.face] = filed
            // Its petals count in the faces' cap from now.
            faces += holding.petals.count
        }
        if host != nil, let slot = focus.flatMap({ placedAt[$0]?.slot }) { reserved.slots.insert(slot) }
        return reserved
    }

    /// The held flowers settled, once every other marker stands: each gives
    /// its room back and is laid again as it was (`placeHeld`), its
    /// selected face grown into the room the others leave; their entries go
    /// back before the others'.
    mutating func settleHeld(_ reserved: Reserved) -> Frozen {
        let start = entries.count
        var all = Frozen()
        for holding in reserved.held.flowers {
            for footprint in reserved.footprints[holding.face] ?? [] { grid.retire(footprint) }
            faces -= holding.petals.count
            let one = placeHeld(
                reserved.spread, holding, focus: reserved.focus, guest: holding.face == reserved.host,
                placedAt: reserved.placedAt
            )
            all.faces.formUnion(one.faces)
            all.slots.formUnion(one.slots)
            all.members.formUnion(one.members)
            all.spreadOf.merge(one.spreadOf) { own, _ in own }
        }
        let settled = entries[start...]
        entries.removeSubrange(start...)
        entries.insert(contentsOf: settled, at: min(reserved.entryIndex, entries.count))
        return all
    }

    /// A held flower placed as it was laid (the owner 2026-12-11: steps must
    /// be predictable, no petal comes or goes): each petal on its spot round
    /// the dot, through a little zoom at its size on the screen. Nothing is
    /// laid again and no petal drops for a change of selection (`settle`):
    /// the selected face keeps its laid size, and the lens grows it once
    /// every marker stands (`PlacementLens`). `focus` joins it when `guest`
    /// (`host(of:in:placedAt:)`), on the nearest free spot among its petals
    /// as laid (`PlacementSpread.added`), on the free map, off every other
    /// face; none free, it does not join, and the pass places it as any top.
    private mutating func placeHeld(
        _ spread: PlacementSpread, _ holding: Holding, focus: String?, guest: Bool, placedAt: [String: SpreadPlace]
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
                Self.onFreeMap(outline, at: offset, freeArea: freeArea, dot: anchor.point)
                    && isFree(outline, at: CGPoint(x: anchor.point.x + offset.dx, y: anchor.point.y + offset.dy))
            }
        }
        let placed = settle(
            flower, petals: holding.petals, Settling(face: face, anchor: anchor, tier: faceTier, replacingFace: false),
            focus: spot == nil && guest ? nil : focused, guest: spot, spread: spread, placedAt: placedAt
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

    /// A petal drawn larger than it was laid (the focus at its top size, an
    /// anchor become a top): its slot, its tier, and the radii it grows
    /// between — the largest its tier's shape takes inside its laid outline,
    /// and its tier's.
    private struct Growing {
        let id: String
        let slot: Int
        let tier: PlacementTier
        let from: Double
        let to: Double

        func radius(_ share: Double) -> Double { from + (to - from) * share }
    }

    /// `flower` as laid round its dot, at the sizes its petals are drawn now
    /// (#2829, #2863), filed (`lay`): a petal drawn smaller than laid (an
    /// anchor that left the three, a petal laid as the focus) slides in
    /// along its ray as near as the others and the room let it (`shrunk`);
    /// one drawn larger (an anchor become the second or third of the three)
    /// grows in place and pushes the others straight out, nearest the dot
    /// first, just enough (`grown`) — as large as the room lets it
    /// (`roomy`). Both read the flower as laid, so a face the selection
    /// leaves takes its laid spot back, and so do the petals it pushed. The
    /// focus (`focus`, or the anchor as the first of the three) keeps its
    /// laid size: the lens grows it, once every marker stands
    /// (`PlacementLens`). When `focus` is none of `petals`, it joins them at
    /// `guest` (nil: it does not join). Remembered as laid. Returns the
    /// hidden posts placed.
    private mutating func settle(
        _ flower: PlacementSpread.Flower, petals: [String], _ settling: Settling, focus: String?, guest: CGVector?,
        spread: PlacementSpread, placedAt: [String: SpreadPlace]
    ) -> [String] {
        let face = settling.face
        var laid = flower
        laid.petals = petals
        if let focus, let guest, !petals.contains(focus), let slot = placedAt[focus]?.slot {
            laid.petals.append(focus)
            laid.spots[focus] = guest
            laid.outlines[focus] = petalOutline(slot: slot, focused: false)
        }
        let focused = focus.flatMap { $0 != face && laid.petals.contains($0) ? $0 : nil }
        // Each petal at the size it is DRAWN now: a petal's, one laid as the
        // focus back at it; the anchor at its tier and the focus at its top
        // size, growing as far as the room lets them.
        var now = laid.outlines
        for id in laid.petals where id != face && id != focused {
            guard let slot = placedAt[id]?.slot else { continue }
            let drawn = petalOutline(slot: slot, focused: false)
            if now[id].map({ $0.exceeds(drawn) }) ?? true { now[id] = drawn }
        }
        var growing: [Growing] = []
        // The focus — the selected petal, or the anchor as the first of the
        // three — keeps its laid size here: the lens grows it to its full
        // size once every marker stands (`PlacementLens`, the owner's device
        // 2026-12-13), so the pass lays the same with it as without.
        var kept: [String: Double] = [:]
        for (id, tier) in [(face, settling.tier)] + (focused.map { [($0, PlacementTier.topFirst)] } ?? []) {
            guard let slot = placedAt[id]?.slot else { continue }
            let full = outline(slot: slot, tier: tier)
            if tier == .topFirst, let was = laid.outlines[id], full.exceeds(was) {
                now[id] = was
                kept[id] = 2 * (was.halfWidth * was.halfHeight).squareRoot() / max(scale, 1e-6)
                continue
            }
            guard let was = laid.outlines[id], full.exceeds(was) else {
                now[id] = full
                continue
            }
            let to = scaledRadius(slot: slot, tier: tier)
            let unit = outline(slot: slot, tier: tier, radius: 1)
            let from = min(was.halfWidth / unit.halfWidth, was.halfHeight / unit.halfHeight, to)
            growing.append(Growing(id: id, slot: slot, tier: tier, from: from, to: to))
        }
        let room = roomy(laid, now: now, growing: growing, dot: settling.anchor.point, rules: packing(spread))
        var diameters = kept
        if room.share < 1 {
            for one in growing { diameters[one.id] = 2 * one.radius(room.share) / max(scale, 1e-6) }
        }
        var held = laid
        held.spots = room.spots
        held.outlines = room.outlines
        let placed = lay(
            held, face: face, focus: focused, dot: settling.anchor.point, diameters: diameters, placedAt: placedAt,
            faceTier: settling.tier, replacingFace: settling.replacingFace
        )
        // Remembered as it was laid: not as it grew, nor with a guest.
        spreadMemory.flowers[face] = flower
        return placed
    }

    /// `laid`'s petals at `now`, `growing` grown by the largest share of
    /// their growth the room takes (the owner's device 2026-12-13: never
    /// over another face, nor pushing a petal over one): every petal free
    /// in the grid where it stands, and 6 pt from each other. Whole when it
    /// fits; else the largest share that does, by bisection; at none, each
    /// inside its laid outline, which the room held. Only the flower's own
    /// petals move.
    private func roomy(
        _ laid: PlacementSpread.Flower, now: [String: PlacementSpread.Outline], growing: [Growing], dot: CGPoint,
        rules: PlacementSpread.Packing
    ) -> (share: Double, spots: [String: CGVector], outlines: [String: PlacementSpread.Outline]) {
        func standing(_ share: Double) -> (spots: [String: CGVector], outlines: [String: PlacementSpread.Outline]) {
            var outlines = now
            for one in growing {
                outlines[one.id] = outline(slot: one.slot, tier: one.tier, radius: one.radius(share))
            }
            let inside = PlacementSpread.shrunk(
                laid.spots, petals: laid.petals, now: outlines, laid: laid.outlines, rules: rules
            ) { id, spot in
                outlines[id].map { isFree($0, at: CGPoint(x: dot.x + spot.dx, y: dot.y + spot.dy)) } ?? false
            }
            let spots = PlacementSpread.grown(
                inside, petals: laid.petals, now: outlines, laid: laid.outlines, gap: rules.gap,
                clearance: rules.clearance, dot: rules.dot
            )
            return (spots, outlines)
        }
        func fits(_ standing: (spots: [String: CGVector], outlines: [String: PlacementSpread.Outline])) -> Bool {
            let footprints = laid.petals.compactMap { id -> (outline: PlacementSpread.Outline, spot: CGVector)? in
                guard let spot = standing.spots[id], let outline = standing.outlines[id] else { return nil }
                return (outline, spot)
            }
            let least = rules.gap - 1e-6
            return footprints.enumerated().allSatisfy { index, one in
                isFree(one.outline, at: CGPoint(x: dot.x + one.spot.dx, y: dot.y + one.spot.dy))
                    && footprints.dropFirst(index + 1).allSatisfy { other in
                        PlacementSpread.gap(one.outline, at: one.spot, other.outline, at: other.spot) >= least
                    }
            }
        }
        let whole = standing(1)
        guard !growing.isEmpty, !fits(whole) else { return (1, whole.spots, whole.outlines) }
        var low = 0.0, high = 1.0
        var best = (share: 0.0, standing: standing(0))
        for _ in 0..<12 {
            let middle = (low + high) / 2
            let trial = standing(middle)
            if fits(trial) {
                low = middle
                best = (middle, trial)
            } else {
                high = middle
            }
        }
        return (best.share, best.standing.spots, best.standing.outlines)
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
