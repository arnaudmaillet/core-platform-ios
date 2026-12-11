import CoreGraphics
import CoreLocation
import Foundation

/// One pass's working state: the collision grid, the caps, the last layout
/// by slot, and the entries placed so far (`PlacementEngine.layout`).
///
/// A candidate the last pass placed:
/// 1. tries to grow in place, with `promotionMargin` to spare;
/// 2. keeps its slot and tier while nothing overlaps it (a touch is fine);
/// 3. otherwise is nudged off the marker it now overlaps, by just the overlap;
/// 4. otherwise shrinks a tier where it stands and tries 2–3 again, down to
///    the dot — a face that loses its place drops a tier, then becomes a dot,
///    as in the reference video, instead of jumping to another slot;
/// 5. only when not even a dot fits there does it search its tier's slots,
///    nearest its old one first, then the tiers below.
///
/// A candidate the last pass hid (it stood in that pass's region) needs the
/// promotion margin to come back, so it does not blink on every step. A new
/// candidate searches from its ceiling: true point, spiral, tier down, hide.
///
/// The top three (#2637): placed first, by rank, each at its rank's top tier
/// — in its last slot, nudged off a bigger one, else on its spiral — and as
/// a large face when its tier cannot fit. Their discs are circles in the
/// grid like any face's, so every later marker keeps clear of them: no
/// centre is covered.
///
/// The shapes (#2648): a candidate whose face is a rounded square (a media
/// face, `PlacementCandidate.shape`) is one in the grid at every face tier,
/// its side the tier's diameter, and a circle as a dot. A kept square is
/// nudged out along the same line as a circle, by just its overlap. The
/// reach, the spiral and the margins stay the tier's radius's. Without
/// shapes every footprint is a circle and the arithmetic is #2627's, to the
/// bit.
///
/// A tilted camera (#2668): each candidate comes with its scale where it
/// lands (`PlacementProjection.Placed`), and its footprint, its reach, its
/// spiral and its margins are its tier's times that scale — markers packed in
/// the distance are smaller and pack as such, in screen space, with no
/// overlap. At scale 1 every value is the flat one, to the bit.
///
/// The top three at their media's shape (#2785): a top face whose shape
/// carries an aspect is a rounded rectangle in the grid at its top tier, at
/// its square's area — a portrait face clears its neighbours above and
/// below. At any other tier it is its square.
struct PlacementPass {
    private let config: PlacementConfig
    private let candidates: [PlacementCandidate]
    /// The top three's tiers, by slot.
    private let topTiers: [Int: PlacementTier]
    /// Each tier's spiral offsets, by `rawValue`: computed once per pass.
    private let spirals: [[CGVector]]
    private var grid: PlacementCollisionGrid
    /// The last layout's tier per slot: -1 not placed, -2 hidden (it stood in
    /// the last region and was not placed).
    private var previousTier: [Int8]
    private var previousOffset: [CGVector]
    private(set) var entries: [PlacementEntry] = []
    /// What the spread laid out (#2822): the next pass's memory.
    private(set) var spreadMemory = PlacementSpread.Memory.empty
    /// The exact circle tests this pass made (`PlacementEngine.measured`).
    var circleTests: Int { grid.circleTests }
    private var faces = 0
    private var dots = 0
    /// The candidate being placed: its size where it lands, over its size
    /// flat (#2668). 1 on a flat camera.
    private var scale = 1.0

    // Below every tier's raw value (the top tiers' are negative).
    private static let notPlaced: Int8 = .min
    private static let hidden: Int8 = .min + 1

    init(snapshot: PlacementSnapshot, points: [CGPoint]) {
        let settings = snapshot.config
        config = settings
        candidates = snapshot.index.candidates
        var tops: [Int: PlacementTier] = [:]
        // The face a focused satellite stood round keeps no top size (#2822);
        // the others keep their ranks.
        let demoted = snapshot.spread?.demoted(topIDs: snapshot.topIDs)
        for (rank, id) in snapshot.topIDs.enumerated() where id != demoted {
            guard let tier = PlacementTopThree.tier(rank: rank), let slot = snapshot.index.slot(of: id),
                  tops[slot] == nil else { continue }
            tops[slot] = tier
        }
        topTiers = tops
        // By `ordinal`: `allCases` order.
        spirals = PlacementTier.allCases.map { tier in
            PlacementSpiral.offsets(
                radius: settings.radius(of: tier), count: settings.displacedSlots,
                maxDisplacement: settings.maxDisplacement
            ).map { CGVector(dx: $0.dx, dy: $0.dy) }
        }
        let widest = tops.isEmpty ? settings.largestRadius : settings.largestTopRadius
        let pad = widest * (1 + max(settings.maxDisplacement, 0)) + settings.spacing + 1
        let xs = points.map(\.x)
        let ys = points.map(\.y)
        grid = PlacementCollisionGrid(
            minX: (xs.min() ?? 0) - pad, minY: (ys.min() ?? 0) - pad,
            maxX: (xs.max() ?? 0) + pad, maxY: (ys.max() ?? 0) + pad,
            cell: settings.collisionCell
        )
        let last = Self.previous(snapshot)
        previousTier = last.tiers
        previousOffset = last.offsets
        entries.reserveCapacity(min(points.count, settings.maxFaces + settings.maxDots))
    }

    /// The last layout, by slot.
    private static func previous(_ snapshot: PlacementSnapshot) -> (tiers: [Int8], offsets: [CGVector]) {
        let candidates = snapshot.index.candidates
        var tiers = [Int8](repeating: notPlaced, count: candidates.count)
        var offsets = [CGVector](repeating: .zero, count: candidates.count)
        guard let previous = snapshot.previous else { return (tiers, offsets) }
        for slot in snapshot.index.slots(in: previous.region) { tiers[slot] = hidden }
        for entry in previous.entries {
            guard let slot = snapshot.index.slot(of: entry.id) else { continue }
            tiers[slot] = Int8(entry.tier.rawValue)
            offsets[slot] = entry.offset
        }
        return (tiers, offsets)
    }

