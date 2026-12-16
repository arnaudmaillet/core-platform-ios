import CoreGraphics
import CoreLocation
import simd

/// A face's shape as drawn: its width over its height (1 the square) and its
/// corner over its radius (1 the circle) — `MapFaceMotion.Sample`'s.
struct MapFaceVisualShape: Equatable {
    var aspect: Double
    var corner: Double

    /// From `from` toward `to` by `weight` (0…1); the aspect through its
    /// logarithm, so 4:5 and 5:4 are as far from the square.
    static func mix(_ from: MapFaceVisualShape, _ to: MapFaceVisualShape, weight: Double) -> MapFaceVisualShape {
        let weight = min(max(weight, 0), 1)
        let aspect = exp(log(max(from.aspect, 0.01)) * (1 - weight) + log(max(to.aspect, 0.01)) * weight)
        return MapFaceVisualShape(aspect: aspect, corner: from.corner + (to.corner - from.corner) * weight)
    }

    /// Whether `other` is this shape, near enough that no one would see
    /// the difference.
    func isNear(_ other: MapFaceVisualShape) -> Bool {
        abs(aspect - other.aspect) < 0.01 && abs(corner - other.corner) < 0.01
    }
}

/// One identity on the faces layer (#2628): where it stands, how much it
/// matters, its pictures, its place in the last layout and its springs.
struct MapFaceRecord {
    let id: String
    var coordinate: CLLocationCoordinate2D
    var anchor: MapFaceAnchor
    var priority: PlacementPriority
    var isLocked: Bool
    /// The picture's atlas cell once it is on the GPU (`noCell` until then):
    /// a face waits as a dot for its picture.
    var cell: UInt32 = MapFaceInstance.noCell
    var badge: UInt32 = MapFaceInstance.noCell
    /// Its picture goes bare: an icon on the blurred map, no rim
    /// (`MapFacePicture.isBare`, #2756).
    var isBare = false
    /// Its rim runs round its mark's cut (`MapFaceRim.rimFollowsCut`, #2792).
    var rimFollowsCut = false
    /// Its author's avatar on the GPU (#2925,
    /// `MapFaceAuthorMark`): `noCell`, no mark. A text post's icon in a
    /// bubble rather than bare.
    var authorCell: UInt32 = MapFaceInstance.noCell
    var isBubble = false
    /// A text post's tile (#2952, `MapTextTile`): its shape and size at the
    /// first top tier — the face the map focuses — where its bubble grows
    /// into it. Nil: none (a media, or words not known yet).
    var tile: PlacementShape.Tile?
    /// It wears the tile's words (#2952): the one face whose text the
    /// shader draws (`MapTextTileTexture`).
    var wearsText = false
    /// Its sprite sheet on the GPU, packed (`MapFaceSheetCode`), and its
    /// frames per second: drawn only while it is one of the top three
    /// (#2637). `noCell`: none.
    var sheet: UInt32 = MapFaceInstance.noCell
    var sheetRate: Float = 0
    /// The heard face (#2769): its clip's live picture in place of its
    /// sheet, once a frame is decoded. The largest of the three: the halo
    /// round its outline, whatever its post (the owner, 2026-12-07). Both
    /// drawn only while it is one of the top three.
    var isLive = false
    var wearsHalo = false
    /// Its outline (#2648): a media post's rounded square, from the model;
    /// else the circle.
    var shape: MapFaceShape = .circle
    /// Its picture's shape (#2785): what a top face takes, and what its
    /// atlas cell and sheet are drawn at. Square until a picture shows: a
    /// face waits for it as a dot, so it never shows square, then turns.
    var aspect: MapFaceAspect = .square
    /// A transition's twin flies in its place.
    var isConcealed = false
    var isHighlighted = false
    /// Its place in the last layout; nil when the layout left it out.
    var tier: PlacementTier?
    /// The largest tier it may take this visit (#2938): the placement's
    /// `PlacementCandidate.ceiling`.
    var ceiling: PlacementTier = .large
    /// Its post's age is not known yet (#2938): it waits as a dot, as for
    /// its picture, so it never shows at a size its age then takes back.
    /// One of the three shows: its size is its rank's.
    var awaitsAge = false
    var offset: CGVector = .zero
    /// Its diameter when not its tier's: a spread satellite's (#2822).
    var diameter: Double?
    /// It left the map: it springs out, then goes.
    var isLeaving = false
    var motion: MapFaceMotion
    /// What it shows now (stepped while it moves).
    var current: MapFaceMotion.Sample
    /// A visual scale over what its springs draw (#2931, the swipe
    /// scrubbing the step): its size. 1: none.
    var visualScale = 1.0
    /// A visual shape over what its springs draw (#2931): the aspect and
    /// corner a scrubbed face morphs toward with the slide, so a face that
    /// will stand as a 4:5 rectangle turns into one as it grows. Nil: none.
    var visualShape: MapFaceVisualShape?
    /// A visual offset over its springs' (#2931): the scrubbed face moves
    /// toward its place after the step with the slide. Zero: none.
    var visualOffset: CGVector = .zero

    var isHidden: Bool { isConcealed }
    /// Its outline as the placement places it: its shape, its picture's
    /// aspect (#2785) and its tile (#2952).
    var placementShape: PlacementShape {
        var shape = self.shape.outline(aspect: aspect)
        shape.tile = tile
        return shape
    }
    /// What it draws now: its springs' sample, under the scrub's shape.
    var drawn: MapFaceMotion.Sample {
        var drawn = current
        if let shape = visualShape { drawn = drawn.aspected(shape.aspect).cornered(shape.corner) }
        drawn.dx += Double(visualOffset.dx)
        drawn.dy += Double(visualOffset.dy)
        return drawn
    }
    var hasPicture: Bool { cell != MapFaceInstance.noCell }
}

