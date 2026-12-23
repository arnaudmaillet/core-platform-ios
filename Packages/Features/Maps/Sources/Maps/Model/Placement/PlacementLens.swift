import CoreGraphics
import Foundation

/// The pushing lens (#2863, the owner's device 2026-12-13: the selected face
/// never grew to its preview size — the room around it capped it): the focus
/// always grows to its full size, and the faces round it step aside for as
/// long as it is focused.
///
/// A post-pass on the layout the pass laid, which it never feeds back into:
///
/// - **The focus** takes its top tier's full size (the heard size) where the
///   pass put it; a petal steps straight out from its own dot just enough to
///   keep the dot's clearance, and the heard media stays `edgeMargin` inside
///   the free map, as the faces' layer would shift it (#2811). Drifting
///   (#2996, `PlacementHeardDrift`, the map's), it grows toward the free
///   map's centre and is held there, its true point tethered past 12 pt.
/// - **The push:** every other drawn marker the grown focus overlaps, or
///   comes nearer than `gap`, moves straight away from the focus's centre,
///   just enough to clear it by `gap`. One that then reaches another marker
///   pushes it in turn, outward from the focus, and so on: each marker is
///   taken once, the nearest the focus first, and must clear every one
///   taken before it — two petals of one flower by `gap`, two other markers
///   by `spacing`, a petal its own dot by `dotClearance` (or what they had,
///   if less). Pairs nothing pushed keep what they had.
/// - **The dots** of the flowers never move: each is a place's true point.
///   A pushed marker keeps off them as off any face.
/// - **The globe** (#2863, the owner's device 2026-12-13: faces stood past
///   the limb, in space): its disc on the screen is part of the free map —
///   the focus grown moves in the least to stand wholly inside it, and a
///   marker that stood inside stays inside.
/// - **The fallback:** a marker whose push would leave the free map, go past
///   `reach`, or come `depth` pushes from the focus shrinks in place instead,
///   as little as clears it, `smallest` of its size at worst; at that size it
///   is pushed again; past that, as the last resort, it stands where it
///   clears everything but the focus, under it (the focus is drawn on top).
///
/// Temporary and reversible (#2829): it reads the layout and returns another
/// — nothing is stored in the flowers' memory, no flower is laid again, no
/// marker comes or goes, and without a focus the pass's layout is drawn as
/// is, so every marker springs back to its place. `undisplaced` keeps where
/// each moved one stood, for the pick of the post nearest the focus spot.
/// Pure and deterministic: fixed steps and bisections, ties on the layout's
/// order, only square roots.
enum PlacementLens {
    /// Where a drawn marker's anchor lands, at what scale, in what shape.
    struct Place: Sendable {
        let point: CGPoint
        let scale: Double
        let shape: PlacementShape
        /// It stands for a whole city or country (#3103): it shrinks where
        /// it stands, never pushed off its place's centre.
        var isPlace = false
    }

    /// The lens's numbers, in points at scale 1.
    struct Rules: Sendable, Equatable {
        /// The gap a pushed marker keeps from the focus, and two petals of
        /// one flower from each other (`PlacementSpread.petalGap`).
        var gap = 6.0
        /// The gap two other markers keep (`PlacementConfig.spacing`).
        var spacing = 2.0
        /// A petal's nearest edge from its own dot's edge
        /// (`PlacementSpread.dotClearance`).
        var dotClearance = 16.0
        /// The push's step along its ray, refined by bisection.
        var step = 2.0
        /// The farthest a marker is pushed.
        var reach = 200.0
        /// The longest chain of pushes from the focus.
        var depth = 3
        /// The least share of its size a marker shrinks to.
        var smallest = 0.6
        /// The room the heard media keeps inside the free map (#2811).
        var edgeMargin = 16.0

        static let standard = Rules()
    }

