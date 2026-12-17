import CoreGraphics
import Foundation

/// The pushing lens (#2863, the owner's device 2026-12-13: stepping through
/// the faces, the selected one never grew to its preview size — the room
/// around it capped it): the focus always grows to its full size, and the
/// faces round it step aside for as long as it is focused.
///
/// A post-pass on the layout the pass laid, which it never feeds back into:
///
/// - **The focus** takes its top tier's full size (the heard size) where the
///   pass put it; a petal steps straight out from its own dot just enough to
///   keep the dot's clearance, and the heard media stays `edgeMargin` inside
///   the free map, as the faces' layer would shift it (#2811). Pinned
///   (#2982, `PlacementPin`), it grows where it stood and never moves.
///   Drifting (DEBUG `-map-free-nav`, `PlacementHeardDrift`), it grows
///   toward the free map's centre, held there as if pinned, its true point
///   tethered past 12 pt.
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
/// - **The satellites** (#2982, `PlacementSatellites`): taken right after
///   the focus, before every other marker, each grown to the crown's one
///   size, `PlacementConfig.satelliteDiameter` at the focus's scale, on its
///   way's cell of the grid round the focus (#2994,
///   `PlacementSatellites.Grid`: the same eight places for every heard
///   post), whatever its true distance — and pushes the others in turn.
///   ⚠️ A SEAT NEVER MOVES (#2994): one the free map's edge, the chrome or
///   the globe refuses is no seat — its way's next candidate tries, else
///   the way stays empty, a gap in the grid — and a satellite whose path
///   from the focus's centre another's outline lies on (within the crown's
///   gap) is dropped, the nearer kept (`PlacementSatellites.Outcome`).
///   Dropped, it is laid as any face. A satellite covers a flower's dot.
///   With satellites, a marker out of room drops to a dot instead of
///   standing under the focus: never gone.
/// - **The crown's keep-out** (#2982, the owner 2026-12-16 after r18: no
///   reachable-looking face by the heard face): snapped, satellites drawn,
///   every other face keeps `crownClearance` off the grid's room — the
///   heard face and a cell on each side (#2994) — pushed out past
///   it, else dropping to a dot (a dot may stay inside: it is a true point,
///   not a face to step to).
///
/// Temporary and reversible (#2829): it reads the layout and returns another
/// — nothing is stored in the flowers' memory, no flower is laid again, no
/// marker comes or goes, and without a focus the pass's layout is drawn as
/// is, so every marker springs back to its place. `undisplaced` keeps where
/// each moved one stood, for the snapped steps' order. Pure and
/// deterministic: fixed steps and bisections, ties on the layout's order,
/// only square roots.
enum PlacementLens {
    /// Where a drawn marker's anchor lands, at what scale, in what shape.
    struct Place: Sendable {
        let point: CGPoint
        let scale: Double
        let shape: PlacementShape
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
        let laid: Vector
        let laidOutline: PlacementSpread.Outline
        /// The size it takes: its laid one, a satellite's (#2982) larger.
        var full: PlacementSpread.Outline
        /// Its size as a satellite (#2982), when it is a crown's candidate:
        /// the crown's one size at the focus's scale (#2994).
        let crownOutline: PlacementSpread.Outline?
        /// Seated in the focus's crown (#2982): taken before the others.
        var isSatellite = false
        /// A satellite's way (#2982): the unit axis it sits on round the
        /// focus. Nil: none.
        var axis: CGVector?
        /// Where it starts from: where it was laid, a satellite's seat in
        /// the focus's crown (#2982). Where it is pushed, shrunk or left
        /// from.
        var seat: Vector
        var centre: Vector
        var outline: PlacementSpread.Outline
        /// The flower it is a petal of: its anchor.
        let flower: String?
        /// A dot marker: it never shrinks. A satellite is none.
        var isDot: Bool
        /// Whether the pass laid it as a dot.
        let laidIsDot: Bool
        /// Whether it stood wholly on the free map: it must stay there.
        let onFreeMap: Bool
        /// Whether it stood wholly inside the globe's disc: it must stay
        /// there.
        let onGlobe: Bool
        /// How many pushes from the focus it is.
        var depth = 0
        /// Its share of its full size: 1 unless it shrank.
        var share = 1.0
        /// Out of room among satellites (#2982): drawn as a dot.
        var dotted = false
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
    /// `disc`: the globe's on the screen, nil on the flat map. `pinned`: the
    /// focus's offset from its anchor where it stays (#2982); nil, where
    /// the pass laid it. `satellites`: the focus's (#2982), each way seated
    /// on its cell of the grid (#2994, `PlacementSatellites.Grid`) by its
    /// first candidate whose seat is not refused; with `keepsOut`, every
    /// other face kept out of the grid (snapped only); `chrome`, the
    /// screen's frames no satellite sits on.
    static func apply(
        _ layout: PlacementLayout, focus: String, places: [String: Place], config: PlacementConfig,
        freeArea: CGRect?, disc: PlacementProjection.Disc? = nil, pinned: CGVector? = nil,
        satellites: PlacementSatellites? = nil, chrome: [CGRect] = [], rules: Rules = .standard
    ) -> PlacementLayout {
        guard let focusEntry = layout.entries.firstIndex(where: { $0.id == focus }) else { return layout }
        let own = satellites.flatMap { $0.heard == focus ? $0 : nil }
        let crown = own?.ways ?? [], keepsOut = own?.keepsOut ?? false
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
        let candidates = Set(crown.flatMap(\.candidates))
        // The crown's one size (#2994): every satellite at the focus's scale.
        let crownScale = places[focus]?.scale ?? 1
        for (index, entry) in layout.entries.enumerated() {
            guard let place = places[entry.id] else { continue }
            let anchor = Vector(x: Double(place.point.x), y: Double(place.point.y))
            let laid = anchor + Vector(x: Double(entry.offset.dx), y: Double(entry.offset.dy))
            let outline = Self.outline(
                tier: entry.tier, diameter: entry.diameter, shape: place.shape, config: config, scale: place.scale
            )
            if index == focusEntry { focusIndex = bodies.count }
            // A satellite's size (#2982): its shape at the crown's one size.
            let crownOutline = index != focusEntry && candidates.contains(entry.id) ? Self.outline(
                tier: Self.satelliteTier(entry.tier), diameter: config.satelliteDiameter, shape: place.shape,
                config: config, scale: crownScale
            ) : nil
            bodies.append(Body(
                index: index, anchor: anchor, scale: place.scale, laid: laid, laidOutline: outline, full: outline,
                crownOutline: crownOutline, seat: laid, centre: laid, outline: outline, flower: flowerOf[entry.id],
                isDot: !entry.tier.isFace, laidIsDot: !entry.tier.isFace,
                onFreeMap: freeArea.map { onFreeMap(outline, at: laid, in: $0, margin: 0) } ?? false,
                onGlobe: disc?.contains(outline, at: CGPoint(x: laid.x, y: laid.y)) ?? false
            ))
        }
        guard let focusIndex else { return layout }
        var lens = Lens(
            bodies: bodies, dots: dots, focus: focusIndex, freeArea: freeArea, disc: disc, rules: rules,
            dropsToDot: !crown.isEmpty, dotRadius: config.dotDiameter / 2, crownGap: config.satelliteCrownGap
        )
        let pin = pinned.map { bodies[focusIndex].anchor + Vector(x: Double($0.dx), y: Double($0.dy)) }
        lens.grow(config: config, place: places[focus], heard: config.topMediaDiameters != nil, pinned: pin)
        var ways: [(axis: CGVector, bodies: [Int])] = []
        for way in crown {
            let indices = way.candidates.compactMap { id in
                bodies.firstIndex { layout.entries[$0.index].id == id && $0.crownOutline != nil }
            }
            if !indices.isEmpty { ways.append((way.axis, indices)) }
        }
        lens.ids = bodies.map { layout.entries[$0.index].id }
        lens.seatObstacles = chrome
        // The grid round the grown focus (#2994).
        let grown = lens.bodies[focusIndex]
        let face = CGRect(
            x: grown.centre.x - grown.outline.halfWidth, y: grown.centre.y - grown.outline.halfHeight,
            width: 2 * grown.outline.halfWidth, height: 2 * grown.outline.halfHeight
        )
        lens.grid = PlacementSatellites.grid(
            face: face, cell: config.satelliteDiameter * crownScale, gap: config.satelliteCrownGap * crownScale
        )
        lens.push(crown: ways)
        if keepsOut, lens.bodies.contains(where: \.isSatellite) {
            lens.keepOut = config.crownClearance
        }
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

    /// The tier a satellite is drawn at (#2982): its own if a face below the
    /// three, else the large face's; its diameter is the satellites'.
    static func satelliteTier(_ tier: PlacementTier) -> PlacementTier {
        tier.isFace && !tier.isTop ? tier : .large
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
        /// With satellites (#2982): a marker out of room drops to a dot.
        let dropsToDot: Bool
        let dotRadius: Double
        /// The gap round the focus's crown and between two satellites
        /// (#2982, `PlacementConfig.satelliteCrownGap`), at scale 1.
        let crownGap: Double
        /// With satellites drawn (#2982): the gap every face but them keeps
        /// from the grid's room (#2994, `PlacementSatellites.Grid.room`),
        /// `crownClearance`, at scale 1. Nil: none.
        var keepOut: Double?
        /// The crown's grid round the grown focus (#2994): each way's seat.
        var grid: PlacementSatellites.Grid?
        /// What no satellite is seated on (#2982, r22): the screen's chrome.
        var seatObstacles: [CGRect] = []
        /// Each body's id, for the crown's outcome.
        var ids: [String] = []
        /// What became of the crown (#2982, r22).
        private(set) var outcome = PlacementSatellites.Outcome()
        /// The bodies taken so far, the focus first.
        private var settled: [Int] = []
        /// The bodies taken that stand elsewhere or larger than laid.
        private var moved: [Int] = []

        init(
            bodies: [Body], dots: [Dot], focus: Int, freeArea: CGRect?, disc: PlacementProjection.Disc?, rules: Rules,
            dropsToDot: Bool, dotRadius: Double, crownGap: Double
        ) {
            self.bodies = bodies
            self.dots = dots
            self.focus = focus
            self.freeArea = freeArea
            self.disc = disc
            self.rules = rules
            self.dropsToDot = dropsToDot
            self.dotRadius = dotRadius
            self.crownGap = crownGap
        }

        /// The focus at its full size, off its own dot, inside the free map
        /// as the heard media, inside the globe's disc — the spot nearest
        /// where it was laid that keeps them all, else inside over its dot
        /// (the dot under the focus). `pinned`: at that spot, whatever it
        /// covers (#2982): the others move.
        mutating func grow(config: PlacementConfig, place: Place?, heard: Bool, pinned: Vector?) {
            guard let place else { return }
            var body = bodies[focus]
            let outline = PlacementLens.outline(
                tier: .topFirst, diameter: nil, shape: place.shape, config: config, scale: body.scale
            )
            body.outline = outline
            // `-map-free-nav` (DEBUG): drifted toward the free map's centre
            // from its true point, held there as a pin (`PlacementHeardDrift`).
            var drifted: Vector?
            if let drift = config.heardDrift, let freeArea {
                let spot = drift.centre(
                    of: CGPoint(x: body.anchor.x, y: body.anchor.y),
                    halves: CGSize(width: outline.halfWidth, height: outline.halfHeight), free: freeArea,
                    margin: rules.edgeMargin
                )
                drifted = Vector(x: Double(spot.x), y: Double(spot.y))
            }
            if let pinned = drifted ?? pinned {
                body.centre = pinned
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

        /// The crown first (#2982): each way, its nearest candidate's way
        /// first, seated on its grid cell by its first candidate whose seat
        /// is not refused (`seatSatellite`, #2994), else empty; then every
        /// satellite another lies on the path to dropped (`dropBlocked`).
        mutating func push(crown ways: [(axis: CGVector, bodies: [Int])]) {
            settled = [focus]
            moved = [focus]
            let centre = bodies[focus].centre
            let ordered = ways.enumerated().sorted { lhs, rhs in
                let near = (bodies[lhs.element.bodies[0]].laid - centre).length
                let far = (bodies[rhs.element.bodies[0]].laid - centre).length
                return near != far ? near < far : lhs.offset < rhs.offset
            }
            for (_, way) in ordered {
                for index in way.bodies where !bodies[index].isSatellite && index != focus {
                    guard let refused = seatSatellite(index, on: way.axis) else { break }
                    outcome.unseated.append(.init(id: ids[index], axis: way.axis, by: refused))
                }
            }
            dropBlocked()
            for index in bodies.indices where bodies[index].isSatellite {
                outcome.seated[ids[index]] = bodies[index].axis
            }
            outcome.grid = grid
        }

        /// Every other body taken once, the nearest the focus first: left
        /// where it stands when it clears what moved, else pushed, shrunk,
        /// or, last, left under the focus — or a dot, among satellites.
        mutating func pushOthers() {
            let centre = bodies[focus].centre
            let order = bodies.indices.filter { $0 != focus && !bodies[$0].isSatellite }.sorted { lhs, rhs in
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

        /// A candidate on `axis` (#2982): grown to the crown's size on its
        /// way's cell of the grid (#2994, `PlacementSatellites.Grid`) when
        /// it clears the focus, the satellites before it, the free map's
        /// edge, the globe and `seatObstacles` there. ⚠️ A seat never moves
        /// (#2994: the same eight places for every heard post): refused, it
        /// is no satellite and stays a plain face — what refused it is
        /// returned (`refusal`). Seated (nil), it grew: it pushes the
        /// others.
        private mutating func seatSatellite(_ index: Int, on axis: CGVector) -> String? {
            guard let own = bodies[index].crownOutline, let grid else { return "shape" }
            let seat = grid.seat(axis)
            bodies[index].seat = Vector(x: Double(seat.x), y: Double(seat.y))
            bodies[index].isSatellite = true
            bodies[index].axis = axis
            bodies[index].full = own
            bodies[index].isDot = false
            bodies[index].depth = 1
            let body = bodies[index]
            if let refused = refusal(index, at: body.seat, outline: own, near: neighbours(of: index),
                                     ignoringFocus: false) {
                unseat(index)
                return word(refused)
            }
            place(index, at: body.seat, share: 1)
            settled.append(index)
            return nil
        }

        /// `index` is no satellite (any more): back where it was laid, at
        /// its laid size, to be laid as any face.
        private mutating func unseat(_ index: Int) {
            settled.removeAll { $0 == index }
            moved.removeAll { $0 == index }
            var body = bodies[index]
            body.isSatellite = false
            body.axis = nil
            body.full = body.laidOutline
            body.outline = body.laidOutline
            body.isDot = body.laidIsDot
            body.seat = body.laid
            body.centre = body.laid
            body.share = 1
            body.depth = 0
            bodies[index] = body
        }

        /// The owner's rule, literally (r22): a satellite whose path — the
        /// segment from the focus's centre to its own — another satellite's
        /// drawn outline lies on (within the crown's gap), that one nearer,
        /// is no target: only the nearer stays one. The nearest first, so a
        /// dropped one blocks no other.
        private mutating func dropBlocked() {
            let centre = bodies[focus].centre
            let crown = bodies.indices.filter { bodies[$0].isSatellite }.sorted { lhs, rhs in
                let near = (bodies[lhs].centre - centre).length, far = (bodies[rhs].centre - centre).length
                return near != far ? near < far : lhs < rhs
            }
            var kept: [Int] = []
            for index in crown {
                let end = CGPoint(x: bodies[index].centre.x, y: bodies[index].centre.y)
                let blocker = kept.first { other in
                    let there = bodies[other]
                    let gap = PlacementSatellites.distance(
                        of: there.outline, at: CGPoint(x: there.centre.x, y: there.centre.y),
                        toSegment: CGPoint(x: centre.x, y: centre.y), end
                    )
                    return gap < crownGap * there.scale - 1e-9
                }
                guard let blocker else {
                    kept.append(index)
                    continue
                }
                outcome.blocked.append(.init(id: ids[index], axis: bodies[index].axis ?? .zero, by: ids[blocker]))
                unseat(index)
            }
        }

        /// A body that conflicts with what moved, resolved: pushed whole,
        /// else shrunk in place, else pushed shrunk, else as little under
        /// the focus as it can, clear of everything else — or, among
        /// satellites (#2982), a dot.
        private mutating func resolve(_ index: Int) {
            let body = bodies[index]
            let near = neighbours(of: index)
            if body.depth <= rules.depth, let spot = push(index, outline: body.full, near: near) {
                place(index, at: spot, share: 1)
                return
            }
            if !body.isDot, let share = shrinkInPlace(index, near: near) {
                place(index, at: body.seat, share: share)
                return
            }
            let share = body.isDot ? 1 : rules.smallest
            let small = PlacementLens.scaled(body.full, by: share)
            if let spot = push(index, outline: small, near: near) {
                place(index, at: spot, share: share)
                return
            }
            if dropsToDot, !body.isSatellite, !body.isDot { return dropToDot(index, near: near) }
            place(index, at: underFocus(index, outline: small, near: near) ?? body.seat, share: share)
        }

        /// Out of room among satellites (#2982): a dot where it was laid if
        /// it clears there, else pushed as one; never gone. A dot keeps no
        /// crown's keep-out.
        private mutating func dropToDot(_ index: Int, near: [Int]) {
            bodies[index].dotted = true
            let body = bodies[index]
            let dot = PlacementSpread.Outline.circle(dotRadius * body.scale)
            let spot = clears(index, at: body.laid, outline: dot, near: near, ignoringFocus: false)
                ? body.laid : push(index, outline: dot, near: near) ?? body.laid
            bodies[index].centre = spot
            bodies[index].outline = dot
            if spot != body.laid { moved.append(index) }
        }

        /// The turns a push tries after straight away from the focus: 30°,
        /// 60° and 90° either way (literals: no transcendental function).
        private static let turns: [(cos: Double, sin: Double)] = [
            (1, 0), (0.866025, 0.5), (0.866025, -0.5), (0.5, 0.866025), (0.5, -0.866025), (0, 1), (0, -1),
        ]

        /// The rays `index` may be pushed along: straight away from the
        /// focus's centre first, then turned (`turns`).
        private func rays(of index: Int) -> [Vector] {
            let away = bodies[index].seat - bodies[focus].centre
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
                    let spot = body.seat + ray * distance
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
            bodies[index].outline = PlacementLens.scaled(bodies[index].full, by: share)
            // A satellite grew in place: it pushes as a moved one does.
            if centre != bodies[index].laid || bodies[index].isSatellite { moved.append(index) }
        }

        /// The settled bodies a push of `index` may reach: within its reach
        /// and both their extents.
        private func neighbours(of index: Int) -> [Int] {
            let body = bodies[index]
            let range = rules.reach * body.scale + Self.extent(body.laidOutline)
                + Self.extent(bodies[focus].outline) + rules.dotClearance
            return settled.filter { other in
                (bodies[other].centre - body.seat).length <= range + Self.extent(bodies[other].outline)
            }
        }

        /// Whether `index`, where it was laid, comes nearer `other` (which
        /// moved or grew) than the pair's rule allows — or inside the
        /// focus's grid (#2982, #2994, `keptOut(_:at:outline:)`).
        private func conflicts(_ index: Int, with other: Int) -> Bool {
            let body = bodies[index], there = bodies[other]
            let gap = PlacementSpread.gap(body.outline, at: body.laid.cg, there.outline, at: there.centre.cg)
            if other == focus, keptOut(index, at: body.laid, outline: body.outline) { return true }
            let had = PlacementSpread.gap(body.laidOutline, at: body.laid.cg, there.laidOutline, at: there.laid.cg)
            return gap < min(rule(index, other), had) - 1e-9
        }

        /// The gap the pair `index`, `other` keeps when `index` moves: the
        /// focus's `gap` (past its grid with satellites, `keptOut`); a
        /// satellite's, its grid's (#2994); else the pair's rule, or what it
        /// had if less.
        private func required(_ index: Int, from other: Int) -> Double {
            // A satellite's cell keeps the crown's gap from the focus
            // (#2994), at its scale.
            if other == focus, bodies[index].isSatellite { return min(rules.gap, crownGap) * bodies[focus].scale }
            let rule = rule(index, other)
            guard other != focus else { return rule }
            let body = bodies[index], there = bodies[other]
            // Two satellites in the grid (#2982, #2994): where they were
            // laid says nothing of where they sit; its cells keep the
            // crown's gap at the focus's scale.
            if body.isSatellite, there.isSatellite { return crownGap * bodies[focus].scale - 1e-6 }
            let had = PlacementSpread.gap(body.laidOutline, at: body.laid.cg, there.laidOutline, at: there.laid.cg)
            return min(rule, had)
        }

        /// Whether `index` at `centre` at `outline` comes inside the focus's
        /// grid (#2982, #2994): with satellites drawn, a face that is none
        /// of them and no dot keeps `keepOut` off the grid's room (the
        /// heard face and a cell on each side).
        private func keptOut(_ index: Int, at centre: Vector, outline: PlacementSpread.Outline) -> Bool {
            let body = bodies[index]
            guard let keepOut, let room = grid?.room, !body.isSatellite, !body.isDot, !body.dotted else {
                return false
            }
            let box = PlacementSpread.Outline(
                halfWidth: Double(room.width) / 2, halfHeight: Double(room.height) / 2, corner: 0
            )
            let gap = PlacementSpread.gap(outline, at: centre.cg, box, at: CGVector(dx: room.midX, dy: room.midY))
            return gap < keepOut * body.scale - 1e-9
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
        /// stays on the free map if it stood there.
        private func clears(
            _ index: Int, at centre: Vector, outline: PlacementSpread.Outline, near: [Int], ignoringFocus: Bool
        ) -> Bool {
            refusal(index, at: centre, outline: outline, near: near, ignoringFocus: ignoringFocus) == nil
        }

        /// What a spot does not clear, for the crown's log (#2982, r22).
        enum Refusal {
            case edge, chrome, globe, body(Int), dot(String)
        }

        /// `refusal` in a word: `edge`, `map` (off the free map, the globe's
        /// disc), `chrome`, `heard`, another face's id, `dot:` and a
        /// flower's. Never a glyph's name (OwnedSymbolGuard).
        private func word(_ refusal: Refusal?) -> String {
            switch refusal {
            case nil: "-"
            case .edge: "edge"
            case .chrome: "chrome"
            case .globe: "map"
            case .body(let other): other == focus ? "heard" : ids[other]
            case .dot(let flower): "dot:" + flower
            }
        }

        /// What `index` at `centre` at `outline` would not clear (`clears`).
        /// Nil: it clears.
        private func refusal(
            _ index: Int, at centre: Vector, outline: PlacementSpread.Outline, near: [Int], ignoringFocus: Bool
        ) -> Refusal? {
            let body = bodies[index]
            // A satellite stands wholly on the free map, off the chrome
            // (#2982, r22), wherever it was laid.
            if body.onFreeMap || body.isSatellite, let freeArea,
               !PlacementLens.onFreeMap(outline, at: centre, in: freeArea, margin: 0) {
                return .edge
            }
            let point = CGPoint(x: centre.x, y: centre.y)
            if body.isSatellite, !PlacementProjection.clears(seatObstacles, outline, at: point) { return .chrome }
            if body.onGlobe, let disc, !disc.contains(outline, at: point) { return .globe }
            if !ignoringFocus, keptOut(index, at: centre, outline: outline) { return .body(focus) }
            for other in near where !(ignoringFocus && other == focus) {
                let there = bodies[other]
                let gap = PlacementSpread.gap(outline, at: centre.cg, there.outline, at: there.centre.cg)
                if gap < required(index, from: other) - 1e-9 { return .body(other) }
            }
            // A satellite's seat never moves (#2994): it covers a dot.
            for dot in dots where !body.isSatellite {
                let gap = PlacementSpread.dotGap(outline, at: (centre - dot.centre).cg, dot: dot.radius)
                if gap < required(index, from: dot) - 1e-9 { return .dot(dot.flower) }
            }
            return nil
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
                clears(index, at: body.seat + ray * distance, outline: outline, near: near, ignoringFocus: false)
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
                    return (body.seat + ray * high, high)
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
                clears(index, at: body.seat, outline: PlacementLens.scaled(body.full, by: share), near: near,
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
        /// and first, so it draws on top, then the satellites (#2982) at
        /// theirs; `undisplaced`, where each moved one was laid; the
        /// satellites' shifts into the crown and their tethers (#2982).
        func layout(
            from layout: PlacementLayout, config: PlacementConfig, places: [String: Place]
        ) -> PlacementLayout {
            var entries = layout.entries
            var undisplaced: [String: CGVector] = [:]
            var shifts: [String: CGVector] = [:]
            var tethers: Set<String> = []
            for (number, body) in bodies.enumerated() {
                let entry = entries[body.index]
                let offset = (body.centre - body.anchor).cg
                if body.centre != body.laid { undisplaced[entry.id] = entry.offset }
                if number == focus {
                    entries[body.index] = PlacementEntry(id: entry.id, tier: .topFirst, offset: offset)
                    // Drifted (`-map-free-nav`): its true point shows as a
                    // satellite's does, unless a flower tethers it already.
                    if config.heardDrift != nil, body.flower == nil,
                       (body.centre - body.anchor).length > config.satelliteTetherShift * body.scale {
                        tethers.insert(entry.id)
                    }
                    continue
                }
                if body.isSatellite {
                    // In the crown (#2982): drawn past the threshold from
                    // its true point, that point shows — unless a flower
                    // tethers it already.
                    let shift = body.centre - body.laid
                    if shift.length > 0.5 { shifts[entry.id] = shift.cg }
                    if shift.length > config.satelliteTetherShift * body.scale, body.flower == nil {
                        tethers.insert(entry.id)
                    }
                    // The crown's one size (#2994): drawn at its own scale,
                    // its diameter brings it to the focus's.
                    let crownScale = bodies[focus].scale / max(body.scale, 1e-9)
                    entries[body.index] = PlacementEntry(
                        id: entry.id, tier: PlacementLens.satelliteTier(entry.tier), offset: offset,
                        diameter: config.satelliteDiameter * body.share * crownScale
                    )
                    continue
                }
                if body.dotted {
                    entries[body.index] = PlacementEntry(id: entry.id, tier: .dot, offset: offset)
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
            let satellites = Set(bodies.filter(\.isSatellite).map { layout.entries[$0.index].id })
            entries = [first] + entries.filter { satellites.contains($0.id) }
                + entries.filter { !satellites.contains($0.id) }
            var result = PlacementLayout(
                entries: entries, region: layout.region, considered: layout.considered, groups: layout.groups
            )
            result.spreadMemory = layout.spreadMemory
            result.flowers = layout.flowers
            result.undisplaced = undisplaced
            result.crownShifts = shifts
            result.tethers = tethers
            result.crown = outcome
            result.crown.heard = layout.entries[bodies[focus].index].id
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