    mutating func place(slot: Int, at anchor: CGPoint, scale: Double = 1) {
        self.scale = scale
        if let boosted = topTiers[slot], placeTop(slot: slot, at: anchor, tier: boosted) { return }
        let privileged = isFirst(slot)
        let top = ceiling(of: slot)
        let last = previousTier[slot]
        if let kept = PlacementTier(rawValue: Int(last)),
           placeKept(slot: slot, at: anchor, tier: max(kept, top)) {
            return
        }
        let start = PlacementTier(rawValue: Int(last)).map { max($0, top) } ?? top
        // A marker the last pass hid comes back only with room to spare at
        // its full size, so dots do not blink in every gap a step opens.
        let margin = config.promotionMargin * scaledRadius(slot: slot, tier: top)
        let comeback = last == Self.hidden && !privileged ? margin : 0
        var tier: PlacementTier? = start
        while let current = tier {
            if allows(current, privileged: privileged),
               search(slot: slot, at: anchor, tier: current, clearance: config.spacing + comeback,
                      near: previousOffset[slot]) {
                return
            }
            tier = current.demoted
        }
    }

    /// A top face, at `tier`: its last slot (or its anchor) unless a bigger
    /// disc overlaps it, nudged off it by the overlap, else the tier's
    /// spiral nearest its last slot. False when the tier does not fit: it
    /// is then placed as a large face.
    private mutating func placeTop(slot: Int, at anchor: CGPoint, tier: PlacementTier) -> Bool {
        let near = previousOffset[slot]
        if let kept = keptOrNudged(near, slot: slot, at: anchor, tier: tier) {
            commit(slot: slot, tier: tier, offset: kept, anchor: anchor)
            return true
        }
        return search(slot: slot, at: anchor, tier: tier, clearance: config.spacing, near: near)
    }

    /// `tier`'s radius for the candidate being placed: at its scale.
    private func scaledRadius(of tier: PlacementTier) -> Double {
        config.radius(of: tier) * scale
    }

    /// `slot`'s radius at `tier`: a media face among the top three takes the
    /// heard size (#2811, `PlacementConfig.topMediaDiameters`).
    private func scaledRadius(slot: Int, tier: PlacementTier) -> Double {
        config.radius(of: tier, media: !candidates[slot].shape.isCircle) * scale
    }

    /// `tier`'s displaced slots for the candidate being placed, at its scale.
    private func spiral(of tier: PlacementTier) -> [CGVector] {
        let offsets = spirals[tier.ordinal]
        guard scale != 1 else { return offsets }
        return offsets.map { CGVector(dx: $0.dx * scale, dy: $0.dy * scale) }
    }

    /// The top three: placed first, never refused a face by the caps, never
    /// kept back by the comeback margin.
    private func isFirst(_ slot: Int) -> Bool {
        topTiers[slot] != nil
    }

    private func ceiling(of slot: Int) -> PlacementTier {
        isFirst(slot) ? .large : config.ceiling(for: candidates[slot].priority.rank)
    }

    /// Steps 1–3 for a marker the last pass placed at `tier`: grow in place,
    /// else keep or nudge its slot, a tier smaller each time it cannot — a
    /// marker that loses its place shrinks where it stands, down to the dot,
    /// rather than jump elsewhere. False when not even a dot fits there.
    private mutating func placeKept(slot: Int, at anchor: CGPoint, tier: PlacementTier) -> Bool {
        let privileged = isFirst(slot)
        let offset = previousOffset[slot]
        var bigger = ceiling(of: slot)
        while bigger < tier {
            let clearance = config.spacing + config.promotionMargin * scaledRadius(slot: slot, tier: bigger)
            if allows(bigger, privileged: privileged), reaches(offset, tier: bigger),
               fits(slot: slot, anchor, offset, tier: bigger, clearance: clearance) {
                commit(slot: slot, tier: bigger, offset: offset, anchor: anchor)
                return true
            }
            guard let next = bigger.demoted else { break }
            bigger = next
        }
        var current: PlacementTier? = tier
        while let shrunk = current {
            if allows(shrunk, privileged: privileged),
               let kept = keptOrNudged(offset, slot: slot, at: anchor, tier: shrunk) {
                commit(slot: slot, tier: shrunk, offset: kept, anchor: anchor)
                return true
            }
            current = shrunk.demoted
        }
        return false
    }

    /// `offset` when a `tier` marker there overlaps nothing (a touch is
    /// fine); else the offset nudged straight away from the one marker it
    /// overlaps, by the overlap and the spacing, when that is free and within
    /// reach; else nil.
    private func keptOrNudged(
        _ offset: CGVector, slot: Int, at anchor: CGPoint, tier: PlacementTier
    ) -> CGVector? {
        guard reaches(offset, tier: tier) else { return nil }
        let radius = scaledRadius(slot: slot, tier: tier)
        let corner = corner(slot: slot, tier: tier)
        let halves = halves(slot: slot, tier: tier)
        let position = CGPoint(x: anchor.x + offset.dx, y: anchor.y + offset.dy)
        guard let blocker = grid.blocker(
            x: position.x, y: position.y, radius: radius, corner: corner, halves: halves, clearance: 0
        ) else { return offset }
        let awayX = position.x - blocker.x
        let awayY = position.y - blocker.y
        let distance = (awayX * awayX + awayY * awayY).squareRoot()
        guard distance > 0 else { return nil }
        let push: Double
        if corner == nil && blocker.isCircle {
            push = blocker.radius + radius + config.spacing - distance
        } else {
            // A square (#2648), or a rectangle (#2785): out of the two
            // footprints' Minkowski sum, grown by the spacing, along the
            // same line.
            guard let exit = PlacementShape.exitDistance(
                px: awayX, py: awayY, ux: awayX / distance, uy: awayY / distance,
                halfWidth: blocker.halfWidth + (halves?.width ?? radius) + config.spacing,
                halfHeight: blocker.halfHeight + (halves?.height ?? radius) + config.spacing,
                corner: blocker.corner + (corner ?? radius) + config.spacing
            ) else { return nil }
            push = exit
        }
        let nudged = CGVector(dx: offset.dx + awayX / distance * push, dy: offset.dy + awayY / distance * push)
        guard reaches(nudged, tier: tier), fits(slot: slot, anchor, nudged, tier: tier, clearance: 0) else {
            return nil
        }
        return nudged
    }