/// Where a face or dot is on screen now: what a tap, VoiceOver and the hero
/// read (the layout model).
struct MapFaceSlot: Equatable {
    let id: String
    /// Its centre, in the map view's points.
    let centre: CGPoint
    /// Its drawn radius, in points: half its side.
    let radius: Double
    let isDot: Bool
    let tier: PlacementTier
    /// Its drawn corner, in points (#2648): its radius for a circle, less
    /// for a rounded square.
    let corner: Double
    /// Whether it floats bare, no rim (`MapFaceRim`, #2792).
    let isBare: Bool
    /// Whether it wears a badge, the mark's cut in its shape (#2756).
    let isMarked: Bool
    /// Whether its rim runs round the mark's cut (`MapFaceRim.rimFollowsCut`).
    let rimFollowsCut: Bool
    /// Its width over its height (#2785): a top face at its media's shape,
    /// at its square's area (`radius` is its square's); 1 everywhere else.
    let aspect: Double

    init(
        id: String, centre: CGPoint, radius: Double, isDot: Bool, tier: PlacementTier, corner: Double? = nil,
        isBare: Bool = false, isMarked: Bool = false, rimFollowsCut: Bool = false, aspect: Double = 1
    ) {
        self.id = id
        self.centre = centre
        self.radius = radius
        self.isDot = isDot
        self.tier = tier
        self.corner = corner ?? radius
        self.isBare = isBare
        self.isMarked = isMarked
        self.rimFollowsCut = rimFollowsCut
        self.aspect = aspect
    }

    /// Half its width and half its height, in points (#2785).
    var halves: (width: Double, height: Double) { MapFaceAspect.halves(radius: radius, ratio: aspect) }

    /// The radius of the largest disc it holds, where it visibly ends: its
    /// visible radius on a square face, its short side's on a rectangle —
    /// the halo's drop lands at this size, so its head never pokes out of a
    /// tall face's sides (#2785).
    var inscribedRadius: Double { inscribed(visibleRadius) }

    /// `radius` (a square's, in points) on its short side (#2785): itself on
    /// a square face.
    func inscribed(_ radius: Double) -> Double {
        aspect == 1 ? radius : radius * min(aspect, 1 / aspect).squareRoot()
    }

    /// How far its outline reaches from its centre at most, in points: its
    /// long side's half (#2785).
    var reach: Double {
        aspect == 1 ? radius : radius * max(aspect, 1 / aspect).squareRoot()
    }

    /// Whether its visible shape is its disc LESS the mark's cut (#2792): a
    /// badged face that is bare, or whose rim runs round the cut. Its halo
    /// follows the cut's arc — and so must the drop's shape there, from the
    /// first frame, or the cut snaps in when it lands (the owner on the
    /// device, 2026-12-08).
    var cutsHalo: Bool { isMarked && !isDot && (isBare || rimFollowsCut) }

    /// Where its picture or disc visibly ends, in points (#2792): its outline
    /// when it wears a rim, a rim's width inside it when it floats bare — the
    /// bare disc stops there, and so must a halo or a drop that touches it.
    var visibleRadius: Double {
        guard isBare, !isDot else { return radius }
        return max(radius - Double(MapFaceRim.width), 0)
    }

    var isCircle: Bool { corner == radius && aspect == 1 }

    /// Its outline's box: its square, or its rectangle (#2785).
    var frame: CGRect {
        let half = halves
        return CGRect(
            x: centre.x - half.width, y: centre.y - half.height, width: half.width * 2, height: half.height * 2
        )
    }

    /// Whether its outline holds `point`: its disc, its rounded square
    /// (#2648) or its rounded rectangle (#2785).
    func contains(_ point: CGPoint) -> Bool {
        guard !isCircle else { return Double(hypot(centre.x - point.x, centre.y - point.y)) <= radius }
        let half = halves
        return PlacementShape.roundedBoxDistance(
            dx: Double(point.x - centre.x), dy: Double(point.y - centre.y),
            halfWidth: half.width, halfHeight: half.height, corner: corner
        ) <= 0
    }

    /// How deep it and `other` overlap, in points (negative: the gap between
    /// them) — as circles, or as rounded squares (#2648) and rectangles
    /// (#2785): their Minkowski sum, halves and corners added.
    func overlap(with other: MapFaceSlot) -> Double {
        let dx = Double(other.centre.x - centre.x)
        let dy = Double(other.centre.y - centre.y)
        guard !isCircle || !other.isCircle else { return radius + other.radius - Double(hypot(dx, dy)) }
        let mine = halves, theirs = other.halves
        return -PlacementShape.roundedBoxDistance(
            dx: dx, dy: dy, halfWidth: mine.width + theirs.width, halfHeight: mine.height + theirs.height,
            corner: corner + other.corner
        )
    }
}

