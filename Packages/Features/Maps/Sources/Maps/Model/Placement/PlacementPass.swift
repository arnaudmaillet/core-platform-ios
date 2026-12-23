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
///
/// The globe (#2863, the owner's device 2026-12-13): every marker stands
/// wholly inside its disc on the screen (`PlacementProjection.Disc`), as a
/// marker stands clear of another — one that would hang past the limb tries
/// its next slot, then a tier smaller, as on a crowded map.
struct PlacementPass {
    let config: PlacementConfig
    let candidates: [PlacementCandidate]
    /// The top three's tiers, by slot.
    let topTiers: [Int: PlacementTier]
    /// Whether the lens grows the focus (#2863, `PlacementLens`: the
    /// flowers open): the pass then places it as any face, at its size, so
    /// it lays the same with the focus as without.
    let lensesFocus: Bool
    /// The globe's disc on the screen (#2863): nothing stands past it. Nil
    /// on the flat map.
    let disc: PlacementProjection.Disc?
    /// The chrome no face stands on (#2921): empty, none (the engine's tests).
    let keepOut: [CGRect]
    /// Each tier's spiral offsets, by `rawValue`: computed once per pass.
    private let spirals: [[CGVector]]
    var grid: PlacementCollisionGrid
    /// The last layout's tier per slot: -1 not placed, -2 hidden (it stood in
    /// the last region and was not placed).
    private var previousTier: [Int8]
    private var previousOffset: [CGVector]
    var entries: [PlacementEntry] = []
    /// What the spread laid out (#2822): the next pass's memory.
    var spreadMemory = PlacementSpread.Memory.empty
    /// The flowers laid this pass (#2863): each anchor's petals, the anchor
    /// first, then the others by priority.
    var laidFlowers: [String: [String]] = [:]
    /// Each placed slot's footprint in the grid: a flower's anchor gives
    /// its own up to the dot (#2863).
    var footprints: [Int: Int] = [:]
    /// The exact circle tests this pass made (`PlacementEngine.measured`).
    var circleTests: Int { grid.circleTests }
    var faces = 0
    private var dots = 0
    /// The candidate being placed: its size where it lands, over its size
    /// flat (#2668). 1 on a flat camera.
    var scale = 1.0

    // Below every tier's raw value (the top tiers' are negative).
    private static let notPlaced: Int8 = .min
    private static let hidden: Int8 = .min + 1

