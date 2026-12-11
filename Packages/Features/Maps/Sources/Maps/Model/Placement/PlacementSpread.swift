import CoreGraphics
import CoreLocation
import Foundation

/// A city's hidden posts spread around its face at region zoom (#2822,
/// `-map-spread-hidden`).
///
/// At region zoom a city is a few points wide: its top face takes them, and
/// nearly every other post of it ends hidden (`PlacementPass`, step 4) while
/// the map around is empty. A face whose group (#2794) hides posts lays some
/// of them out around it, in FREE room only:
///
/// - **Hidden posts only:** the face's own group, in its priority order —
///   no fetch, no post from another place.
/// - **A honeycomb (the owner's rosette):** every satellite one size, on a
///   hexagonal lattice round the face, `gap` apart, each ring nested in the
///   hollows of the one inside. The face keeps its size and takes the
///   lattice's core (one cell, seven or nineteen: `Honeycomb`), so the first
///   ring closes on it at the same gap. The cells fill a circle at a time,
///   nearest first, each clockwise from the top, and the outer ring loses
///   its corners: the honeycomb grows round. At most `maxRings`.
/// - **On the pass's collision grid:** never over another face, and never
///   moving one: satellites are placed after every other.
/// - **Never** farther than `reach` from the face's true point, nearer
///   another place's posts than its own, across the face's country's border
///   or on the sea (`land`), or under the chrome (`freeArea`). A refused cell
///   stays empty; the ring goes on past it.
/// - **With the zoom:** `allowance` shrinks as the map zooms in and is 0 at
///   about a city's zoom — from there the layout is exactly the pass's. A
///   spread face keeps its id, so the faces' springs glide it to its true
///   point when the pass places it there.
///
/// Pure and deterministic, as the pass is: arithmetic and square roots only
/// (no `atan2`: the clockwise order is a pseudo-angle), ties on order.
struct PlacementSpread: Sendable {
    /// How much room the zoom allows, 0…1 (`allowance(zoom:)`). 0 spreads
    /// nothing.
    let allowance: Double
    /// The farthest a spread face's centre stands from its anchor's true
    /// point, in the anchor face's diameters, at full allowance.
    var reachFactor: Double = 2.5
    /// The satellites' size the lattice aims at, in points: the core the
    /// face takes is the one whose satellites come nearest it (owner,
    /// 2026-12-10: the face keeps its size; the satellites mostly the size
    /// of a face shown by default). Nil: the large tier's, that default.
    var satelliteDiameter: Double?
    /// The gap between two satellites, and between the face and its first
    /// ring, in points: nearly touching. Four, so a media's rounded square
    /// still clears its diagonal neighbours.
    var gap: Double = 4
    /// The most satellite rings round one face: two, eighteen satellites at
    /// most (the owner 2026-12-10: fewer, at a face's default size).
    var maxRings: Int = 2
    /// What the last shown layout spread (`Memory`): the next pass keeps it.
    var memory = Memory.empty
    /// Where on the screen a spread face may stand: the free map, off the
    /// bars, the row and the sheets. Nil: anywhere.
    var freeArea: CGRect?
    /// The land under a face: a test of whether a coordinate stands in the
    /// same country as `anchor`; nil when the anchor is on the sea (it
    /// spreads nothing). Nil: no land test.
    var land: (@Sendable (_ anchor: CLLocationCoordinate2D) -> (@Sendable (CLLocationCoordinate2D) -> Bool)?)?

    /// What a layout spread (#2822, the owner 2026-12-10: snapped steps move
    /// through the honeycomb, and it moves as little as it can): where each
    /// spread post stood — its offset from its own point, which a pan keeps
    /// — and the face it stood round. The next pass keeps a satellite on its
    /// cell, whatever the top three became; a focused satellite grows where
    /// it stood.
    struct Memory: Sendable, Equatable {
        var offsets: [String: CGVector] = [:]
        /// The face each spread post stood round.
        var faceOf: [String: String] = [:]
        /// Each spread face's honeycomb as it was laid (`Comb`).
        var combs: [String: Comb] = [:]