/// The faces and dots, their springs and their draw order (#2628). Pure: the
/// scene (`MapFacesScene`) feeds it the store's markers, the placement's
/// layouts and the frame's time, and draws what `instances` encodes.
///
/// - **One spring set per identity** (`MapFaceMotion`): the offset from the
///   anchor, the scale, the opacity and the face ↔ dot cross-fade.
/// - **Enter**: the scale springs 0 → 1 at its slot. **Leave**: → 0, then the
///   record goes. **Face ↔ dot**: the scale springs while the face fades to
///   the dot. A face whose picture is not on the GPU yet shows as a dot.
/// - **Reduce Motion**: offsets and scales jump, opacity and dot-ness fade.
/// - **At rest, nothing is stepped**: only `active` records are.
/// - **Drawn in priority order**: the highest last, on top.
struct MapFacesModel {
    var placement: PlacementConfig
    var springs: MapFaceSpringConfig
    var reduceMotion: Bool
    private(set) var records: [String: MapFaceRecord] = [:]
    /// Bottom first: what the layout left out, then the layout from its
    /// lowest priority up.
    private(set) var drawOrder: [String] = []
    /// The faces the halo lifts over every other (#2814), bottom first:
    /// `belowHalo` under the halo's pass (a handoff's face being left, till
    /// the drop has cleared it), `aboveHalo` over it (the face wearing it,
    /// or the one the drop heads for). The scene sets them each frame.
    var lifted: (belowHalo: [String], aboveHalo: [String]) = ([], [])
    /// The heard face's move off the screen's edge (#2811): it grows away
    /// from the edge, a margin inside, and the camera stays (the owner,
    /// 2026-12-10: no second movement after a zoom out).
    private(set) var edgeShift: (id: String, shift: CGVector)?

    /// The heard face's move off the edge changes: its springs take it (and
    /// the face it left, back to its slot). Half a point is no change.
    mutating func setEdgeShift(_ new: (id: String, shift: CGVector)?, at time: Double) {
        let old = edgeShift
        let oldShift = old?.shift ?? .zero, newShift = new?.shift ?? .zero
        guard old?.id != new?.id || abs(oldShift.dx - newShift.dx) >= 0.5 || abs(oldShift.dy - newShift.dy) >= 0.5
        else { return }
        edgeShift = new
        for id in Set([old?.id, new?.id].compactMap { $0 }) { retarget(id, at: time) }
    }
    /// The records whose springs move.
    private(set) var active: Set<String> = []
    /// The rim's width, in points: faces and dots — 1.5 and 1 since #2648
    /// (the owner's thinner borders, squares or circles; 2 and 1.5 before).
    static let rimWidth: Float = MapFaceRim.width
    static let dotRimWidth: Float = 1

    init(placement: PlacementConfig = .default, springs: MapFaceSpringConfig = .default, reduceMotion: Bool = false) {
        self.placement = placement
        self.springs = springs
        self.reduceMotion = reduceMotion
    }

    var largestDiameter: Double { placement.largeDiameter }

    // MARK: - Markers in and out

    /// Adds or moves `id`, a face of `shape` when it is new (#2648; a later
    /// change goes through `setShape`). True when it is new.
    @discardableResult
    mutating func upsert(
        id: String, coordinate: CLLocationCoordinate2D, priority: PlacementPriority, isLocked: Bool,
        shape: MapFaceShape = .circle
    ) -> Bool {
        if var record = records[id] {
            record.coordinate = coordinate
            record.anchor = MapFaceAnchor(coordinate)
            record.priority = priority
            record.isLocked = isLocked
            record.isLeaving = false
            records[id] = record
            return false
        }
        let corner = shape.outline.corner
        let hidden = MapFaceMotion.Sample(dx: 0, dy: 0, scale: 0, opacity: 0, dot: 1, corner: corner)
        records[id] = MapFaceRecord(
            id: id, coordinate: coordinate, anchor: MapFaceAnchor(coordinate), priority: priority,
            isLocked: isLocked, shape: shape, motion: MapFaceMotion(
                offset: .zero, scale: 0, opacity: 0, dot: 1, corner: corner, config: springs
            ), current: hidden
        )
        drawOrder.insert(id, at: 0)
        return true
    }

    /// `id` left the map: it springs out, then goes (`step`).
    mutating func remove(_ id: String, at time: Double) {
        guard var record = records[id] else { return }
        record.isLeaving = true
        record.tier = nil
        records[id] = record
        retarget(id, at: time)
    }

    /// `id` shows the picture in `cell`, drawn at `aspect` (#2785): a top
    /// face springs to that shape with it. True when the shape changed: the
    /// placement's index then needs the new footprint.
    @discardableResult
    mutating func setPicture(
        cell: UInt32, isBare: Bool = false, rimFollowsCut: Bool = false, aspect: MapFaceAspect = .square,
        for id: String, at time: Double
    ) -> Bool {
        guard let record = records[id], record.cell != cell || record.isBare != isBare
            || record.rimFollowsCut != rimFollowsCut || record.aspect != aspect else { return false }
        records[id]?.cell = cell
        records[id]?.isBare = isBare
        records[id]?.rimFollowsCut = rimFollowsCut
        records[id]?.aspect = aspect
        retarget(id, at: time)
        return record.aspect != aspect
    }

    /// `id` is a face of `shape` now (#2648: a group whose representative
    /// changed kind): it springs to it — or, not drawn as a face (a dot, or
    /// nothing), takes it at once, where no jump shows. True when it changed:
    /// the placement's index then needs the new footprint.
    @discardableResult
    mutating func setShape(_ shape: MapFaceShape, for id: String, at time: Double) -> Bool {
        guard var record = records[id], record.shape != shape else { return false }
        record.shape = shape
        if record.current.dot >= 0.999 || record.current.scale <= 0.001 {
            record.motion.corner.snap(to: shape.outline.corner, at: time)
            record.current = record.motion.sample(at: time)
        }
        records[id] = record
        retarget(id, at: time)
        return true
    }