    init(snapshot: PlacementSnapshot, points: [CGPoint]) {
        let settings = snapshot.config
        config = settings
        candidates = snapshot.index.candidates
        var tops: [Int: PlacementTier] = [:]
        // The face a focused petal stood round keeps no top size (#2822);
        // the others keep their ranks.
        let demoted = snapshot.spread?.demoted(topIDs: snapshot.topIDs)
        for (rank, id) in snapshot.topIDs.enumerated() where id != demoted {
            guard let tier = PlacementTopThree.tier(rank: rank), let slot = snapshot.index.slot(of: id),
                  tops[slot] == nil else { continue }
            tops[slot] = tier
        }
        topTiers = tops
        lensesFocus = snapshot.spread?.isOpen == true
        disc = snapshot.projection.disc
        keepOut = snapshot.projection.keepOut
        // By `ordinal`: `allCases` order.
        spirals = PlacementTier.allCases.map { tier in
            PlacementSpiral.offsets(
                radius: settings.radius(of: tier), count: settings.displacedSlots,
                maxDisplacement: settings.maxDisplacement
            ).map { CGVector(dx: $0.dx, dy: $0.dy) }
        }
        // A tile is wider than any tier (#2952): its half width pads too.
        let tiles = tops.keys.compactMap { snapshot.index.candidates[$0].shape.tile }
            .map { PlacementShape.halves(radius: $0.side / 2, aspect: $0.aspect).width }
        let widest = tops.isEmpty ? settings.largestRadius : max(settings.largestTopRadius, tiles.max() ?? 0)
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
        if let boosted = topTiers[slot], !(lensesFocus && boosted == .topFirst),
           placeTop(slot: slot, at: anchor, tier: boosted) { return }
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
        let near = standsForAPlace(slot) ? .zero : previousOffset[slot]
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
    /// heard size (#2811, `PlacementConfig.topMediaDiameters`), a text
    /// post's tile its own at the first (#2952).
    func scaledRadius(slot: Int, tier: PlacementTier) -> Double {
        config.radius(of: tier, shape: candidates[slot].shape) * scale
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

    /// Whether `slot` stands for a whole city or country (#3103): at the
    /// place's centre or not at all.
    func standsForAPlace(_ slot: Int) -> Bool {
        candidates[slot].priority.rank == .place
    }

    func ceiling(of slot: Int) -> PlacementTier {
        isFirst(slot) ? .large : config.ceiling(for: candidates[slot].priority.rank)
    }

    /// Steps 1–3 for a marker the last pass placed at `tier`: grow in place,
    /// else keep or nudge its slot, a tier smaller each time it cannot — a
    /// marker that loses its place shrinks where it stands, down to the dot,
    /// rather than jump elsewhere. False when not even a dot fits there.
    private mutating func placeKept(slot: Int, at anchor: CGPoint, tier: PlacementTier) -> Bool {
        let privileged = isFirst(slot)
        let offset = standsForAPlace(slot) ? .zero : previousOffset[slot]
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
            x: position.x, y: position.y, radius: radius, corner: corner, halves: halves, clearance: 0,
            crossGap: config.bubbleGap, skirt: skirt(slot: slot, tier: tier)
        ) else { return onGlobe(slot: slot, at: position, tier: tier) ? offset : nil }
        guard !standsForAPlace(slot) else { return nil }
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
            // same line — and a bubble and a media face by the cross gap
            // more (#2925).
            let gap = config.spacing + (blocker.isCircle == (corner == nil && halves == nil) ? 0 : config.bubbleGap)
            guard let exit = PlacementShape.exitDistance(
                px: awayX, py: awayY, ux: awayX / distance, uy: awayY / distance,
                halfWidth: blocker.halfWidth + (halves?.width ?? radius) + gap,
                halfHeight: blocker.halfHeight + (halves?.height ?? radius) + gap,
                corner: blocker.corner + (corner ?? radius) + gap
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
            x: anchor.x, y: anchor.y, radius: radius - reach, corner: corner, halves: halves, clearance: clearance,
            crossGap: config.bubbleGap
        ) else { return false }
        if near == .zero || standsForAPlace(slot) {
            // A new marker: its true point, then the spiral in order.
            if fits(slot: slot, anchor, .zero, tier: tier, clearance: clearance) {
                commit(slot: slot, tier: tier, offset: .zero, anchor: anchor)
                return true
            }
            guard !standsForAPlace(slot) else { return false }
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
        return onGlobe(slot: slot, at: centre, tier: tier) && grid.isFree(
            x: centre.x, y: centre.y, radius: scaledRadius(slot: slot, tier: tier),
            corner: corner(slot: slot, tier: tier), halves: halves(slot: slot, tier: tier), clearance: clearance,
            crossGap: config.bubbleGap, skirt: skirt(slot: slot, tier: tier)
        )
    }

    /// Whether `slot` at `tier`, centred on `centre`, stands wholly inside
    /// the globe's disc (#2863) — true on the flat map — and, a face, clear
    /// of the screen's chrome (#2921, `PlacementProjection.keepOut`).
    private func onGlobe(slot: Int, at centre: CGPoint, tier: PlacementTier) -> Bool {
        let chrome = tier.isFace ? keepOut : []
        guard disc != nil || !chrome.isEmpty else { return true }
        let radius = scaledRadius(slot: slot, tier: tier)
        let half = halves(slot: slot, tier: tier) ?? (width: radius, height: radius)
        let outline = PlacementSpread.Outline(
            halfWidth: half.width, halfHeight: half.height,
            corner: corner(slot: slot, tier: tier) ?? min(half.width, half.height)
        )
        return (disc?.contains(outline, at: centre) ?? true)
            && PlacementProjection.clears(chrome, outline, at: centre, skirt: skirt(slot: slot, tier: tier))
    }

    /// `slot`'s round badge at `tier`, hanging below it (#3046,
    /// `PlacementShape.markDiameter`): what its footprint counts with its
    /// outline. Nil: none.
    func skirt(slot: Int, tier: PlacementTier) -> PlacementCollisionGrid.Skirt? {
        let radius = scaledRadius(slot: slot, tier: tier)
        let unscaled = scale > 0 ? radius / scale : radius
        let diameter = candidates[slot].shape.at(tier).markDiameter(at: tier, faceDiameter: 2 * unscaled) * scale
        guard diameter > 0 else { return nil }
        let half = halves(slot: slot, tier: tier)?.height ?? radius
        return PlacementCollisionGrid.Skirt(
            dy: MapFaceMark.centreOffset(halfHeight: half, diameter: diameter), radius: diameter / 2
        )
    }

    /// `slot`'s corner at `tier`, in points, when it is a rounded square
    /// (#2648): a media face at a face tier. Nil: a circle (a dot, or no
    /// shape). A rectangle's (#2785) is measured on its short side.
    func corner(slot: Int, tier: PlacementTier) -> Double? {
        let shape = candidates[slot].shape.at(tier)
        guard !shape.isCircle, tier.isFace else { return nil }
        let half = halves(slot: slot, tier: tier).map { min($0.width, $0.height) }
            ?? scaledRadius(slot: slot, tier: tier)
        // Its corner at its drawn size (#2949), the layout's scale aside.
        return scale > 0 ? config.cornerRule.cornerPoints(shape.corner, shortHalf: half / scale) * scale
            : half * shape.corner
    }

    /// `slot`'s half width and height at `tier`, in points, when it is a
    /// rectangle: one of the top three at its media's shape (#2785), at its
    /// square's area. Nil: its square or circle.
    func halves(slot: Int, tier: PlacementTier) -> (width: Double, height: Double)? {
        let shape = candidates[slot].shape.at(tier)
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

    mutating func commit(slot: Int, tier: PlacementTier, offset: CGVector, anchor: CGPoint) {
        footprints[slot] = grid.insert(
            x: anchor.x + offset.dx, y: anchor.y + offset.dy, radius: scaledRadius(slot: slot, tier: tier),
            corner: corner(slot: slot, tier: tier), halves: halves(slot: slot, tier: tier),
            skirt: skirt(slot: slot, tier: tier)
        )
        entries.append(PlacementEntry(id: candidates[slot].id, tier: tier, offset: offset))
        if tier.isFace { faces += 1 } else { dots += 1 }
    }
}