    /// Tries the true point and the spiral's slots at `tier`, the one nearest
    /// `near` first (the last offset; zero for a new marker, which keeps the
    /// true point first). Commits the first that keeps `clearance`.
    private mutating func search(
        slot: Int, at anchor: CGPoint, tier: PlacementTier, clearance: Double, near: CGVector
    ) -> Bool {
        let radius = scaledRadius(slot: slot, tier: tier)
        // Every slot lies within `reach` of the anchor: a marker covering the
        // anchor that deep blocks them all, so one query rules the tier out.
        let reach = radius * max(config.maxDisplacement, 0) + 0.5
        // A square shrinks by the reach on its side and its corner alike: its
        // distance moves by exactly that (#2648).
        let corner = corner(slot: slot, tier: tier).map { $0 - reach }
        let halves = halves(slot: slot, tier: tier).map { (width: $0.width - reach, height: $0.height - reach) }
        guard grid.isFree(
            x: anchor.x, y: anchor.y, radius: radius - reach, corner: corner, halves: halves, clearance: clearance
        ) else { return false }
        if near == .zero {
            // A new marker: its true point, then the spiral in order.
            if fits(slot: slot, anchor, .zero, tier: tier, clearance: clearance) {
                commit(slot: slot, tier: tier, offset: .zero, anchor: anchor)
                return true
            }
            for offset in spiral(of: tier)
            where fits(slot: slot, anchor, offset, tier: tier, clearance: clearance) {
                commit(slot: slot, tier: tier, offset: offset, anchor: anchor)
                return true
            }
            return false
        }
        func distance(_ offset: CGVector) -> Double {
            (offset.dx - near.dx) * (offset.dx - near.dx) + (offset.dy - near.dy) * (offset.dy - near.dy)
        }
        // Nearest the old offset first; equally near slots keep the spiral's
        // order (the sort compares positions last, so it is stable).
        let slots = ([CGVector.zero] + spiral(of: tier)).enumerated().sorted { lhs, rhs in
            let left = distance(lhs.element)
            let right = distance(rhs.element)
            return left != right ? left < right : lhs.offset < rhs.offset
        }.map(\.element)
        for offset in slots where fits(slot: slot, anchor, offset, tier: tier, clearance: clearance) {
            commit(slot: slot, tier: tier, offset: offset, anchor: anchor)
            return true
        }
        return false
    }

    private func fits(
        slot: Int, _ anchor: CGPoint, _ offset: CGVector, tier: PlacementTier, clearance: Double
    ) -> Bool {
        let centre = CGPoint(x: anchor.x + offset.dx, y: anchor.y + offset.dy)
        return grid.isFree(
            x: centre.x, y: centre.y, radius: scaledRadius(slot: slot, tier: tier),
            corner: corner(slot: slot, tier: tier), halves: halves(slot: slot, tier: tier), clearance: clearance
        )
    }

    /// `slot`'s corner at `tier`, in points, when it is a rounded square
    /// (#2648): a media face at a face tier. Nil: a circle (a dot, or no
    /// shape). A rectangle's (#2785) is measured on its short side.
    private func corner(slot: Int, tier: PlacementTier) -> Double? {
        let shape = candidates[slot].shape
        guard !shape.isCircle, tier.isFace else { return nil }
        let half = halves(slot: slot, tier: tier).map { min($0.width, $0.height) }
            ?? scaledRadius(slot: slot, tier: tier)
        return half * shape.corner
    }

    /// `slot`'s half width and height at `tier`, in points, when it is a
    /// rectangle: one of the top three at its media's shape (#2785), at its
    /// square's area. Nil: its square or circle.
    private func halves(slot: Int, tier: PlacementTier) -> (width: Double, height: Double)? {
        let shape = candidates[slot].shape
        guard shape.aspect != 1, tier.isTop else { return nil }
        return PlacementShape.halves(radius: scaledRadius(slot: slot, tier: tier), aspect: shape.aspect)
    }

    /// Whether the caps leave room for one more of `tier`. The top three are
    /// never refused a face.
    private func allows(_ tier: PlacementTier, privileged: Bool) -> Bool {
        if tier.isFace { return privileged || faces < config.maxFaces }
        return dots < config.maxDots
    }

    /// Whether `offset` is within `tier`'s displacement (a kept offset from a
    /// bigger tier may not be).
    private func reaches(_ offset: CGVector, tier: PlacementTier) -> Bool {
        let reach = scaledRadius(of: tier) * max(config.maxDisplacement, 0) + 0.5
        return offset.dx * offset.dx + offset.dy * offset.dy <= reach * reach
    }

    // MARK: - The spread (#2822)

    /// Where a considered candidate stands: its slot, its point, its scale.
    typealias SpreadPlace = (slot: Int, point: CGPoint, scale: Double)