        static let empty = Memory()
    }

    /// A honeycomb as it was laid, pinned to the map (#2822, the owner
    /// 2026-12-11: the selected honeycomb comes first and stays still):
    /// while the focus is its face or one of its satellites, the pass lays
    /// it out from this, before every other marker — the same satellites on
    /// the same cells, whatever else moves (`PlacementPass.placeFrozen`).
    struct Comb: Sendable, Equatable {
        /// The face's centre.
        var centre: MapPoint
        /// Every cell, the fill's and the push's.
        var cells: [MapPoint]
        /// Each satellite's home: a cell's index.
        var homes: [String: Int]
        /// The satellites, in their spread order.
        var order: [String]
        /// The map's scale where it was laid: screen points per map point.
        var scale: Double
        /// The zoom's allowance where it was laid.
        var allowance: Double
        /// Its face's outline where it was laid, in points: a face grown
        /// past it moves the satellites out by the difference (#2829).
        var face: Outline
    }

    /// How far the allowance may drop under a frozen honeycomb's before the
    /// pass lays it again (#2829): about a zoom level between zoom 6 and 10.
    static let frozenAllowanceSlack = 0.25

    /// The map scales, over a frozen honeycomb's, through which it keeps its
    /// size on the screen (#2829): about half a zoom level either way. Past
    /// them the pass lays it again — zoomed out, places far apart come
    /// together on the screen, and honeycombs held at their size would pile
    /// on each other (the owner 2026-12-11).
    static let frozenScales = (1 / 1.5)...1.5

    /// Whether a honeycomb laid at `comb.allowance` still holds: the zoom
    /// has not taken a quarter of the allowance away since.
    func holds(_ comb: Comb) -> Bool {
        allowance > 0 && maxRings > 0 && allowance >= comb.allowance - Self.frozenAllowanceSlack
    }

    /// The honeycomb the focus (the top three's first) is in — as its face,
    /// or one of its satellites — when the last layout laid one: it holds,
    /// first.
    func frozen(topIDs: [String]) -> (face: String, comb: Comb)? {
        guard let focus = topIDs.first else { return nil }
        if let comb = memory.combs[focus] { return holds(comb) ? (focus, comb) : nil }
        guard let face = memory.faceOf[focus], let comb = memory.combs[face], comb.homes[focus] != nil,
              holds(comb) else { return nil }
        return (face, comb)
    }

    /// The top three's posts that stood as satellites in the last layout
    /// (`memory`): the pass leaves them to the spread, which keeps them where
    /// they stood — the focused one (the first) at its top size, the others
    /// back to a satellite's. None when the spread has no room.
    func held(topIDs: [String]) -> [String] {
        guard allowance > 0, maxRings > 0 else { return [] }
        return topIDs.prefix(PlacementTier.tops.count).filter { memory.offsets[$0] != nil }
    }

    /// The face a focused satellite stood round: it leaves the three while
    /// the focus is on its satellite, and shrinks to a face's size in place
    /// (the owner 2026-12-10: "l'ancien ne rétrécit pas").
    func demoted(topIDs: [String]) -> String? {
        guard let focus = topIDs.first, held(topIDs: topIDs).contains(focus) else { return nil }
        return memory.faceOf[focus]
    }

    /// The zoom at and under which the spread has all its room: a region.
    static let fullZoom = 6.0
    /// The zoom at and past which it has none: about a city, where its posts
    /// no longer collapse under one face.
    static let noneZoom = 10.0

    /// The allowance at `zoom`: 1 at a region, 0 at a city, linear between.
    static func allowance(zoom: Double, full: Double = fullZoom, none: Double = noneZoom) -> Double {
        guard zoom.isFinite, none > full else { return 0 }
        return min(max((none - zoom) / (none - full), 0), 1)
    }