    mutating func setBadge(_ cell: UInt32, for id: String) {
        records[id]?.badge = cell
    }

    /// `id`'s author mark (#2925): its avatar's cell (`noCell`: none).
    mutating func setAuthor(_ cell: UInt32, for id: String) {
        records[id]?.authorCell = cell
    }

    /// `id` may take `ceiling` at most this visit (#2938), and waits as a
    /// dot while `awaitsAge` (its post's age, which decides it, not known
    /// yet). Only while it is not drawn as a face — a dot, or nothing yet —
    /// unless `atOpening`: a face on screen never resizes for it during a
    /// visit, nor turns back into a dot. True when it changed: the placement
    /// then lays it out again.
    @discardableResult
    mutating func setCeiling(
        _ ceiling: PlacementTier, awaitsAge: Bool = false, for id: String, atOpening: Bool
    ) -> Bool {
        guard let record = records[id] else { return false }
        let drawn = record.current.scale > 0.001 && record.current.dot < 0.999
        guard atOpening || !drawn else { return false }
        let awaits = awaitsAge && !drawn
        guard record.ceiling != ceiling || record.awaitsAge != awaits else { return false }
        records[id]?.ceiling = ceiling
        records[id]?.awaitsAge = awaits
        return true
    }

    /// `id`'s icon sits in a bubble (#2925) rather than bare.
    mutating func setBubble(_ on: Bool, for id: String) {
        records[id]?.isBubble = on
    }

    /// `id`'s tile (#2952): it springs to it where it stands at the first
    /// top tier. True when it changed: the placement's index then needs the
    /// new footprint.
    @discardableResult
    mutating func setTile(_ tile: PlacementShape.Tile?, for id: String, at time: Double) -> Bool {
        guard records[id] != nil, records[id]?.tile != tile else { return false }
        records[id]?.tile = tile
        retarget(id, at: time)
        return true
    }

    /// `id` wears the tile's words (#2952); no other face does. Nil: none.
    mutating func setTextOwner(_ id: String?) {
        for (key, record) in records where record.wearsText && key != id {
            records[key]?.wearsText = false
        }
        guard let id, records[id] != nil, records[id]?.wearsText == false else { return }
        records[id]?.wearsText = true
    }

    /// `id` animates the sprite sheet `code` names at `rate` frames per
    /// second while it is a top face (`noCell`: it stands still).
    mutating func setSheet(_ code: UInt32, rate: Float, for id: String) {
        guard records[id] != nil else { return }
        records[id]?.sheet = code
        records[id]?.sheetRate = code == MapFaceInstance.noCell ? 0 : rate
    }

    /// `id` shows its live picture (#2769), if `live`; no other face does.
    mutating func setLive(_ id: String?, _ live: Bool) {
        for (key, record) in records where record.isLive && key != id {
            records[key]?.isLive = false
        }
        guard let id, records[id] != nil else { return }
        records[id]?.isLive = live
    }

    /// `id` wears the halo (#2769); no other face does. Nil: none.
    mutating func setHalo(_ id: String?) {
        for (key, record) in records where record.wearsHalo && key != id {
            records[key]?.wearsHalo = false
        }
        guard let id, records[id] != nil else { return }
        records[id]?.wearsHalo = true
    }

    mutating func setConcealed(_ concealed: Bool, for id: String) {
        records[id]?.isConcealed = concealed
    }

    mutating func setHighlighted(_ id: String?) {
        for key in records.keys {
            let on = key == id
            if records[key]?.isHighlighted != on { records[key]?.isHighlighted = on }
        }
    }

    // MARK: - Layouts

    /// A placement pass landed: every record springs to its new slot, tier or
    /// absence, and the draw order follows the layout's priority.
    ///
    /// A face joining or leaving the top three (#2637) starts its spring one
    /// frame after the one before it (`topStagger`), the leavers first: never
    /// two of them in the same frame.
    mutating func apply(_ layout: PlacementLayout, at time: Double) {
        var placed = Set<String>()
        var before: [String: PlacementTier?] = [:]
        for entry in layout.entries {
            guard records[entry.id] != nil, records[entry.id]?.isLeaving == false else { continue }
            placed.insert(entry.id)
            before.updateValue(records[entry.id]?.tier, forKey: entry.id)
            // One of the three drew it: it no longer waits for its age (#2938).
            if records[entry.id]?.tier?.isTop == true { records[entry.id]?.awaitsAge = false }
            records[entry.id]?.tier = entry.tier
            records[entry.id]?.offset = entry.offset
            records[entry.id]?.diameter = entry.diameter
        }
        for (id, record) in records where !placed.contains(id) && record.tier != nil {
            before.updateValue(record.tier, forKey: id)
            records[id]?.tier = nil
        }
        var after: [String: PlacementTier?] = [:]
        for id in before.keys { after.updateValue(records[id]?.tier, forKey: id) }
        let staggered = Self.topChanges(before: before, after: after)
        for (step, id) in staggered.enumerated() {
            retarget(id, at: time, startingAt: time + Double(step) * Self.topStagger)
        }
        let changed = Set(staggered)
        for id in records.keys where !changed.contains(id) { retarget(id, at: time) }
        let laidOut = layout.entries.map(\.id).filter { placed.contains($0) }
        let rest = drawOrder.filter { !placed.contains($0) && records[$0] != nil }
        drawOrder = rest + laidOut.reversed()
    }