    /// Lays each face's hidden posts out around it (`PlacementSpread`), after
    /// every other marker, so it never moves one: for each post spread, the
    /// face it is of. `slots`, `points` and `scales` are the considered
    /// candidates in placement order; `groups`, what each face hides.
    /// `held`: the top three's slots that stood as satellites, left out of
    /// the pass (`PlacementSpread.held`).
    mutating func spread(
        _ spread: PlacementSpread, groups: [String: [String]], slots: [Int], points: [CGPoint], scales: [Double],
        projection: PlacementProjection, held: Set<Int> = []
    ) -> [String: String] {
        guard spread.allowance > 0, spread.maxRings > 0, !groups.isEmpty else { return [:] }
        var placedAt: [String: SpreadPlace] = [:]
        for index in slots.indices {
            placedAt[candidates[slots[index]].id] = (slots[index], points[index], scales[index])
        }
        let faces = entries.filter(\.tier.isFace)
        let neighbours = Self.spreadNeighbours(groups: groups, faces: faces, placedAt: placedAt)
        var spreadOf: [String: String] = [:]
        for face in faces {
            guard let members = groups[face.id], let anchor = placedAt[face.id] else { continue }
            for member in spreadFace(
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

    /// One face's spread: its hidden posts on its honeycomb's cells. With
    /// no memory, in `spreadOrder`, each on the next cell that keeps every
    /// rule. With one, as little moves as can (the owner 2026-12-10):
    ///
    /// 1. The focused satellite (a held top's first) grows where it stood,
    ///    pushed straight out from the face just enough to clear it.
    /// 2. Every satellite keeps its cell when it is free and keeps the rules.
    /// 3. One it covers (or a cell lost) takes the free cell nearest where it
    ///    stood; a newcomer, the next free cell.
    ///
    /// Returns the ones placed.
    private mutating func spreadFace(
        _ face: PlacementEntry, anchor: SpreadPlace, members: [String], spread: PlacementSpread,
        placedAt: [String: SpreadPlace], neighbours: PlacementSpreadNeighbours, projection: PlacementProjection,
        held: Set<Int>
    ) -> [String] {
        scale = anchor.scale
        let anchorRadius = scaledRadius(slot: anchor.slot, tier: face.tier)
        guard spread.allowance * spread.reachFactor * 2 > 1 else { return [] }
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
        let half = halves(slot: anchor.slot, tier: face.tier) ?? (anchorRadius, anchorRadius)
        let outline = PlacementSpread.Outline(
            halfWidth: half.width, halfHeight: half.height,
            corner: corner(slot: anchor.slot, tier: face.tier) ?? min(half.width, half.height)
        )
        // The satellites at a face's default size (the owner 2026-12-10:
        // bigger, fewer): the lattice is theirs, the face on its centre cell
        // as if it were one of them. A bigger face — the focus, a top —
        // pushes the ones it covers outward (`show`), as a focused
        // satellite does; shrunk back, they come home.
        let gap = spread.gap * scale
        let satellite = (spread.satelliteDiameter ?? config.largeDiameter) * scale / 2
        let cell = PlacementSpread.Outline(halfWidth: satellite, halfHeight: satellite, corner: satellite)
        guard let comb = PlacementSpread.honeycomb(around: cell, gap: gap, satellite: 2 * satellite) else { return [] }
        let reach = spread.allowance * spread.reachFactor * 2 * max(anchorRadius, comb.faceRadius)
        let around = SpreadAround(
            face: face.id, truePoint: anchor.point, mapAnchor: candidates[anchor.slot].anchor,
            centre: CGPoint(x: anchor.point.x + face.offset.dx, y: anchor.point.y + face.offset.dy),
            radius: comb.radius, reach: reach, freeArea: spread.freeArea, land: land
        )
        // Two rings past the fill's for the satellites pushed out, laid on
        // the ground: curved on the globe.
        let inverse = land?.inverse ?? Self.localInverse(at: around.mapAnchor, point: anchor.point, projection: projection)
        // The cells round the face as it is now — a big face, the focus,
        // is hugged, not pushed into (#2829).
        let cells = PlacementSpread.curve(
            PlacementSpread.cells(of: comb, hugging: outline, rings: spread.maxRings + Self.pushRings),
            inner: PlacementSpread.cells(of: comb, hugging: outline, rings: spread.maxRings).count,
            centre: around.centre, truePoint: around.truePoint, mapAnchor: around.mapAnchor, comb: comb,
            inverse: inverse, project: { projection.screenPoint($0) }
        )
        let order = Self.spreadOrder(members, of: anchor.point, placedAt: placedAt, candidates: candidates)
        let focus = order.first { id in
            placedAt[id].map { held.contains($0.slot) && topTiers[$0.slot] == .topFirst } ?? false
        }
        let homes = homes(order, cells: cells, placedAt: placedAt, around: around, face: outline,
                          memory: spread.memory, neighbours: neighbours, pitch: comb.pitch)
        // Every satellite remembers its home, never where a focus pushed it.
        for id in order {
            guard let cell = homes.cell(of: id), let at = placedAt[id] else { continue }
            let point = cells.points[cell]
            spreadMemory.offsets[id] = CGVector(dx: point.x - at.point.x, dy: point.y - at.point.y)
            spreadMemory.faceOf[id] = face.id
        }
        remember(face.id, outline: outline, order: order, homes: homes, cells: cells, around: around,
                 inverse: inverse, projection: projection, allowance: spread.allowance)
        var placed: [String] = []
        var pusher = around.centre
        if let focus, let at = placedAt[focus], let home = homes.cell(of: focus),
           let centre = growFocus(at: at, from: cells.points[home], around: around, pitch: comb.pitch) {
            placed.append(focus)
            pusher = centre
        }
        placed += show(order.filter { !placed.contains($0) }, homes: homes, cells: cells, pusher: pusher,
                       placedAt: placedAt)
        return placed
    }

    /// Keeps a face's honeycomb as laid, pinned to the map
    /// (`PlacementSpread.Comb`), for the passes its focus holds it in.
    private mutating func remember(
        _ face: String, outline: PlacementSpread.Outline, order: [String], homes: PlacementSpreadLattice,
        cells: PlacementSpread.Cells,
        around: SpreadAround, inverse: PlacementSpread.LocalInverse?, projection: PlacementProjection,
        allowance: Double
    ) {
        let maps = cells.maps.compactMap(\.self)
        let laid = order.filter { homes.cell(of: $0) != nil }
        guard let inverse, maps.count == cells.maps.count, !laid.isEmpty,
              let scale = Self.localScale(at: around.mapAnchor, point: around.truePoint, projection: projection)
        else { return }
        let offset = inverse.mapOffset(dx: around.centre.x - around.truePoint.x, dy: around.centre.y - around.truePoint.y)
        spreadMemory.combs[face] = PlacementSpread.Comb(
            centre: MapPoint(x: around.mapAnchor.x + offset.dx, y: around.mapAnchor.y + offset.dy), cells: maps,
            homes: Dictionary(uniqueKeysWithValues: laid.compactMap { id in homes.cell(of: id).map { (id, $0) } }),
            order: laid, scale: scale, allowance: allowance, face: outline
        )
    }

    /// The map's scale at `mapAnchor`, which lands on `point`: screen points
    /// per map point, by area. Nil: flat there, or not visible.
    private static func localScale(at mapAnchor: MapPoint, point: CGPoint, projection: PlacementProjection) -> Double? {
        let step = PlacementSpread.inverseStep
        guard let east = projection.screenPoint(MapPoint(x: mapAnchor.x + step, y: mapAnchor.y)),
              let south = projection.screenPoint(MapPoint(x: mapAnchor.x, y: mapAnchor.y + step)) else { return nil }
        let determinant = (east.x - point.x) * (south.y - point.y) - (south.x - point.x) * (east.y - point.y)
        let scale = abs(determinant).squareRoot() / step
        return scale.isFinite && scale > 0 ? scale : nil
    }

    // MARK: - The frozen honeycomb (#2822)

    /// What the frozen honeycombs placed: their faces, their slots, their
    /// satellites (the focus among them when it is one) and the face each
    /// stands round.
    struct Frozen {
        var faces: Set<String> = []
        var slots: Set<Int> = []
        var members: Set<String> = []
        var spreadOf: [String: String] = [:]
    }

    /// A honeycomb as it was laid (the owner 2026-12-11: steps must be
    /// predictable, no satellite comes or goes): its face on its centre,
    /// every satellite on its home, pinned to the map, placed before every
    /// marker that is not in a honeycomb. Nothing is laid again:
    ///
    /// - A face grown past the size it was laid round (the focus, a top)
    ///   moves each satellite straight out by the difference in its
    ///   direction (#2829): the honeycomb hugs it, its order kept.
    /// - A focused satellite (`focus`, the honeycomb the focus is in) grows
    ///   on its own cell, stepping just clear of the face; the satellites it
    ///   covers push outward away from it, home again once it moves on.
    /// - A satellite whose spot another honeycomb took moves to its own
    ///   honeycomb's nearest free cell; with none, it waits hidden till that
    ///   honeycomb moves off (never on top of another). The focus's own
    ///   honeycomb, placed first, keeps every satellite.
    ///
    /// What stands where depends on the honeycombs and the focus only: the
    /// same step, the same layout. Through a little zoom it keeps its size
    /// on the screen (#2829). Nil: its face is not on the screen, or the
    /// zoom went past `PlacementSpread.frozenScales`, or another honeycomb
    /// took its face's spot; the pass lays it again.
    mutating func placeFrozen(
        _ spread: PlacementSpread, focus: String?, face: String, comb: PlacementSpread.Comb,
        placedAt: [String: SpreadPlace], projection: PlacementProjection, taken: Set<String> = []
    ) -> Frozen? {
        guard let anchor = placedAt[face], let centre = projection.screenPoint(comb.centre),
              let local = Self.localScale(at: candidates[anchor.slot].anchor, point: anchor.point, projection: projection)
        else { return nil }
        scale = anchor.scale
        let gap = spread.gap * scale
        let radius = (spread.satelliteDiameter ?? config.largeDiameter) * scale / 2
        let cell = PlacementSpread.Outline(halfWidth: radius, halfHeight: radius, corner: radius)
        guard let honeycomb = PlacementSpread.honeycomb(around: cell, gap: gap, satellite: 2 * radius) else { return nil }
        guard PlacementSpread.frozenScales.contains(local / comb.scale) else { return nil }
        let held = comb.scale / local
        let projected = comb.cells.map { cell in
            projection.screenPoint(cell).map {
                CGPoint(x: centre.x + ($0.x - centre.x) * held, y: centre.y + ($0.y - centre.y) * held)
            }
        }
        // A cell past the horizon stands nowhere.
        let cells = projected.map { $0 ?? CGPoint(x: -1e9, y: -1e9) }
        let faceTier = topTiers[anchor.slot] ?? ceiling(of: anchor.slot)
        // Another honeycomb took its face's spot: this one is laid again.
        let faceOffset = CGVector(dx: centre.x - anchor.point.x, dy: centre.y - anchor.point.y)
        guard fits(slot: anchor.slot, anchor.point, faceOffset, tier: faceTier, clearance: config.spacing) else {
            return nil
        }
        let focused = focus.flatMap { $0 != face && comb.homes[$0] != nil && placedAt[$0] != nil ? $0 : nil }
        let members = comb.order.filter { id in
            id != focused && !taken.contains(id) && placedAt[id] != nil
                && comb.homes[id].map { projected[$0] != nil } == true
        }
        var spots: [String: CGPoint] = [:]
        var big: (slot: Int, tier: PlacementTier, centre: CGPoint)?
        if let focused, let at = placedAt[focused], let home = comb.homes[focused], let point = projected[home] {
            let tier = topTiers[at.slot] ?? .topFirst
            let half = halves(slot: at.slot, tier: tier).map { max($0.width, $0.height) }
                ?? scaledRadius(slot: at.slot, tier: tier)
            // A focus beside the face steps straight out just clear of it.
            let spot = Self.clear(point, of: outline(slot: anchor.slot, tier: faceTier), at: centre,
                                  radius: half, gap: gap, limit: 2 * honeycomb.pitch)
            let covers = outline(slot: at.slot, tier: tier)
            let room = cells.indices.map { index in
                projected[index] != nil && covers.clearance(
                    of: CGVector(dx: cells[index].x - spot.x, dy: cells[index].y - spot.y), radius: radius
                ) >= gap - PlacementSpread.touch
            }
            let lattice = Self.frozenLattice(
                members, homes: comb.homes, cells: cells, pitch: honeycomb.pitch, room: room, pusher: spot
            )
            for id in members { spots[id] = lattice.cell(of: id).map { cells[$0] } }
            big = (at.slot, tier, spot)
        } else {
            let now = outline(slot: anchor.slot, tier: faceTier)
            for id in members {
                guard let home = comb.homes[id] else { continue }
                spots[id] = Self.inflate(cells[home], round: centre, from: comb.face, to: now)
            }
        }
        var frozen = Frozen(faces: [face])
        commit(slot: anchor.slot, tier: faceTier, offset: faceOffset, anchor: anchor.point)
        frozen.slots.insert(anchor.slot)
        if let big, let focused, let at = placedAt[focused] {
            commit(slot: at.slot, tier: big.tier,
                   offset: CGVector(dx: big.centre.x - at.point.x, dy: big.centre.y - at.point.y), anchor: at.point)
            frozen.slots.insert(at.slot)
            frozen.members.insert(focused)
            frozen.spreadOf[focused] = face
        }
        for id in members {
            guard let wanted = spots[id], let at = placedAt[id],
                  let spot = freeSpot(near: wanted, cells: cells, projected: projected, radius: radius)
                    ?? (focus != nil ? wanted : nil) else { continue }
            commitSatellite(slot: at.slot, at: spot, anchor: at.point, radius: radius)
            frozen.slots.insert(at.slot)
            frozen.members.insert(id)
            frozen.spreadOf[id] = face
        }
        rememberFrozen(face, comb: comb, projected: projected, placedAt: placedAt)
        return frozen
    }

    /// `wanted` when nothing placed covers it; else the nearest of `cells`
    /// nothing covers; nil: every one is covered.
    private func freeSpot(near wanted: CGPoint, cells: [CGPoint], projected: [CGPoint?], radius: Double) -> CGPoint? {
        let touch = PlacementSpread.touch
        guard !grid.isFree(x: wanted.x, y: wanted.y, radius: radius, clearance: touch) else { return wanted }
        let near = cells.indices.filter { projected[$0] != nil }.sorted {
            let one = hypot(cells[$0].x - wanted.x, cells[$0].y - wanted.y)
            let other = hypot(cells[$1].x - wanted.x, cells[$1].y - wanted.y)
            return (one, $0) < (other, $1)
        }
        let free = near.first { grid.isFree(x: cells[$0].x, y: cells[$0].y, radius: radius, clearance: touch) }
        return free.map { cells[$0] }
    }

    /// `point` moved straight away from `centre` by how much farther `now`
    /// reaches than `laid` that way (#2829); unmoved when it reaches no
    /// farther. The difference turns smoothly round a rounded rectangle, so
    /// neighbours move out nearly alike, their order kept.
    static func inflate(
        _ point: CGPoint, round centre: CGPoint, from laid: PlacementSpread.Outline, to now: PlacementSpread.Outline
    ) -> CGPoint {
        let dx = point.x - centre.x, dy = point.y - centre.y
        let length = (dx * dx + dy * dy).squareRoot()
        guard length > 1e-9 else { return point }
        let unit = CGVector(dx: dx / length, dy: dy / length)
        let grow = edge(of: now, along: unit) - edge(of: laid, along: unit)
        guard grow > 0 else { return point }
        return CGPoint(x: centre.x + unit.dx * (length + grow), y: centre.y + unit.dy * (length + grow))
    }

    /// How far `outline`'s edge stands from its centre along `unit`:
    /// bisection, so the same on every device.
    static func edge(of outline: PlacementSpread.Outline, along unit: CGVector) -> Double {
        var low = 0.0
        var high = 2 * max(outline.halfWidth, outline.halfHeight) + 1
        for _ in 0..<40 {
            let middle = (low + high) / 2
            if outline.clearance(of: CGVector(dx: unit.dx * middle, dy: unit.dy * middle), radius: 0) < 0 {
                low = middle
            } else {
                high = middle
            }
        }
        return high
    }

    /// A frozen honeycomb's satellites on its cells: each on its home, those
    /// `room` refuses (the focus covers them) pushed outward away from
    /// `pusher`; one left without a cell, the nearest free one.
    private static func frozenLattice(
        _ members: [String], homes: [String: Int], cells: [CGPoint], pitch: Double, room: [Bool], pusher: CGPoint
    ) -> PlacementSpreadLattice {
        var lattice = PlacementSpreadLattice(cells: cells, pitch: pitch, room: room)
        var displaced: [(String, Int)] = []
        for id in members {
            guard let home = homes[id] else { continue }
            if !lattice.take(home, for: id) { displaced.append((id, home)) }
        }
        displaced.sort {
            (lattice.distance(of: $0.1, to: pusher), $0.1) < (lattice.distance(of: $1.1, to: pusher), $1.1)
        }
        for (id, home) in displaced { lattice.push(id, from: home, away: pusher) }
        for id in members where lattice.cell(of: id) == nil {
            if let home = homes[id] { _ = lattice.takeNearest(to: cells[home], for: id) }
        }
        return lattice
    }

    /// A frozen honeycomb holds as laid: every satellite remembers its home.
    private mutating func rememberFrozen(
        _ face: String, comb: PlacementSpread.Comb, projected: [CGPoint?], placedAt: [String: SpreadPlace]
    ) {
        spreadMemory.combs[face] = comb
        for id in comb.order {
            guard let home = comb.homes[id], let point = projected[home], let at = placedAt[id] else { continue }
            spreadMemory.offsets[id] = CGVector(dx: point.x - at.point.x, dy: point.y - at.point.y)
            spreadMemory.faceOf[id] = face
        }
    }

    /// `slot`'s outline at `tier`, for the lattice.
    private func outline(slot: Int, tier: PlacementTier) -> PlacementSpread.Outline {
        let radius = scaledRadius(slot: slot, tier: tier)
        let half = halves(slot: slot, tier: tier) ?? (radius, radius)
        return PlacementSpread.Outline(
            halfWidth: half.width, halfHeight: half.height,
            corner: corner(slot: slot, tier: tier) ?? min(half.width, half.height)
        )
    }

    /// `spot` moved straight away from `centre`, half a point at a time, till
    /// a disc of `radius` there clears `outline` (round `centre`) by `gap`
    /// — at most `limit`.
    private static func clear(
        _ spot: CGPoint, of outline: PlacementSpread.Outline, at centre: CGPoint, radius: Double, gap: Double,
        limit: Double
    ) -> CGPoint {
        let dx = spot.x - centre.x, dy = spot.y - centre.y
        let length = (dx * dx + dy * dy).squareRoot()
        let unit = length > 1e-9 ? CGVector(dx: dx / length, dy: dy / length) : CGVector(dx: 0, dy: -1)
        var moved = 0.0
        var point = spot
        while moved < limit,
              outline.clearance(of: CGVector(dx: point.x - centre.x, dy: point.y - centre.y), radius: radius) < gap {
            moved += 0.5
            point = CGPoint(x: spot.x + unit.dx * moved, y: spot.y + unit.dy * moved)
        }
        return point
    }

    /// Where `id` stood in the last layout, on the screen now.
    private func stood(_ id: String, at: SpreadPlace, memory: PlacementSpread.Memory) -> CGPoint? {
        memory.offsets[id].map { CGPoint(x: at.point.x + $0.dx, y: at.point.y + $0.dy) }
    }

    /// The focused satellite at its top size on its home, pushed straight
    /// out from the face a point at a time till it clears every marker by
    /// the gap — at most two pitches. Returns where it stands; nil: it found
    /// no room.
    private mutating func growFocus(
        at: SpreadPlace, from home: CGPoint, around: SpreadAround, pitch: Double
    ) -> CGPoint? {
        var spot = home
        scale = at.scale
        let dx = spot.x - around.centre.x, dy = spot.y - around.centre.y
        let length = (dx * dx + dy * dy).squareRoot()
        let unit = length > 1e-9 ? CGVector(dx: dx / length, dy: dy / length) : CGVector(dx: 0, dy: -1)
        var step = 0
        while Double(step) <= 2 * pitch {
            if fits(slot: at.slot, spot, .zero, tier: .topFirst, clearance: config.spacing) {
                let offset = CGVector(dx: spot.x - at.point.x, dy: spot.y - at.point.y)
                commit(slot: at.slot, tier: .topFirst, offset: offset, anchor: at.point)
                return spot
            }
            spot = CGPoint(x: spot.x + unit.dx, y: spot.y + unit.dy)
            step += 1
        }
        return nil
    }

    /// The rings past the fill's that a pushed satellite may go to.
    static let pushRings = 2

    /// Each satellite's home (the owner 2026-12-10: steps through the
    /// honeycomb must be predictable): the cell where it stood when it is
    /// still allowed and within the reach — the chrome no matter, a glide
    /// moves the camera, not the honeycomb; else the free cell nearest where
    /// it stood; a newcomer, the next free cell of the fill (`inner`), on the
    /// free map. A focus never moves a home.
    private func homes(
        _ order: [String], cells curved: PlacementSpread.Cells, placedAt: [String: SpreadPlace],
        around: SpreadAround, face: PlacementSpread.Outline, memory: PlacementSpread.Memory,
        neighbours: PlacementSpreadNeighbours, pitch: Double
    ) -> PlacementSpreadLattice {
        let cells = curved.points
        let inner = curved.inner
        // A home under the face itself stays a home: the face pushes its
        // satellite out only while it is big.
        let room = cells.indices.map {
            spreadAllows(cells[$0], radius: curved.radii[$0], map: curved.maps[$0], around: around,
                         neighbours: neighbours, ignoringReach: true, ignoringChrome: true, besideFace: face)
        }
        let reached = cells.indices.map {
            room[$0] && spreadAllows(cells[$0], radius: curved.radii[$0], map: curved.maps[$0], around: around,
                                     neighbours: neighbours, besideFace: face)
        }
        var lattice = PlacementSpreadLattice(cells: cells, pitch: pitch, room: room)
        let within = cells.map { point in
            let dx = point.x - around.truePoint.x, dy = point.y - around.truePoint.y
            return dx * dx + dy * dy <= around.reach * around.reach
        }
        var newcomers: [String] = []
        var strays: [(String, CGPoint)] = []
        for id in order {
            guard let at = placedAt[id], let point = stood(id, at: at, memory: memory) else {
                newcomers.append(id)
                continue
            }
            if let cell = lattice.nearest(to: point, within: pitch / 2), within[cell], lattice.take(cell, for: id) {
                continue
            }
            strays.append((id, point))
        }
        for (id, point) in strays { _ = lattice.takeNearest(to: point, for: id) { within[$0] } }
        for id in newcomers {
            guard let cell = cells.indices.first(where: { $0 < inner && reached[$0] && lattice.isFree($0) }) else { break }
            _ = lattice.take(cell, for: id)
        }
        return lattice
    }

    /// The satellites shown: each on its home, but those the focus covers
    /// push outward, away from `pusher` (`PlacementSpreadLattice.push`) —
    /// past the fill's rings and the reach if they must; none vanishes. Then
    /// filed, in `order`. Returns the ones placed.
    private mutating func show(
        _ order: [String], homes: PlacementSpreadLattice, cells curved: PlacementSpread.Cells, pusher: CGPoint,
        placedAt: [String: SpreadPlace]
    ) -> [String] {
        let cells = curved.points
        // Where the focus left room (it is filed; this face's satellites
        // are not yet).
        let room = cells.indices.map { cell in
            homes.room[cell] && grid.isFree(
                x: cells[cell].x, y: cells[cell].y, radius: curved.radii[cell], clearance: PlacementSpread.touch
            )
        }
        var lattice = PlacementSpreadLattice(cells: cells, pitch: homes.pitch, room: room)
        var displaced: [(String, Int)] = []
        for id in order {
            guard let home = homes.cell(of: id) else { continue }
            if !lattice.take(home, for: id) { displaced.append((id, home)) }
        }
        displaced.sort {
            (lattice.distance(of: $0.1, to: pusher), $0.1) < (lattice.distance(of: $1.1, to: pusher), $1.1)
        }
        for (id, home) in displaced { lattice.push(id, from: home, away: pusher) }
        // Boxed in (the sea, a border, another place all round, its cells
        // full): a pushed satellite takes the nearest cell merely free —
        // over the sea or nearer another place for as long as the focus
        // stays — rather than vanish (the owner 2026-12-10). Home again
        // once it goes.
        // (A push's chain can leave any satellite it moves without a cell.)
        let lost = order.compactMap { id in
            homes.cell(of: id).flatMap { lattice.cell(of: id) == nil ? (id, $0) : nil }
        }
        if !lost.isEmpty {
            lattice.widen(cells.indices.map { cell in
                grid.isFree(x: cells[cell].x, y: cells[cell].y, radius: curved.radii[cell],
                            clearance: PlacementSpread.touch)
            })
            for (id, home) in lost { _ = lattice.takeNearest(to: cells[home], for: id) }
        }
        var placed: [String] = []
        for id in order {
            guard let cell = lattice.cell(of: id), let at = placedAt[id],
                  allows(PlacementSpread.satelliteTier, privileged: false) else { continue }
            commitSatellite(slot: at.slot, at: cells[cell], anchor: at.point, radius: curved.radii[cell])
            placed.append(id)
        }
        return placed
    }

    /// A face's land and the way back from the screen to the map there.
    typealias SpreadLand = (test: @Sendable (CLLocationCoordinate2D) -> Bool, inverse: PlacementSpread.LocalInverse)

    /// What a face's spread posts must keep to.
    private struct SpreadAround {
        let face: String
        let truePoint: CGPoint
        let mapAnchor: MapPoint
        let centre: CGPoint
        /// A satellite's radius.
        let radius: Double
        let reach: Double
        let freeArea: CGRect?
        let land: SpreadLand?
    }

    /// The land under `mapAnchor`, and the camera's local inverse there.
    private static func spreadLand(
        _ lands: @Sendable (CLLocationCoordinate2D) -> (@Sendable (CLLocationCoordinate2D) -> Bool)?,
        at mapAnchor: MapPoint, point: CGPoint, projection: PlacementProjection
    ) -> SpreadLand? {
        guard let test = lands(mapAnchor.coordinate),
              let inverse = localInverse(at: mapAnchor, point: point, projection: projection) else { return nil }
        return (test, inverse)
    }

    /// The camera's local inverse at `mapAnchor`, which lands on `point`.
    private static func localInverse(
        at mapAnchor: MapPoint, point: CGPoint, projection: PlacementProjection
    ) -> PlacementSpread.LocalInverse? {
        let step = PlacementSpread.inverseStep
        guard let east = projection.screenPoint(MapPoint(x: mapAnchor.x + step, y: mapAnchor.y)),
              let south = projection.screenPoint(MapPoint(x: mapAnchor.x, y: mapAnchor.y + step)) else { return nil }
        return PlacementSpread.LocalInverse(at: point, east: east, south: south, step: step)
    }

    /// A satellite's corner at `radius`: its shape's, for a media post (a
    /// rounded square, #2648); nil, a circle.
    private func satelliteCorner(slot: Int, radius: Double) -> Double? {
        let shape = candidates[slot].shape
        return shape.isCircle ? nil : radius * shape.corner
    }

    /// Files a satellite at `spot`: the satellites' tier, at its lattice's
    /// size (`PlacementEntry.diameter`, back at scale 1).
    private mutating func commitSatellite(slot: Int, at spot: CGPoint, anchor: CGPoint, radius: Double) {
        grid.insert(x: spot.x, y: spot.y, radius: radius, corner: satelliteCorner(slot: slot, radius: radius), halves: nil)
        entries.append(PlacementEntry(
            id: candidates[slot].id, tier: PlacementSpread.satelliteTier,
            offset: CGVector(dx: spot.x - anchor.x, dy: spot.y - anchor.y), diameter: 2 * radius / max(scale, 1e-6)
        ))
        faces += 1
    }

    /// Whether a satellite may stand at `spot`: within the reach, on the free
    /// map, clear of every marker (tested as its circle — the lattice keeps
    /// its own gaps, a media's rounded square within them: a touch is the
    /// most the grid refuses), no nearer another place's posts than its
    /// face's point, on its face's land.
    private func spreadAllows(
        _ spot: CGPoint, radius: Double? = nil, map: MapPoint? = nil, around: SpreadAround,
        neighbours: PlacementSpreadNeighbours, ignoringReach: Bool = false, ignoringChrome: Bool = false,
        besideFace face: PlacementSpread.Outline? = nil
    ) -> Bool {
        let radius = radius ?? around.radius
        let dx = spot.x - around.truePoint.x, dy = spot.y - around.truePoint.y
        let own = (dx * dx + dy * dy).squareRoot()
        guard ignoringReach || own <= around.reach else { return false }
        if !ignoringChrome, let free = around.freeArea, !free.insetBy(dx: radius, dy: radius).contains(spot) {
            return false
        }
        if !grid.isFree(x: spot.x, y: spot.y, radius: radius, clearance: PlacementSpread.touch) {
            // Taken as free when the face is what it touches (`besideFace`).
            guard let face, face.clearance(
                of: CGVector(dx: spot.x - around.centre.x, dy: spot.y - around.centre.y), radius: radius
            ) < PlacementSpread.touch else { return false }
        }
        guard !neighbours.hasOther(nearerThan: own, to: spot, owner: around.face) else { return false }
        guard let land = around.land else { return true }
        // A cell laid on the ground has its own map point.
        if let map { return land.test(map.coordinate) }
        let offset = land.inverse.mapOffset(dx: dx, dy: dy)
        return land.test(MapPoint(x: around.mapAnchor.x + offset.dx, y: around.mapAnchor.y + offset.dy).coordinate)
    }

    /// A face's hidden posts in the order they spread: its group's, the
    /// priority's; between two of equal priority, the nearer the face first.
    static func spreadOrder(
        _ members: [String], of point: CGPoint,
        placedAt: [String: SpreadPlace], candidates: [PlacementCandidate]
    ) -> [String] {
        func distance(_ id: String) -> Double {
            guard let at = placedAt[id] else { return .infinity }
            let dx = at.point.x - point.x, dy = at.point.y - point.y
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

    private mutating func commit(slot: Int, tier: PlacementTier, offset: CGVector, anchor: CGPoint) {
        grid.insert(
            x: anchor.x + offset.dx, y: anchor.y + offset.dy, radius: scaledRadius(slot: slot, tier: tier),
            corner: corner(slot: slot, tier: tier), halves: halves(slot: slot, tier: tier)
        )
        entries.append(PlacementEntry(id: candidates[slot].id, tier: tier, offset: offset))
        if tier.isFace { faces += 1 } else { dots += 1 }
    }
}