    // MARK: - The honeycomb

    /// A face's outline for the lattice: a rounded rectangle (a circle is
    /// one whose corner is its half side).
    struct Outline: Sendable, Equatable {
        let halfWidth: Double
        let halfHeight: Double
        let corner: Double

        /// How far a satellite of `radius` at `offset` from the face's
        /// centre stands clear of it: negative, an overlap.
        func clearance(of offset: CGVector, radius: Double) -> Double {
            PlacementShape.roundedBoxDistance(
                dx: offset.dx, dy: offset.dy, halfWidth: halfWidth, halfHeight: halfHeight, corner: corner
            ) - radius
        }
    }

    /// The lattice round one face: its cells `pitch` apart, the face on the
    /// cells of hexagonal rings 0…`core`.
    struct Honeycomb: Sendable, Equatable {
        let pitch: Double
        let core: Int
        let gap: Double
        /// The face it was built round, half its longer side: the reach's
        /// measure, so a face that shrinks keeps its honeycomb's reach.
        var faceRadius: Double = 0

        /// A satellite's radius: neighbours `gap` apart.
        var radius: Double { (pitch - gap) / 2 }
    }

    /// A row's height over the pitch: √3 / 2, a literal.
    static let rowFactor = 0.8660254037844386

    /// The tier a satellite is filed at: a face, counted in the faces' cap.
    /// Its size is its lattice's (`PlacementEntry.diameter`).
    static let satelliteTier = PlacementTier.small

    /// The clearance the grid asks of a satellite, tested as its circle, in
    /// points: the lattice keeps its gaps; this only refuses a touch.
    static let touch = 0.5

    /// The cores a face may take: one cell, seven, nineteen, thirty-seven.
    static let cores = 0...3

    /// The lattice for a face of `outline`: of the cores it may take, the
    /// one whose satellites come nearest `satellite` in diameter (the
    /// smaller core on a tie). Nil: none fits (a face of no size).
    static func honeycomb(around outline: Outline, gap: Double, satellite: Double) -> Honeycomb? {
        var best: Honeycomb?
        for core in cores {
            guard let pitch = pitch(core: core, around: outline, gap: gap) else { continue }
            let comb = Honeycomb(
                pitch: pitch, core: core, gap: gap, faceRadius: max(outline.halfWidth, outline.halfHeight)
            )
            if let current = best, abs(2 * current.radius - satellite) <= abs(2 * comb.radius - satellite) { continue }
            best = comb
        }
        return best
    }

    /// The smallest pitch at which every cell of the ring past `core` stands
    /// `gap` clear of the face: that ring then closes on it. Bisection, so
    /// the same on every device.
    static func pitch(core: Int, around outline: Outline, gap: Double) -> Double? {
        let ring = ringCells(core + 1)
        func clear(_ pitch: Double) -> Bool {
            let radius = (pitch - gap) / 2
            return ring.allSatisfy { outline.clearance(of: offset($0, pitch: pitch), radius: radius) >= gap - 1e-9 }
        }
        guard gap >= 0, !clear(gap) else { return nil }
        var low = gap
        var high = 2 * max(outline.halfWidth, outline.halfHeight, gap) + gap
        var doublings = 0
        while !clear(high) {
            low = high
            high *= 2
            doublings += 1
            if doublings > 24 { return nil }
        }
        for _ in 0..<48 {
            let middle = (low + high) / 2
            if clear(middle) { high = middle } else { low = middle }
        }
        return high
    }

    /// How far past the outer ring's nearest cells the round outline
    /// reaches, in pitches: enough to keep an even ring's corners (a ring of
    /// two is a full hexagon round its core), short of an odd ring's.
    static let roundSlack = 0.3