    /// Where `record` springs to now.
    func goal(of record: MapFaceRecord) -> MapFaceMotion.Sample {
        guard !record.isLeaving, let tier = record.tier else {
            let now = record.current
            return (reduceMotion
                ? MapFaceMotion.Sample(dx: now.dx, dy: now.dy, scale: now.scale, opacity: 0, dot: now.dot)
                : MapFaceMotion.Sample(dx: now.dx, dy: now.dy, scale: 0, opacity: 1, dot: now.dot)
            ).cornered(now.corner).aspected(now.aspect)
        }
        let showsFace = tier.isFace && record.hasPicture && (tier.isTop || !record.awaitsAge)
        // A media among the top three takes the heard size (#2811), a text
        // post's tile its own (#2952).
        let media = record.shape == .square
        let side = showsFace ? self.diameter(of: record, at: tier) : placement.dotDiameter
        let shift = edgeShift?.id == record.id ? edgeShift?.shift ?? .zero : .zero
        return MapFaceMotion.Sample(
            dx: Double(record.offset.dx + shift.dx), dy: Double(record.offset.dy + shift.dy),
            scale: side / largestDiameter, opacity: 1, dot: showsFace ? 0 : 1
        ).cornered(corner(of: record, tier: tier, media: media && showsFace))
            .aspected(Self.aspect(of: record, tier: tier, showsFace: showsFace))
    }

    /// How far a heard face of half size `halves` round `centre` moves so it
    /// sits `margin` inside `free`: the opposite of the camera's least move
    /// (`MapSnappedCamera.nudge`) — the face comes in, the map stays. Nil
    /// when it already sits there. Pure.
    static func edgeShift(centre: CGPoint, halves: CGSize, free: CGRect, margin: CGFloat) -> CGVector? {
        MapSnappedCamera.nudge(target: centre, face: halves, free: free, margin: margin)
            .map { CGVector(dx: -$0.dx, dy: -$0.dy) }
    }

    /// `record`'s corner at `tier`, as its springs carry it: its shape's at
    /// every tier. The heard media's tighter corner (#2811) is the size's
    /// now (#2949, `MapFaceCornerRule`), read where it is drawn: a spring
    /// between two tiers never jumps it.
    func corner(of record: MapFaceRecord, tier: PlacementTier, media: Bool) -> Double {
        // A text post's tile (#2952): the tile's corner, its size's.
        if tier == .topFirst, let tile = record.tile { return tile.corner }
        return record.shape.outline.corner
    }

    /// `record`'s diameter as a face at `tier`, in points: its own (a
    /// spread satellite's, #2822), its tile's at the first top tier (#2952),
    /// a media's heard size (#2811), else the tier's.
    func diameter(of record: MapFaceRecord, at tier: PlacementTier) -> Double {
        if let own = record.diameter { return own }
        return placement.radius(of: tier, shape: record.placementShape) * 2
    }

    /// The width over the height `record` takes at `tier` (#2785): its
    /// picture's shape as one of the top three, a media face's; square
    /// anywhere else — a smaller face, a dot, a circle.
    static func aspect(of record: MapFaceRecord, tier: PlacementTier, showsFace: Bool) -> Double {
        // A text post's tile at the first top tier (#2952): its own ratio.
        if showsFace, tier == .topFirst, let tile = record.tile { return tile.aspect }
        guard showsFace, tier.isTop, record.shape == .square else { return 1 }
        return record.aspect.ratio
    }

    /// A frame, for the top three's stagger (#2637): at 120 Hz, every other
    /// frame.
    static let topStagger = 1.0 / 60

    /// The faces whose tier went into, out of or between the top tiers:
    /// the leavers first, then the newcomers, each by rank. Pure.
    static func topChanges(before: [String: PlacementTier?], after: [String: PlacementTier?]) -> [String] {
        var leaving: [(String, PlacementTier)] = []
        var joining: [(String, PlacementTier)] = []
        for (id, old) in before {
            let new = after[id].flatMap { $0 }
            guard old != new, old?.isTop == true || new?.isTop == true else { continue }
            if let new, new.isTop {
                joining.append((id, new))
            } else if let old {
                leaving.append((id, old))
            }
        }
        let order: ((String, PlacementTier), (String, PlacementTier)) -> Bool = {
            $0.1 != $1.1 ? $0.1 < $1.1 : $0.0 < $1.0
        }
        return leaving.sorted(by: order).map(\.0) + joining.sorted(by: order).map(\.0)
    }

    /// Springs `id` to its goal; its spring starts at `start` (later than
    /// `time` for a staggered top face: it holds until then).
    private mutating func retarget(_ id: String, at time: Double, startingAt start: Double? = nil) {
        guard var record = records[id] else { return }
        let goal = goal(of: record)
        guard goal != record.motion.target || !record.motion.isSettled(at: time) else { return }
        let entering = record.current.scale <= 0.001 || record.current.opacity <= 0.001
        if entering, record.tier != nil, !record.isLeaving {
            // Enter at the slot: from nothing, where it will stand.
            // At its shape (#2785): a top face never grows square, then turns.
            let from = (reduceMotion
                ? MapFaceMotion.Sample(dx: goal.dx, dy: goal.dy, scale: goal.scale, opacity: 0, dot: goal.dot)
                : MapFaceMotion.Sample(dx: goal.dx, dy: goal.dy, scale: 0, opacity: 1, dot: goal.dot)
            ).aspected(goal.aspect)
            record.motion.snap(from, at: time)
        } else if reduceMotion {
            // A cross-fade: the place and size jump, the look fades.
            let jump = MapFaceMotion.Sample(
                dx: goal.dx, dy: goal.dy, scale: goal.scale, opacity: record.current.opacity, dot: record.current.dot
            ).cornered(goal.corner).aspected(goal.aspect)
            record.motion.snap(jump, at: time)
        }
        record.motion.retarget(goal, at: max(time, start ?? time))
        record.current = record.motion.sample(at: time)
        records[id] = record
        active.insert(id)
    }