    /// One drawn marker, as the pass laid it and as the lens draws it.
    private struct Body {
        let index: Int
        let anchor: Vector
        let scale: Double
        /// Where it was laid, and its size there: where it is pushed, shrunk
        /// or left from.
        let laid: Vector
        let laidOutline: PlacementSpread.Outline
        var centre: Vector
        var outline: PlacementSpread.Outline
        /// The flower it is a petal of: its anchor.
        let flower: String?
        /// A dot marker: it never shrinks.
        let isDot: Bool
        /// Whether it stood wholly on the free map: it must stay there.
        let onFreeMap: Bool
        /// Whether it stood wholly inside the globe's disc: it must stay
        /// there.
        let onGlobe: Bool
        /// It never leaves its spot (`Place.isPlace`).
        let isPlace: Bool
        /// How many pushes from the focus it is.
        var depth = 0
        /// Its share of its laid size: 1 unless it shrank.
        var share = 1.0
    }

    /// A flower's dot: its true point, which never moves.
    private struct Dot {
        let centre: Vector
        let radius: Double
        let flower: String
    }

    /// A point or an offset in screen points, in doubles.
    private struct Vector: Equatable {
        var x: Double
        var y: Double

        var cg: CGVector { CGVector(dx: x, dy: y) }
        var length: Double { (x * x + y * y).squareRoot() }

        static func + (lhs: Vector, rhs: Vector) -> Vector { Vector(x: lhs.x + rhs.x, y: lhs.y + rhs.y) }
        static func - (lhs: Vector, rhs: Vector) -> Vector { Vector(x: lhs.x - rhs.x, y: lhs.y - rhs.y) }
        static func * (lhs: Vector, rhs: Double) -> Vector { Vector(x: lhs.x * rhs, y: lhs.y * rhs) }
    }

    /// `layout` with `focus` at its full size and the markers round it pushed
    /// aside (see the type). The layout as is when the focus is not drawn.
    /// `disc`: the globe's on the screen, nil on the flat map.
    static func apply(
        _ layout: PlacementLayout, focus: String, places: [String: Place], config: PlacementConfig,
        freeArea: CGRect?, disc: PlacementProjection.Disc? = nil, rules: Rules = .standard
    ) -> PlacementLayout {
        guard let focusEntry = layout.entries.firstIndex(where: { $0.id == focus }) else { return layout }
        var flowerOf: [String: String] = [:]
        for anchor in layout.flowers.keys.sorted() {
            for petal in layout.flowers[anchor] ?? [] where flowerOf[petal] == nil { flowerOf[petal] = anchor }
        }
        let dots: [Dot] = layout.flowers.keys.sorted().compactMap { anchor in
            guard let place = places[anchor] else { return nil }
            return Dot(
                centre: Vector(x: Double(place.point.x), y: Double(place.point.y)),
                radius: PlacementSpread.dotDiameter / 2 * place.scale, flower: anchor
            )
        }
        var bodies: [Body] = []
        var focusIndex: Int?
        for (index, entry) in layout.entries.enumerated() {
            guard let place = places[entry.id] else { continue }
            let anchor = Vector(x: Double(place.point.x), y: Double(place.point.y))
            let laid = anchor + Vector(x: Double(entry.offset.dx), y: Double(entry.offset.dy))
            let outline = Self.outline(
                tier: entry.tier, diameter: entry.diameter, shape: place.shape, config: config, scale: place.scale
            )
            if index == focusEntry { focusIndex = bodies.count }
            bodies.append(Body(
                index: index, anchor: anchor, scale: place.scale, laid: laid, laidOutline: outline, centre: laid,
                outline: outline, flower: flowerOf[entry.id], isDot: !entry.tier.isFace,
                onFreeMap: freeArea.map { onFreeMap(outline, at: laid, in: $0, margin: 0) } ?? false,
                onGlobe: disc?.contains(outline, at: CGPoint(x: laid.x, y: laid.y)) ?? false, isPlace: place.isPlace
            ))
        }
        guard let focusIndex else { return layout }
        var lens = Lens(bodies: bodies, dots: dots, focus: focusIndex, freeArea: freeArea, disc: disc, rules: rules)
        lens.grow(config: config, place: places[focus], heard: config.topMediaDiameters != nil)
        lens.hang(config: config, place: places[focus])
        lens.pushOthers()
        return lens.layout(from: layout, config: config, places: places)
    }