    /// The satellites' offsets from the face's centre, in the order they
    /// fill: by distance, a circle of cells at a time, each clockwise from
    /// the top — so the honeycomb grows round, not hexagonal (owner,
    /// 2026-12-10). Every cell standing `gap` clear of the face, inside a
    /// circle through the nearest cells of ring `core + rings`: the outer
    /// ring loses its corners.
    static func cells(of comb: Honeycomb, around outline: Outline, rings: Int) -> [CGVector] {
        guard rings > 0 else { return [] }
        let outer = comb.core + rings
        let bound = (ringCells(outer).map { length(offset($0, pitch: comb.pitch)) }.min() ?? 0)
            + roundSlack * comb.pitch
        var cells: [(shell: Int, turn: Double, offset: CGVector)] = []
        for ring in 1...(outer + 1) {
            for cell in ringCells(ring) {
                let offset = offset(cell, pitch: comb.pitch)
                let distance = length(offset)
                guard distance <= bound + 1e-9,
                      outline.clearance(of: offset, radius: comb.radius) >= comb.gap - 1e-6 else { continue }
                // Cells of one circle share a shell: their distance in
                // thousandths of a pitch, rounded, so the last bit never
                // splits a circle.
                cells.append((Int((distance / comb.pitch * 1_000).rounded()), clockwise(offset), offset))
            }
        }
        return cells.sorted { $0.shell != $1.shell ? $0.shell < $1.shell : $0.turn < $1.turn }.map(\.offset)
    }

    /// The satellites' offsets round a face of any size (#2829): the cells
    /// of `comb`'s lattice that stand `gap` clear of `outline`, `rings`
    /// layers deep from it — a layer a lattice row, measured from the
    /// outline, so a larger face keeps as deep a honeycomb round it — filled
    /// nearest the outline first, each circle clockwise from the top. Round
    /// a face of the satellites' own size on one cell, the same cells in the
    /// same order as `cells(of:around:rings:)` for the fill's two rings.
    static func cells(of comb: Honeycomb, hugging outline: Outline, rings: Int) -> [CGVector] {
        guard rings > 0 else { return [] }
        let depth = comb.gap + comb.radius + Double(rings - 1) * comb.pitch * rowFactor + layerSlack * comb.pitch
        let reach = depth + max(outline.halfWidth, outline.halfHeight)
        let last = Int((reach / (comb.pitch * rowFactor)).rounded(.up)) + 1
        var cells: [(shell: Int, turn: Double, offset: CGVector)] = []
        for ring in 1...max(last, 1) {
            for cell in ringCells(ring) {
                let offset = offset(cell, pitch: comb.pitch)
                let away = outline.clearance(of: offset, radius: 0)
                guard away <= depth + 1e-9,
                      outline.clearance(of: offset, radius: comb.radius) >= comb.gap - 1e-6 else { continue }
                cells.append((Int((away / comb.pitch * 1_000).rounded()), clockwise(offset), offset))
            }
        }
        return cells.sorted { $0.shell != $1.shell ? $0.shell < $1.shell : $0.turn < $1.turn }.map(\.offset)
    }

    /// How far past the last layer's row the hugging honeycomb reaches, in
    /// pitches: a full row's corners in, short of the next row.
    static let layerSlack = 0.5

    private static func length(_ vector: CGVector) -> Double {
        (vector.dx * vector.dx + vector.dy * vector.dy).squareRoot()
    }

    /// The cells of hexagonal ring `ring` round the origin, in axial
    /// coordinates (6 × `ring` of them; the origin for 0).
    static func ringCells(_ ring: Int) -> [(q: Int, r: Int)] {
        guard ring > 0 else { return [(0, 0)] }
        var cells: [(q: Int, r: Int)] = []
        for q in -ring...ring {
            for r in max(-ring, -q - ring)...min(ring, -q + ring)
            where max(abs(q), abs(r), abs(q + r)) == ring {
                cells.append((q, r))
            }
        }
        return cells
    }