    // MARK: - Frames

    /// Steps the moving springs to `time`; settled ones rest, finished
    /// leavers go. Returns how many moved.
    @discardableResult
    mutating func step(at time: Double) -> Int {
        guard !active.isEmpty else { return 0 }
        let moving = active.count
        var gone: [String] = []
        for id in active {
            guard var record = records[id] else { continue }
            record.current = record.motion.sample(at: time)
            if record.motion.isSettled(at: time) {
                record.current = record.motion.target
                active.remove(id)
                if record.tier == nil, record.current.scale <= 0.001 || record.current.opacity <= 0.001 {
                    if record.isLeaving { gone.append(id) }
                }
            }
            records[id] = record
        }
        if !gone.isEmpty {
            let leaving = Set(gone)
            for id in gone { records[id] = nil }
            drawOrder.removeAll { leaving.contains($0) }
        }
        return moving
    }

    /// Every moving face at its goal at once, no spring (#2923's bell: the
    /// arrival's faces stand in their layout at its top and grow with the
    /// zoom in instead); finished leavers go.
    mutating func settleAll(at time: Double) {
        for id in active {
            guard var record = records[id] else { continue }
            record.motion.snap(record.motion.target, at: time)
            records[id] = record
        }
        step(at: time)
    }

    /// `id` draws at `scale` times what its springs draw (#2931), its place
    /// unchanged.
    mutating func setVisualScale(_ scale: Double, of id: String) {
        guard records[id] != nil, records[id]?.visualScale != scale else { return }
        records[id]?.visualScale = scale
    }

    /// `id` draws at `shape`'s aspect and corner (#2931); nil, its springs'.
    mutating func setVisualShape(_ shape: MapFaceVisualShape?, of id: String) {
        guard records[id] != nil, records[id]?.visualShape != shape else { return }
        records[id]?.visualShape = shape
    }

    /// `id` draws `offset` away from its springs' place (#2931).
    mutating func setVisualOffset(_ offset: CGVector, of id: String) {
        guard records[id] != nil, records[id]?.visualOffset != offset else { return }
        records[id]?.visualOffset = offset
    }

    /// The scrubbed step committed (#2931): `id`'s springs take over from
    /// what it draws now — size, shape and place — and the visual layers
    /// go, so the layout after the step springs on from there, unseen.
    mutating func bakeVisual(of id: String, at time: Double) {
        guard var record = records[id] else { return }
        var drawn = record.drawn
        drawn.scale *= record.visualScale
        record.motion.snap(drawn, at: time)
        record.current = record.motion.sample(at: time)
        record.visualScale = 1
        record.visualShape = nil
        record.visualOffset = .zero
        records[id] = record
        active.insert(id)
    }

    /// Whether `record` draws anything now.
    func isDrawn(_ record: MapFaceRecord) -> Bool {
        !record.isHidden && isOnTheMap(record)
    }

    /// Big and opaque enough to draw, hidden or not.
    private func isOnTheMap(_ record: MapFaceRecord) -> Bool {
        record.current.scale * largestDiameter > 0.1 && record.current.opacity > 0.002
    }

    /// The GPU's instances, in draw order (the highest priority last). With
    /// `keepingHalo`, a hidden face that wears the halo stays in, flagged
    /// hidden: the shader draws its halo alone while it fades out (#2773).
    func instances(keepingHalo: Bool = false) -> [MapFaceInstance] {
        layeredInstances(keepingHalo: keepingHalo).instances
    }

    /// The instances in draw order with the lifted faces last (#2814), and
    /// where the faces above the halo begin: the halo's pass is drawn
    /// between `instances[..<aboveHalo]` and the rest.
    func layeredInstances(keepingHalo: Bool = false) -> (instances: [MapFaceInstance], aboveHalo: Int) {
        var out: [MapFaceInstance] = []
        out.reserveCapacity(drawOrder.count)
        let order = layeredOrder
        let split = order.count - liftedAbove.count
        var aboveHalo = 0
        for (index, id) in order.enumerated() {
            if index == split { aboveHalo = out.count }
            guard let record = records[id] else { continue }
            let haloOnly = keepingHalo && record.isHidden && record.wearsHalo && isOnTheMap(record)
            guard isDrawn(record) || haloOnly else { continue }
            let face = Self.instance(of: record, size: Float(largestDiameter), corners: placement.cornerRule)
            out.append(face)
            // Its author's mark, right after it (#2925); never on the heard
            // face, whose pill names its author already — fading out as a
            // face grows into the heard look, back as it shrinks (#2952).
            if record.tier?.isFace == true, !haloOnly,
               let mark = MapFaceAuthorMark.instance(for: face, cell: record.authorCell, share: markShare(of: record)) {
                out.append(mark)
            }
        }
        if split == order.count { aboveHalo = out.count }
        return (out, aboveHalo)
    }

    /// The faces above the halo that are on the map now.
    private var liftedAbove: [String] { lifted.aboveHalo.filter { records[$0] != nil } }