    /// `tier`'s outline as the faces' layer draws it, at `diameter` when set
    /// (at scale 1), at `scale`: a circle, a media's rounded square, a top
    /// media at its aspect; a dot a circle.
    static func outline(
        tier: PlacementTier, diameter: Double?, shape own: PlacementShape, config: PlacementConfig, scale: Double
    ) -> PlacementSpread.Outline {
        let radius = (diameter.map { $0 / 2 } ?? config.radius(of: tier, shape: own)) * scale
        // A text post's tile at the first top tier (#2952).
        let shape = own.at(tier)
        let media = !shape.isCircle
        guard tier.isFace, media else { return .circle(radius) }
        let halves = tier.isTop
            ? PlacementShape.halves(radius: radius, aspect: shape.aspect) : (width: radius, height: radius)
        // Its corner at its drawn size (#2949), the layout's scale aside.
        let short = min(halves.width, halves.height)
        let corner = scale > 0
            ? config.cornerRule.cornerPoints(shape.corner, shortHalf: short / scale) * scale : short * shape.corner
        return PlacementSpread.Outline(halfWidth: halves.width, halfHeight: halves.height, corner: corner)
    }

    /// Whether `outline` at `centre` stands wholly `margin` inside `area`.
    private static func onFreeMap(
        _ outline: PlacementSpread.Outline, at centre: Vector, in area: CGRect, margin: Double
    ) -> Bool {
        let inner = area.insetBy(dx: CGFloat(outline.halfWidth + margin), dy: CGFloat(outline.halfHeight + margin))
        return !inner.isNull && inner.contains(CGPoint(x: centre.x, y: centre.y))
    }

    private static func scaled(_ outline: PlacementSpread.Outline, by share: Double) -> PlacementSpread.Outline {
        PlacementSpread.Outline(
            halfWidth: outline.halfWidth * share, halfHeight: outline.halfHeight * share,
            corner: outline.corner * share
        )
    }

    /// The lens at work: the bodies, the dots, and the order they settle in.
    private struct Lens {
        var bodies: [Body]
        let dots: [Dot]
        let focus: Int
        let freeArea: CGRect?
        let disc: PlacementProjection.Disc?
        let rules: Rules
        /// The bodies taken so far, the focus first.
        private var settled: [Int] = []
        /// What hangs under the focus (#3103, `PlacementConfig.heardLabel`):
        /// its room is the focus's.
        private var label: (centre: Vector, outline: PlacementSpread.Outline)?
        /// The bodies taken that stand elsewhere or larger than laid.
        private var moved: [Int] = []

        init(
            bodies: [Body], dots: [Dot], focus: Int, freeArea: CGRect?, disc: PlacementProjection.Disc?, rules: Rules
        ) {
            self.bodies = bodies
            self.dots = dots
            self.focus = focus
            self.freeArea = freeArea
            self.disc = disc
            self.rules = rules
        }

        /// The focus at its full size, off its own dot, inside the free map
        /// as the heard media, inside the globe's disc — the spot nearest
        /// where it was laid that keeps them all, else inside over its dot
        /// (the dot under the focus). Drifting (`PlacementHeardDrift`):
        /// toward the free map's centre, whatever it covers: the others
        /// move.
        mutating func grow(config: PlacementConfig, place: Place?, heard: Bool) {
            guard let place else { return }
            var body = bodies[focus]
            let outline = PlacementLens.outline(
                tier: .topFirst, diameter: nil, shape: place.shape, config: config, scale: body.scale
            )
            body.outline = outline
            // Drifted toward the free map's centre from its true point, and
            // held there (`PlacementHeardDrift`).
            if let drift = config.heardDrift, let freeArea {
                let spot = drift.centre(
                    of: CGPoint(x: body.anchor.x, y: body.anchor.y),
                    halves: CGSize(width: outline.halfWidth, height: outline.halfHeight), free: freeArea,
                    margin: rules.edgeMargin
                )
                body.centre = Vector(x: Double(spot.x), y: Double(spot.y))
                bodies[focus] = body
                return
            }
            let dot = body.flower.flatMap { flower in dots.first { $0.flower == flower } }
            let clearance = rules.dotClearance * body.scale
            let inside: (Vector) -> Vector = { [freeArea, disc, rules] centre in
                var spot = centre
                if heard, !place.shape.at(.topFirst).isCircle, let freeArea {
                    spot = Self.inside(freeArea, outline, at: spot, margin: rules.edgeMargin)
                }
                return disc.map { Self.inside($0, outline, at: spot) } ?? spot
            }
            func clear(_ centre: Vector) -> Bool {
                guard let dot else { return true }
                let gap = PlacementSpread.dotGap(outline, at: (centre - dot.centre).cg, dot: dot.radius)
                return gap >= clearance - 1e-9
            }
            let laid = body.centre
            var best = inside(laid)
            if let dot, !clear(best) {
                let away = laid - dot.centre
                let first = away.length > 1e-9 ? away * (1 / away.length) : Vector(x: 0, y: -1)
                let rays = [first] + PlacementSpiral.directions.map { Vector(x: $0.dx, y: $0.dy) }
                var nearest: (spot: Vector, distance: Double)?
                for ray in rays {
                    let spot = inside(Self.off(dot, outline, along: ray, clearance: clearance))
                    let distance = (spot - laid).length
                    guard clear(spot), nearest.map({ distance < $0.distance - 1e-9 }) ?? true else { continue }
                    nearest = (spot, distance)
                }
                best = nearest?.spot ?? best
            }
            body.centre = best
            bodies[focus] = body
        }