    /// An axial cell's offset from the origin: rows level, `pitch` apart
    /// along them, each row half a pitch along from the one above.
    static func offset(_ cell: (q: Int, r: Int), pitch: Double) -> CGVector {
        CGVector(dx: pitch * (Double(cell.q) + Double(cell.r) / 2), dy: pitch * rowFactor * Double(cell.r))
    }

    /// A direction's turn clockwise from straight up (the screen's y going
    /// down), as a pseudo-angle in 0..<4: monotonic with the true angle, no
    /// trigonometry.
    static func clockwise(_ direction: CGVector) -> Double {
        let x = direction.dx, up = -direction.dy
        let length = abs(x) + abs(up)
        guard length > 0 else { return 0 }
        if x >= 0, up > 0 { return x / length }
        if x > 0 { return 1 + -up / length }
        if up < 0 { return 2 + -x / length }
        return 3 + up / length
    }

    // MARK: - The curve

    /// A honeycomb's cells on the screen, laid on the ground (#2822, the
    /// owner 2026-12-10: curved on the globe, not flat in space): each
    /// cell's point, its satellite's radius there, and its map point.
    struct Cells: Sendable, Equatable {
        var points: [CGPoint] = []
        var radii: [Double] = []
        var maps: [MapPoint?] = []
        /// How many of the first are the fill's (the rest, for pushes).
        var inner = 0
    }

    /// The smallest a satellite gets where the ground curves away, over its
    /// size: past it, the cell is dropped.
    static let leastCurve = 0.4

    /// `offsets` (the flat lattice round `centre`, `inner` of them the
    /// fill's) laid on the ground: each taken back to the map through the
    /// camera's local inverse at the face's true point, then projected — so
    /// on a flat map the same points, on the globe (or a tilted camera) the
    /// lattice follows the ground: cells crowd towards the horizon, their
    /// satellites shrinking to stay a gap apart, and the ones past it go.
    /// Without an inverse, the flat lattice.
    static func curve(
        _ offsets: [CGVector], inner: Int, centre: CGPoint, truePoint: CGPoint, mapAnchor: MapPoint,
        comb: Honeycomb, inverse: LocalInverse?, project: (MapPoint) -> CGPoint?
    ) -> Cells {
        var points: [CGPoint?] = []
        var maps: [MapPoint?] = []
        for offset in offsets {
            guard let inverse else {
                points.append(CGPoint(x: centre.x + offset.dx, y: centre.y + offset.dy))
                maps.append(nil)
                continue
            }
            let map = inverse.mapOffset(
                dx: centre.x - truePoint.x + offset.dx, dy: centre.y - truePoint.y + offset.dy
            )
            let point = MapPoint(x: mapAnchor.x + map.dx, y: mapAnchor.y + map.dy)
            points.append(project(point))
            maps.append(point)
        }
        var cells = Cells()
        let neighbourhood = comb.pitch * 1.1
        for index in offsets.indices {
            guard let point = points[index] else { continue }
            // The nearest neighbour on the ground sizes the satellite.
            var nearest = Double.infinity
            for other in offsets.indices where other != index {
                let dx = offsets[other].dx - offsets[index].dx, dy = offsets[other].dy - offsets[index].dy
                guard dx * dx + dy * dy <= neighbourhood * neighbourhood, let there = points[other] else { continue }
                nearest = min(nearest, length(CGVector(dx: there.x - point.x, dy: there.y - point.y)))
            }
            // A flat map's round trip is not exact to the last bit: within a
            // millionth of a point, the lattice's size.
            let fitted = (nearest - comb.gap) / 2
            let radius = fitted >= comb.radius - 1e-6 ? comb.radius : fitted
            guard radius >= leastCurve * comb.radius else { continue }
            if index < inner { cells.inner += 1 }
            cells.points.append(point)
            cells.radii.append(radius)
            cells.maps.append(maps[index])
        }
        return cells
    }

    /// The camera's local projection at an anchor, inverted: screen offsets
    /// from the anchor's point back to map offsets — so a spot's land can be
    /// read. Nil when the projection is flat there (or not visible).
    struct LocalInverse: Sendable {
        let a: Double, b: Double, c: Double, d: Double