    /// Bottom first: every face in its priority place, then those lifted
    /// under the halo, then those over it (#2814).
    var layeredOrder: [String] {
        let above = liftedAbove
        let below = lifted.belowHalo.filter { records[$0] != nil && !above.contains($0) }
        let raised = Set(above + below)
        return drawOrder.filter { !raised.contains($0) } + below + above
    }

    /// How much of `record`'s author mark shows, 0…1 (#2925, the owner's
    /// device check 2026-12-15 on #2952: "the avatar stays on the tile; it
    /// must fade out, the pill already shows it"): 1 − its growth into the
    /// heard look (`heardGrowth(of:)`) — none on the heard face, its pill
    /// under it naming the author; out as a face grows into the heard look,
    /// back as it shrinks out of it.
    ///
    /// ⚠️ WHAT THE FACE DRAWS, NEVER A FLAG (the owner's device check
    /// 2026-12-15 on #2952: "the avatar badge blinks at the end of the
    /// annotation's resize animation"). Gated by the halo's flag, the mark
    /// changed in one frame wherever the flag moved apart from the face's
    /// size: the swipe shrinks the heard face with the halo still on it,
    /// so its mark stayed out till the release and came back whole in one
    /// frame; a step's target wore its mark whole as it grew, the scrub's
    /// share reset at the release, and lost it in one frame as the drop
    /// landed; a heard media got it back whole as the step began. Measured
    /// on what the face draws, it follows the face whatever drives it — the
    /// finger, the springs, a step, a rewind — and whenever the halo moves.
    func markShare(of record: MapFaceRecord) -> Double {
        1 - heardGrowth(of: record)
    }

    /// How far `record` has grown into the heard look now, 0…1, by what it
    /// draws (#2952): its size from the second of the three's to the heard
    /// face's — both its shape's (`PlacementConfig.radius(of:shape:)`), so a
    /// media's heard size (#2811) and a text post's tile — and on a text
    /// bubble its widening into its tile (`MapTextTileFade.growth`, what its
    /// words fade by); the further of the two. 0 at the second's size and
    /// under, 1 at the heard face's. Pure.
    func heardGrowth(of record: MapFaceRecord) -> Double {
        let shape = record.placementShape
        let side = record.drawn.scale * record.visualScale * largestDiameter
        var growth = Self.growth(
            of: side, from: placement.radius(of: .topSecond, shape: shape) * 2,
            to: placement.radius(of: .topFirst, shape: shape) * 2
        )
        if let tile = record.tile {
            growth = max(growth, MapTextTileFade.growth(aspect: record.drawn.aspect, ratio: tile.aspect))
        }
        return growth
    }

    /// How far `side` has gone from `rest` to `heard`, 0…1; none when the
    /// heard size is not larger (a short text's tile: its shape says). Pure.
    static func growth(of side: Double, from rest: Double, to heard: Double) -> Double {
        guard heard - rest >= 1 else { return 0 }
        return min(max((side - rest) / (heard - rest), 0), 1)
    }

    /// One record's instance; its corner at its drawn size (#2949).
    static func instance(
        of record: MapFaceRecord, size: Float, corners: MapFaceCornerRule = .proportional
    ) -> MapFaceInstance {
        let split = MapFacesGeo.split(record.anchor.mercator)
        let ecef = record.anchor.ecef
        let now = record.drawn
        var flags: UInt32 = 0
        if record.isHidden { flags |= MapFaceInstance.Flags.hidden }
        if record.isHighlighted { flags |= MapFaceInstance.Flags.highlight }
        if record.isLocked { flags |= MapFaceInstance.Flags.locked }
        if record.isBare { flags |= MapFaceInstance.Flags.bare }
        if record.rimFollowsCut { flags |= MapFaceInstance.Flags.cutRim }
        if record.isBubble { flags |= MapFaceInstance.Flags.bubble }
        if record.wearsText { flags |= MapFaceInstance.Flags.textTile }
        // The corner rides in the flags' high bits (#2648): a circle's are 0.
        // At the face's drawn short side (#2949): the shaders, the author
        // mark and the halo read it there.
        let side = now.scale * record.visualScale * Double(size) * MapFaceAspect.shortShare(of: now.aspect)
        flags |= MapFaceInstance.Flags.cornerBits(corners.corner(now.corner, side: side))
        let rim = Float(now.dot) * dotRimWidth + Float(1 - now.dot) * rimWidth
        // Only a top face animates its sheet: one that left the three stands
        // still at once, whatever the scene has not let go yet.
        let animates = record.sheet != MapFaceInstance.noCell && record.tier?.isTop == true
        // The heard face's live picture and halo (#2769), a top face's only.
        if record.tier?.isTop == true {
            if record.isLive { flags |= MapFaceInstance.Flags.live }
            if record.wearsHalo { flags |= MapFaceInstance.Flags.halo }
        }
        return MapFaceInstance(
            mercHi: split.hi, mercLo: split.lo, ecef: SIMD4(Float(ecef.x), Float(ecef.y), Float(ecef.z), 0),
            offset: SIMD2(Float(now.dx), Float(now.dy)), scale: Float(now.scale * record.visualScale), size: size,
            alpha: Float(now.opacity), dot: Float(now.dot), cell: record.cell,
            // A text post's tile wears no mark (#2952): its words say what it is.
            badge: record.tile != nil && record.tier == .topFirst ? MapFaceInstance.noCell : record.badge,
            flags: flags, rim: rim, sheet: animates ? record.sheet : MapFaceInstance.noCell,
            sheetRate: animates ? record.sheetRate : 0, aspect: Float(now.aspect), content: Float(record.aspect.ratio)
        )
    }