        /// The focus's label under it, where the map draws it
        /// (`MapPlaceLabelPlan.spot`): below its badge, `countGap` off.
        mutating func hang(config: PlacementConfig, place: Place?) {
            guard let size = config.heardLabel, let place else { return }
            let body = bodies[focus]
            let radius = config.radius(of: .topFirst, shape: place.shape)
            let mark = place.shape.at(.topFirst).markDiameter(at: .topFirst, faceDiameter: 2 * radius) * body.scale
            let face = MapPlaceLabelPlan.frame(
                centre: CGPoint(x: body.centre.x, y: body.centre.y),
                halves: (body.outline.halfWidth, body.outline.halfHeight), mark: mark
            )
            let spot = MapPlaceLabelPlan.spot(under: face, size: size, gap: MapPlaceLabelPlan.countGap)
            let half = (width: Double(spot.width) / 2, height: Double(spot.height) / 2)
            label = (
                Vector(x: Double(spot.midX), y: Double(spot.midY)),
                PlacementSpread.Outline(
                    halfWidth: half.width, halfHeight: half.height, corner: min(half.width, half.height)
                )
            )
        }

        /// The gap `outline` at `centre` keeps from `other` as it stands now,
        /// the focus with what hangs under it.
        private func room(of outline: PlacementSpread.Outline, at centre: Vector, from other: Int) -> Double {
            let there = bodies[other]
            let own = PlacementSpread.gap(outline, at: centre.cg, there.outline, at: there.centre.cg)
            guard other == focus, let label else { return own }
            return min(own, PlacementSpread.gap(outline, at: centre.cg, label.outline, at: label.centre.cg))
        }

        /// Every other body taken once, the nearest the focus first: left
        /// where it stands when it clears what moved, else pushed, shrunk,
        /// or, last, left under the focus.
        mutating func pushOthers() {
            settled = [focus]
            moved = [focus]
            let centre = bodies[focus].centre
            let order = bodies.indices.filter { $0 != focus }.sorted { lhs, rhs in
                let near = (bodies[lhs].laid - centre).length, far = (bodies[rhs].laid - centre).length
                return near != far ? near < far : lhs < rhs
            }
            for index in order {
                let pushers = moved.filter { conflicts(index, with: $0) }
                if !pushers.isEmpty {
                    bodies[index].depth = 1 + (pushers.map { bodies[$0].depth }.max() ?? 0)
                    resolve(index)
                }
                settled.append(index)
            }
        }

        /// A body that conflicts with what moved, resolved: pushed whole,
        /// else shrunk in place, else pushed shrunk, else as little under
        /// the focus as it can, clear of everything else.
        private mutating func resolve(_ index: Int) {
            let body = bodies[index]
            let near = neighbours(of: index)
            if body.isPlace {
                place(index, at: body.laid, share: shrinkInPlace(index, near: near) ?? rules.smallest)
                return
            }
            if body.depth <= rules.depth, let spot = push(index, outline: body.laidOutline, near: near) {
                place(index, at: spot, share: 1)
                return
            }
            if !body.isDot, let share = shrinkInPlace(index, near: near) {
                place(index, at: body.laid, share: share)
                return
            }
            let share = body.isDot ? 1 : rules.smallest
            let small = PlacementLens.scaled(body.laidOutline, by: share)
            if let spot = push(index, outline: small, near: near) {
                place(index, at: spot, share: share)
                return
            }
            place(index, at: underFocus(index, outline: small, near: near) ?? body.laid, share: share)
        }