        /// From the screen points one map step east and south of the anchor
        /// project to.
        init?(at anchor: CGPoint, east: CGPoint, south: CGPoint, step: Double) {
            // The Jacobian, screen per map point, column by column.
            let jxx = (east.x - anchor.x) / step, jyx = (east.y - anchor.y) / step
            let jxy = (south.x - anchor.x) / step, jyy = (south.y - anchor.y) / step
            let determinant = jxx * jyy - jxy * jyx
            guard determinant.isFinite, abs(determinant) > 1e-12 else { return nil }
            a = jyy / determinant
            b = -jxy / determinant
            c = -jyx / determinant
            d = jxx / determinant
        }

        /// The map offset a screen offset stands for.
        func mapOffset(dx: Double, dy: Double) -> (dx: Double, dy: Double) {
            (a * dx + b * dy, c * dx + d * dy)
        }
    }

    /// The map step the local projection is measured over: about 150 m, well
    /// inside any face at a region's zoom.
    static let inverseStep = 1_024.0
}

/// The considered posts by who they belong to, bucketed on the screen
/// (#2822): whether a spot stands nearer another place's posts than its own
/// face's point, without testing every post.
struct PlacementSpreadNeighbours {
    private let cell: Double
    private var buckets: [Int64: [(point: CGPoint, owner: String)]] = [:]

    init(cell: Double = 64) {
        self.cell = max(cell, 1)
    }

    private func key(_ x: Int, _ y: Int) -> Int64 {
        (Int64(x) << 32) ^ Int64(UInt32(bitPattern: Int32(truncatingIfNeeded: y)))
    }

    /// Adds `point`, a post of the face `owner` (a face owns itself).
    mutating func insert(_ point: CGPoint, owner: String) {
        guard point.x.isFinite, point.y.isFinite else { return }
        let column = Int((point.x / cell).rounded(.down)), row = Int((point.y / cell).rounded(.down))
        buckets[key(column, row), default: []].append((point, owner))
    }

    /// Whether a post that is not `owner`'s stands nearer `spot` than
    /// `distance`.
    func hasOther(nearerThan distance: Double, to spot: CGPoint, owner: String) -> Bool {
        guard distance > 0 else { return false }
        let low = (x: Int(((spot.x - distance) / cell).rounded(.down)), y: Int(((spot.y - distance) / cell).rounded(.down)))
        let high = (x: Int(((spot.x + distance) / cell).rounded(.down)), y: Int(((spot.y + distance) / cell).rounded(.down)))
        let limit = distance * distance
        for column in low.x...high.x {
            for row in low.y...high.y {
                for neighbour in buckets[key(column, row)] ?? [] where neighbour.owner != owner {
                    let dx = neighbour.point.x - spot.x, dy = neighbour.point.y - spot.y
                    if dx * dx + dy * dy < limit { return true }
                }
            }
        }
        return false
    }
}

/// A face's honeycomb while its satellites take their cells (#2822): who
/// stands where, and the push — a satellite that lost its cell takes the next
/// one outward, and the one there the next, to a free cell (the owner
/// 2026-12-10: none vanishes, they push each other). Pure.
struct PlacementSpreadLattice {
    let cells: [CGPoint]
    let pitch: Double
    /// Whether a satellite may stand on each cell at all.
    private(set) var room: [Bool]
    private var occupant: [String?]
    private var cellOf: [String: Int] = [:]
    /// Each cell's neighbours: a pitch away.
    private let neighbours: [[Int]]

    init(cells: [CGPoint], pitch: Double, room: [Bool]) {
        self.cells = cells
        self.pitch = pitch
        self.room = room
        occupant = Array(repeating: nil, count: cells.count)
        let reach = pitch * 1.1
        neighbours = cells.indices.map { cell in
            cells.indices.filter { other in
                let dx = cells[other].x - cells[cell].x, dy = cells[other].y - cells[cell].y
                return other != cell && dx * dx + dy * dy <= reach * reach
            }
        }
    }