    // MARK: - The layout model

    /// Every placed, drawn face and dot where it stands now, topmost first.
    /// `project` is the frame's projection (`MapFacesFrame.screenPoint`).
    func slots(project: (MapFaceAnchor) -> CGPoint?) -> [MapFaceSlot] {
        slots(placing: { anchor in project(anchor).map { MapFacePlaced(point: $0, scale: 1) } })
    }

    /// The same, each face at its size where it lands: smaller in the
    /// distance on a tilted camera (#2668), as the shader draws it.
    func slots(placing: (MapFaceAnchor) -> MapFacePlaced?) -> [MapFaceSlot] {
        // Topmost first, as drawn: a tap where the haloed face overlaps a
        // neighbour opens the haloed face (#2814).
        layeredOrder.reversed().compactMap { slot(of: $0, placing: placing) }
    }

    /// Face `id` where it stands now, if it is placed and drawn.
    /// `includingHidden`: a face hidden while its twin flies (#2773) still
    /// has its place — the halo fades out there (`MapFacesScene.restingHalo`).
    func slot(
        of id: String, includingHidden: Bool = false, placing: (MapFaceAnchor) -> MapFacePlaced?
    ) -> MapFaceSlot? {
        guard let record = records[id], let tier = record.tier, !record.isLeaving,
              isDrawn(record) || (includingHidden && isOnTheMap(record)),
              let anchor = placing(record.anchor) else { return nil }
        let now = record.drawn
        let outline = outline(of: now, visualScale: record.visualScale)
        let scale = anchor.scale * record.visualScale
        return MapFaceSlot(
            id: id, centre: CGPoint(x: anchor.point.x + now.dx, y: anchor.point.y + now.dy),
            radius: outline.radius * scale, isDot: now.dot >= 0.5, tier: tier,
            corner: outline.corner * scale, isBare: record.isBare,
            isMarked: record.badge != MapFaceInstance.noCell, rimFollowsCut: record.rimFollowsCut,
            aspect: outline.aspect
        )
    }

    /// What `sample` draws, in points: its radius (half its square's side),
    /// its corner — a rounded square's turning to the dot's circle as it
    /// fades to one (#2648) — and its aspect (#2785). A circle's corner is
    /// its radius; a rectangle's is measured on its short side, whose tile
    /// it wears. The corner is the one its size draws (#2949): `visualScale`
    /// is what the scrub draws over the springs (#2931); the outline stays
    /// at the springs' size, the caller scales it.
    func outline(of sample: MapFaceMotion.Sample, visualScale: Double = 1) -> MapFaceOutline {
        let radius = sample.scale * largestDiameter / 2
        let short = radius * MapFaceAspect.shortShare(of: sample.aspect)
        guard sample.corner != 1 else { return MapFaceOutline(radius: radius, corner: short, aspect: sample.aspect) }
        let corner = placement.cornerRule.corner(sample.corner, side: 2 * short * visualScale)
        return MapFaceOutline(
            radius: radius, corner: short * (corner * (1 - sample.dot) + sample.dot), aspect: sample.aspect
        )
    }

    /// The smallest radius a tap reaches, in points: a 44-point target.
    static let minimumHitRadius = 22.0

    /// The face a tap at `point` lands on: the topmost face whose disc holds
    /// it; else the nearest face or dot within a 44-point target. A dot is a
    /// post with no room for its face: its tap opens the post as a face's
    /// does (#2628, 2026-11-30), but a face beside it wins. A rounded square
    /// (#2648) is hit anywhere inside it, its corners included.
    static func hitTest(_ point: CGPoint, in slots: [MapFaceSlot]) -> String? {
        let faces = slots.filter { !$0.isDot }
        for slot in faces where slot.contains(point) {
            return slot.id
        }
        var best: (id: String, distance: Double)?
        for slot in faces {
            let away = distance(slot.centre, point)
            guard away <= max(slot.radius, minimumHitRadius) else { continue }
            if best == nil || away < (best?.distance ?? .infinity) { best = (slot.id, away) }
        }
        if let best { return best.id }
        for slot in slots where slot.isDot {
            let away = distance(slot.centre, point)
            guard away <= minimumHitRadius else { continue }
            if best == nil || away < (best?.distance ?? .infinity) { best = (slot.id, away) }
        }
        return best?.id
    }

    private static func distance(_ lhs: CGPoint, _ rhs: CGPoint) -> Double {
        Double(hypot(lhs.x - rhs.x, lhs.y - rhs.y))
    }

    /// The faces drawn by shape (#2648), as the HUD and the logs print them:
    /// `shapes=c:…,s:…` (circle, rounded square).
    var shapeCounts: [MapFaceShape: Int] {
        var counts: [MapFaceShape: Int] = [:]
        for record in records.values where isDrawn(record) && record.tier != nil && record.current.dot < 0.5 {
            counts[record.shape, default: 0] += 1
        }
        return counts
    }

    /// What the HUD counts: faces and dots drawn, and how many move.
    var counts: (faces: Int, dots: Int, moving: Int) {
        var faces = 0
        var dots = 0
        for record in records.values where isDrawn(record) && record.tier != nil {
            if record.current.dot < 0.5 { faces += 1 } else { dots += 1 }
        }
        return (faces, dots, active.count)
    }
}