        /// The turns a push tries after straight away from the focus: 30°,
        /// 60° and 90° either way (literals: no transcendental function).
        private static let turns: [(cos: Double, sin: Double)] = [
            (1, 0), (0.866025, 0.5), (0.866025, -0.5), (0.5, 0.866025), (0.5, -0.866025), (0, 1), (0, -1),
        ]

        /// The rays `index` may be pushed along: straight away from the
        /// focus's centre first, then turned (`turns`).
        private func rays(of index: Int) -> [Vector] {
            let away = bodies[index].laid - bodies[focus].centre
            let length = away.length
            let unit = length > 1e-9 ? away * (1 / length) : Vector(x: 0, y: -1)
            return Self.turns.map { turn in
                Vector(x: unit.x * turn.cos - unit.y * turn.sin, y: unit.x * turn.sin + unit.y * turn.cos)
            }
        }

        /// Where `index` at `outline` is pushed: the nearest spot that
        /// clears straight away from the focus, within its reach; else, the
        /// nearest along a turned ray (the free map's edge or a dot in the
        /// way). Nil: none.
        private func push(_ index: Int, outline: PlacementSpread.Outline, near: [Int]) -> Vector? {
            let rays = rays(of: index)
            let reach = rules.reach * bodies[index].scale
            if let straight = march(index, along: rays[0], outline: outline, near: near, within: reach) {
                return straight.spot
            }
            var best: (spot: Vector, distance: Double)?
            for ray in rays.dropFirst() {
                let limit = best?.distance ?? reach
                guard let found = march(index, along: ray, outline: outline, near: near, within: limit),
                      found.distance < limit - 1e-9 || best == nil else { continue }
                best = found
            }
            return best?.spot
        }

        /// The last resort: the spot along its rays, within its reach, where
        /// `index` at `outline` clears everything but the focus and stands
        /// least under it (then the nearest). Nil: none.
        private func underFocus(_ index: Int, outline: PlacementSpread.Outline, near: [Int]) -> Vector? {
            let body = bodies[index], grown = bodies[focus]
            let step = rules.step * body.scale, reach = rules.reach * body.scale
            var best: (spot: Vector, gap: Double)?
            for ray in rays(of: index) {
                var distance = 0.0
                while distance <= reach + 1e-9 {
                    let spot = body.laid + ray * distance
                    if clears(index, at: spot, outline: outline, near: near, ignoringFocus: true) {
                        let gap = PlacementSpread.gap(outline, at: spot.cg, grown.outline, at: grown.centre.cg)
                        if best.map({ gap > $0.gap + 1e-9 }) ?? true { best = (spot, gap) }
                    }
                    distance += step
                }
            }
            return best?.spot
        }

        private mutating func place(_ index: Int, at centre: Vector, share: Double) {
            bodies[index].centre = centre
            bodies[index].share = share
            bodies[index].outline = PlacementLens.scaled(bodies[index].laidOutline, by: share)
            if centre != bodies[index].laid { moved.append(index) }
        }

        /// The settled bodies a push of `index` may reach: within its reach
        /// and both their extents.
        private func neighbours(of index: Int) -> [Int] {
            let body = bodies[index]
            let range = rules.reach * body.scale + Self.extent(body.laidOutline)
                + Self.extent(bodies[focus].outline) + rules.dotClearance
            return settled.filter { other in
                (bodies[other].centre - body.laid).length <= range + Self.extent(bodies[other].outline)
            }
        }

        /// Whether `index`, where it was laid, comes nearer `other` (which
        /// moved or grew) than the pair's rule allows.
        private func conflicts(_ index: Int, with other: Int) -> Bool {
            let body = bodies[index], there = bodies[other]
            let gap = room(of: body.outline, at: body.laid, from: other)
            let had = PlacementSpread.gap(body.laidOutline, at: body.laid.cg, there.laidOutline, at: there.laid.cg)
            return gap < min(rule(index, other), had) - 1e-9
        }