    func distance(of cell: Int, to point: CGPoint) -> Double {
        let dx = cells[cell].x - point.x, dy = cells[cell].y - point.y
        return (dx * dx + dy * dy).squareRoot()
    }

    func isFree(_ cell: Int) -> Bool { room[cell] && occupant[cell] == nil }

    func cell(of id: String) -> Int? { cellOf[id] }

    /// The cell nearest `point`, when it is within `limit`.
    func nearest(to point: CGPoint, within limit: Double) -> Int? {
        guard let cell = cells.indices.min(by: { (distance(of: $0, to: point), $0) < (distance(of: $1, to: point), $1) }),
              distance(of: cell, to: point) <= limit else { return nil }
        return cell
    }

    /// `id` on `cell` when it is free. False: it is not.
    mutating func take(_ cell: Int, for id: String) -> Bool {
        guard isFree(cell) else { return false }
        place(id, on: cell)
        return true
    }

    /// `id` on the free cell nearest `point` that `allowed` lets it take.
    /// False: none is.
    mutating func takeNearest(to point: CGPoint, for id: String, where allowed: (Int) -> Bool = { _ in true }) -> Bool {
        let order = cells.indices.sorted { (distance(of: $0, to: point), $0) < (distance(of: $1, to: point), $1) }
        guard let cell = order.first(where: { isFree($0) && allowed($0) }) else { return false }
        place(id, on: cell)
        return true
    }

    /// `id`, whose cell `cell` is lost, pushes outward away from `pusher`:
    /// onto the next cell that way — a free one well ahead, else any free
    /// one ahead, else the best ahead, whose satellite then pushes on. Every
    /// step goes farther from `pusher`, so it ends; with nothing ahead, the
    /// nearest free cell.
    mutating func push(_ id: String, from cell: Int, away pusher: CGPoint) {
        var mover = id
        var at = cell
        while true {
            let dx = Double(cells[at].x - pusher.x), dy = Double(cells[at].y - pusher.y)
            let length = (dx * dx + dy * dy).squareRoot()
            let unit: (x: Double, y: Double) = length > 1e-9 ? (x: dx / length, y: dy / length) : (x: 0, y: -1)
            let ahead = neighbours[at].compactMap { next -> (cell: Int, along: Double)? in
                let stepX = Double(cells[next].x - cells[at].x)
                let stepY = Double(cells[next].y - cells[at].y)
                let along: Double = stepX * unit.x + stepY * unit.y
                guard room[next], along > 0.25 * pitch else { return nil }
                return (cell: next, along: along)
            }.sorted { lhs, rhs in
                // Farthest ahead first; the lower cell on a tie.
                lhs.along != rhs.along ? lhs.along > rhs.along : lhs.cell < rhs.cell
            }
            if let free = ahead.first(where: { occupant[$0.cell] == nil && $0.along >= 0.5 * pitch })
                ?? ahead.first(where: { occupant[$0.cell] == nil }) {
                place(mover, on: free.cell)
                return
            }
            guard let next = ahead.first, let bumped = occupant[next.cell] else { break }
            cellOf[bumped] = nil
            place(mover, on: next.cell)
            mover = bumped
            at = next.cell
        }
        _ = takeNearest(to: cells[at], for: mover)
    }

    /// Lets satellites stand on more cells (`room` or'd in): the last resort
    /// of a push with nowhere left to go.
    mutating func widen(_ more: [Bool]) {
        for cell in room.indices where cell < more.count && more[cell] { room[cell] = true }
    }

    private mutating func place(_ id: String, on cell: Int) {
        if let old = cellOf[id], occupant[old] == id { occupant[old] = nil }
        occupant[cell] = id
        cellOf[id] = cell
    }
}