        /// The gap the pair `index`, `other` keeps when `index` moves: the
        /// focus's `gap`; else the pair's rule, or what it had if less.
        private func required(_ index: Int, from other: Int) -> Double {
            let rule = rule(index, other)
            guard other != focus else { return rule }
            let body = bodies[index], there = bodies[other]
            let had = PlacementSpread.gap(body.laidOutline, at: body.laid.cg, there.laidOutline, at: there.laid.cg)
            return min(rule, had)
        }

        private func rule(_ index: Int, _ other: Int) -> Double {
            let body = bodies[index]
            let kin = other == focus || (body.flower != nil && body.flower == bodies[other].flower)
            return (kin ? rules.gap : rules.spacing) * body.scale
        }

        /// The gap `index` keeps from `dot` when it moves: its own dot's
        /// clearance, else `spacing`, or what it had if less.
        private func required(_ index: Int, from dot: Dot) -> Double {
            let body = bodies[index]
            let rule = (body.flower == dot.flower ? rules.dotClearance : rules.spacing) * body.scale
            let had = PlacementSpread.dotGap(body.laidOutline, at: (body.laid - dot.centre).cg, dot: dot.radius)
            return min(rule, had)
        }

        /// Whether `index` at `centre` at `outline` clears every body in
        /// `near` (the focus aside when `ignoringFocus`), every dot, and
        /// stays on the free map and the globe if it stood there.
        private func clears(
            _ index: Int, at centre: Vector, outline: PlacementSpread.Outline, near: [Int], ignoringFocus: Bool
        ) -> Bool {
            let body = bodies[index]
            if body.onFreeMap, let freeArea, !PlacementLens.onFreeMap(outline, at: centre, in: freeArea, margin: 0) {
                return false
            }
            if body.onGlobe, let disc, !disc.contains(outline, at: CGPoint(x: centre.x, y: centre.y)) { return false }
            for other in near where !(ignoringFocus && other == focus) {
                let gap = room(of: outline, at: centre, from: other)
                if gap < required(index, from: other) - 1e-9 { return false }
            }
            for dot in dots {
                let gap = PlacementSpread.dotGap(outline, at: (centre - dot.centre).cg, dot: dot.radius)
                if gap < required(index, from: dot) - 1e-9 { return false }
            }
            return true
        }

        /// The nearest spot to where `index` was laid along `ray`, within
        /// `limit`, where it clears: in steps, then by bisection between the
        /// last step refused and the first taken. Nil: none.
        private func march(
            _ index: Int, along ray: Vector, outline: PlacementSpread.Outline, near: [Int], within limit: Double
        ) -> (spot: Vector, distance: Double)? {
            let body = bodies[index]
            let step = rules.step * body.scale
            func clear(_ distance: Double) -> Bool {
                clears(index, at: body.laid + ray * distance, outline: outline, near: near, ignoringFocus: false)
            }
            var refused = 0.0
            var distance = step
            while distance <= limit + 1e-9 {
                if clear(distance) {
                    var low = refused, high = distance
                    for _ in 0..<16 {
                        let middle = (low + high) / 2
                        if clear(middle) { high = middle } else { low = middle }
                    }
                    return (body.laid + ray * high, high)
                }
                refused = distance
                distance += step
            }
            return nil
        }

        /// The largest share of its size, `smallest` at least, at which
        /// `index` clears where it was laid. Nil: not even the smallest.
        private func shrinkInPlace(_ index: Int, near: [Int]) -> Double? {
            let body = bodies[index]
            func fits(_ share: Double) -> Bool {
                clears(index, at: body.laid, outline: PlacementLens.scaled(body.laidOutline, by: share), near: near,
                       ignoringFocus: false)
            }
            guard fits(rules.smallest) else { return nil }
            var low = rules.smallest, high = 1.0
            for _ in 0..<12 {
                let middle = (low + high) / 2
                if fits(middle) { low = middle } else { high = middle }
            }
            return low
        }

        /// The layout drawn: each body where the lens put it, at the size it
        /// took (`PlacementEntry.diameter`), the focus at its full top size
        /// and first, so it draws on top; `undisplaced`, where each moved one
        /// was laid; the drifted focus's tether (#2996).
        func layout(
            from layout: PlacementLayout, config: PlacementConfig, places: [String: Place]
        ) -> PlacementLayout {
            var entries = layout.entries
            var undisplaced: [String: CGVector] = [:]
            var tethers: Set<String> = []
            for (number, body) in bodies.enumerated() {
                let entry = entries[body.index]
                let offset = (body.centre - body.anchor).cg
                if body.centre != body.laid { undisplaced[entry.id] = entry.offset }
                if number == focus {
                    entries[body.index] = PlacementEntry(id: entry.id, tier: .topFirst, offset: offset)
                    // Drifted past the threshold from its true point, that
                    // point shows — unless a flower tethers it already.
                    if config.heardDrift != nil, body.flower == nil,
                       (body.centre - body.anchor).length > config.tetherShift * body.scale {
                        tethers.insert(entry.id)
                    }
                    continue
                }
                guard body.centre != body.laid || body.share < 1 else { continue }
                var diameter = entry.diameter
                if body.share < 1, let place = places[entry.id] {
                    let drawn = entry.diameter ?? 2 * config.radius(of: entry.tier, shape: place.shape)
                    diameter = drawn * body.share
                }
                entries[body.index] = PlacementEntry(id: entry.id, tier: entry.tier, offset: offset, diameter: diameter)
            }
            let first = entries.remove(at: bodies[focus].index)
            var result = PlacementLayout(
                entries: [first] + entries, region: layout.region, considered: layout.considered, groups: layout.groups
            )
            result.spreadMemory = layout.spreadMemory
            result.flowers = layout.flowers
            result.undisplaced = undisplaced
            result.tethers = tethers
            return result
        }

        /// The farthest an outline reaches from its centre.
        private static func extent(_ outline: PlacementSpread.Outline) -> Double {
            (outline.halfWidth * outline.halfWidth + outline.halfHeight * outline.halfHeight).squareRoot()
        }

        /// The spot along `ray` from `dot` nearest it where `outline` keeps
        /// `clearance` from its edge.
        private static func off(
            _ dot: Dot, _ outline: PlacementSpread.Outline, along ray: Vector, clearance: Double
        ) -> Vector {
            func clear(_ distance: Double) -> Bool {
                PlacementSpread.dotGap(outline, at: (ray * distance).cg, dot: dot.radius) >= clearance
            }
            var low = 0.0, high = extent(outline) + dot.radius + clearance
            for _ in 0..<30 {
                let middle = (low + high) / 2
                if clear(middle) { high = middle } else { low = middle }
            }
            return dot.centre + ray * high
        }

        /// `centre` moved straight towards `disc`'s centre the least for
        /// `outline` to stand wholly inside it (the centres it fits at are a
        /// convex set round the disc's: one bisection); the disc's centre
        /// when it cannot fit at all.
        private static func inside(
            _ disc: PlacementProjection.Disc, _ outline: PlacementSpread.Outline, at centre: Vector
        ) -> Vector {
            guard !disc.contains(outline, at: CGPoint(x: centre.x, y: centre.y)) else { return centre }
            let middle = Vector(x: Double(disc.centre.x), y: Double(disc.centre.y))
            guard disc.contains(outline, at: disc.centre) else { return middle }
            var low = 0.0, high = 1.0
            for _ in 0..<30 {
                let share = (low + high) / 2
                let spot = centre + (middle - centre) * share
                if disc.contains(outline, at: CGPoint(x: spot.x, y: spot.y)) { high = share } else { low = share }
            }
            return centre + (middle - centre) * high
        }

        /// `centre` moved the least for `outline` to stand `margin` inside
        /// `area`, axis by axis; centred on an axis it cannot fit.
        private static func inside(
            _ area: CGRect, _ outline: PlacementSpread.Outline, at centre: Vector, margin: Double
        ) -> Vector {
            func axis(_ value: Double, _ low: Double, _ high: Double) -> Double {
                guard low <= high else { return (low + high) / 2 }
                return min(max(value, low), high)
            }
            let minX = Double(area.minX), maxX = Double(area.maxX), minY = Double(area.minY), maxY = Double(area.maxY)
            let width = outline.halfWidth + margin, height = outline.halfHeight + margin
            return Vector(
                x: axis(centre.x, minX + width, maxX - width), y: axis(centre.y, minY + height, maxY - height)
            )
        }
    }
}
