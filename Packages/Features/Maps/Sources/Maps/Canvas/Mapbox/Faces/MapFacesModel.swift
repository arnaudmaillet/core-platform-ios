import CoreGraphics
import CoreLocation
import simd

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
    /// It wears a badge (#3046, `MapFaceBadgeArt`: its author, its kind or
    /// both), its cell on the GPU (`badge`) or on its way: the placement
    /// counts the badge in its footprint from then.
    var isBadged = false
    /// The heard face's speaker seats in its cut (#3046): the first of the
    /// three, its post with a sound.
    var seats = false
    /// The cut's values that follow time, not the face (`MapFaceMarkEase`).
    var markEase = MapFaceMarkEase()
    /// A text post's icon in a bubble rather than bare (#2925).
    var isBubble = false
    /// A text post's tile (#2952, `MapTextTile`): its shape and size at the
    /// first top tier — the face the map focuses — where its bubble grows
    /// into it. Nil: none (a media, or words not known yet).
    var tile: PlacementShape.Tile?
    /// The words' slot it wears (#2952; two since #2982 r26,
    /// `MapFacesTextTiles.wearers`): whose text the shader draws
    /// (`MapTextTileTexture`). Nil: none.
    var textSlot: Int?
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
    var offset: CGVector = .zero
    /// Its diameter when not its tier's: one the heard face shrank.
    var diameter: Double?
    /// The city or country it is drawn with at this scale, and that place's
    /// point, which its `anchor` then is (#3161). Nil: on its own.
    var place: String?
    var home: CLLocationCoordinate2D?
    /// Where it goes as it leaves its place's ring, from its anchor: into the
    /// dot, or a level's fold (`fold`). Nil: it shrinks where it stands.
    var foldsTo: CGVector?
    /// It left the map: it springs out, then goes.
    var isLeaving = false
    /// How its first face arrives, once (#3108): the post its author has just
    /// published. Nil: as any other.
    var landing: MapFaceLanding?
    var motion: MapFaceMotion
    /// What it shows now (stepped while it moves).
    var current: MapFaceMotion.Sample

    var isHidden: Bool { isConcealed }
    /// Where its anchor stands: its place's point, or its own (#3161).
    var drawnCoordinate: CLLocationCoordinate2D { home ?? coordinate }

    /// Whether its anchor is `centre`, or its own point for nil.
    func stands(at centre: CLLocationCoordinate2D?) -> Bool {
        guard let home, let centre else { return home == nil && centre == nil }
        return home.latitude == centre.latitude && home.longitude == centre.longitude
    }
    /// Its outline as the placement places it: its shape, its picture's
    /// aspect (#2785) and its tile (#2952).
    var placementShape: PlacementShape {
        var shape = self.shape.outline(aspect: aspect)
        shape.tile = tile
        shape.isBadged = isBadged
        shape.seats = seats
        return shape
    }
    /// What it draws now: its springs' sample.
    var drawn: MapFaceMotion.Sample { current }
    var hasPicture: Bool { cell != MapFaceInstance.noCell }
    /// Whether it shows as a face now: laid as one, its picture there.
    var showsFace: Bool { tier?.isFace == true && hasPicture }
}

/// How many records a frame's steps walk (#3128): the faces' cost, counted
/// rather than timed. It must follow the faces drawn, which are capped, never
/// the posts received. Counts nothing in a shipping build.
final class MapFaceWork: @unchecked Sendable {
    #if DEBUG || LOAD_SUITE
    // Main thread only, as the model.
    private(set) var walked = 0
    #endif

    func walk(_ records: Int) {
        #if DEBUG || LOAD_SUITE
        walked += records
        #endif
    }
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
    /// Its round badge's diameter, in its radii (#3046): the cut in its
    /// shape, the badge hanging below it. 0: none.
    let markDiameter: Double
    /// Its width over its height (#2785): a top face at its media's shape,
    /// at its square's area (`radius` is its square's); 1 everywhere else.
    let aspect: Double

    init(
        id: String, centre: CGPoint, radius: Double, isDot: Bool, tier: PlacementTier, corner: Double? = nil,
        isBare: Bool = false, markDiameter: Double = 0, aspect: Double = 1
    ) {
        self.id = id
        self.centre = centre
        self.radius = radius
        self.isDot = isDot
        self.tier = tier
        self.corner = corner ?? radius
        self.isBare = isBare
        self.markDiameter = markDiameter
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

    /// Whether it wears a badge, the round mark's cut in its shape (#3046).
    var isMarked: Bool { markDiameter > 0 }

    /// Whether its visible shape is its disc LESS the mark's cut (#2792):
    /// every badged face, its rim round the cut (#3046, `MapFaceRim`). Its
    /// halo follows the cut's arc — and so must the drop's shape there, from
    /// the first frame, or the cut snaps in when it lands (the owner on the
    /// device, 2026-12-08).
    var cutsHalo: Bool { isMarked && !isDot }

    /// Its badge's centre and radius, in points (#3046): centred below its
    /// bottom edge by `AvatarMarkCut.roundOutward` of its diameter. Nil:
    /// none, or a dot.
    var badge: (centre: CGPoint, radius: Double)? {
        guard isMarked, !isDot else { return nil }
        let diameter = markDiameter * radius
        let below = MapFaceMark.centreOffset(halfHeight: halves.height, diameter: diameter)
        return (CGPoint(x: centre.x, y: centre.y + CGFloat(below)), diameter / 2)
    }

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
    /// (#2648) or its rounded rectangle (#2785) — or its badge, which hangs
    /// below it (#3046): a tap follows the drawn shape.
    func contains(_ point: CGPoint) -> Bool {
        if let badge, Double(hypot(point.x - badge.centre.x, point.y - badge.centre.y)) <= badge.radius {
            return true
        }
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
    /// The records each frame walks (#3128).
    let work = MapFaceWork()
    /// Bottom first: what the layout left out and still springs out, then the
    /// layout from its lowest priority up.
    ///
    /// ⚠️ ONLY WHAT CAN DRAW (#3128). Every frame walks it, and the layout is
    /// capped where the posts received are not: a record with no place, once
    /// sprung out, is in `records` alone.
    private(set) var drawOrder: [String] = []
    /// The faces a transition's twin stands for: the sheets wait for it.
    private(set) var concealed: Set<String> = []
    /// The faces whose seat opens or closes, in the draw order or not.
    private var easing: Set<String> = []
    /// The faces the halo lifts over every other (#2814), bottom first:
    /// `belowHalo` under the halo's pass (a handoff's face being left, till
    /// the drop has cleared it), `aboveHalo` over it (the face wearing it,
    /// or the one the drop heads for). The scene sets them each frame.
    var lifted: (belowHalo: [String], aboveHalo: [String]) = ([], [])
    /// The heard face's move off the screen's edge (#2811): it grows away
    /// from the edge, a margin inside, and the camera stays (the owner,
    /// 2026-12-10: no second movement after a zoom out).
    private(set) var edgeShift: (id: String, shift: CGVector)?
    /// While set, every retarget springs at its response (free
    /// navigation's un-hearing, `MapFaceQuickSprings`).
    var quickSprings: MapFaceQuickSprings?
    /// Where the faces the next layout brings in spring from, off their
    /// anchor: the point of the place they come out of (#3161).
    var entrances: [String: CGVector] = [:]
    /// The face a level's fold leaves where it is (#3161).
    private var stays: String?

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
        shape: MapFaceShape = .circle, landing: MapFaceLanding? = nil
    ) -> Bool {
        if var record = records[id] {
            record.coordinate = coordinate
            record.anchor = MapFaceAnchor(record.drawnCoordinate)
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
            isLocked: isLocked, shape: shape, landing: landing, motion: MapFaceMotion(
                offset: .zero, scale: 0, opacity: 0, dot: 1, corner: corner, config: springs
            ), current: hidden
        )
        return true
    }

    /// `id` left the map: it springs out, then goes (`step`).
    mutating func remove(_ id: String, at time: Double) {
        guard var record = records[id] else { return }
        record.isLeaving = true
        record.tier = nil
        records[id] = record
        retarget(id, at: time)
        // ⚠️ STEPPED EVEN WITH NOTHING TO SPRING (#3128). A post that had no
        // place any more had sprung out already: it is where it is going,
        // `retarget` moves nothing, and only a step lets a leaver go. Kept,
        // every frame after walked it, for as long as the app ran.
        active.insert(id)
    }

    /// `id` shows the picture in `cell`, drawn at `aspect` (#2785): a top
    /// face springs to that shape with it. True when the shape changed: the
    /// placement's index then needs the new footprint.
    @discardableResult
    mutating func setPicture(
        cell: UInt32, isBare: Bool = false, aspect: MapFaceAspect = .square, for id: String, at time: Double
    ) -> Bool {
        guard let record = records[id], record.cell != cell || record.isBare != isBare
            || record.aspect != aspect else { return false }
        records[id]?.cell = cell
        records[id]?.isBare = isBare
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

    /// `id`'s badge's cell on the GPU (#3046, `MapFaceBadgeArt`): its
    /// author's avatar, its kind's glyph, or both. `noCell`: none yet.
    mutating func setBadge(_ cell: UInt32, for id: String) {
        records[id]?.badge = cell
    }

    /// `id` wears a badge (`MapFaceBadgeArt`) or none. True when it changed:
    /// the placement's footprint follows.
    @discardableResult
    mutating func setBadged(_ badged: Bool, for id: String) -> Bool {
        guard let record = records[id], record.isBadged != badged else { return false }
        records[id]?.isBadged = badged
        return true
    }

    /// The heard face's speaker seats in `id`'s cut (nil: none). The ids
    /// whose seat changed: the placement's footprint follows.
    @discardableResult
    mutating func setSeat(_ id: String?) -> [String] {
        var changed: [String] = []
        for (other, record) in records where record.seats != (other == id) {
            records[other]?.seats = other == id
            easing.insert(other)
            changed.append(other)
        }
        return changed
    }

    /// Steps the seats' opening and Reduce Motion's cross-fade to `time`.
    /// True while one still moves.
    @discardableResult
    mutating func stepMarks(at time: Double) -> Bool {
        var moving = false
        // Each once: a second look at a seat just arrived would end its clock.
        let stepped = easing.union(drawOrder)
        work.walk(stepped.count)
        for id in stepped {
            guard let record = records[id] else {
                easing.remove(id)
                continue
            }
            let seatTarget = record.seats ? 1.0 : 0.0
            let growthTarget = heardGrowth(of: record)
            let fades = reduceMotion && (record.markEase.growth != nil || growthTarget > 0)
            guard record.markEase.open != seatTarget || fades else {
                if record.markEase.time != nil { records[id]?.markEase.time = nil }
                easing.remove(id)
                continue
            }
            var ease = record.markEase
            let elapsed = ease.time.map { time - $0 } ?? 0
            // Under Reduce Motion the size jumps; the seat opens and closes
            // with the plain cross-fade, so the speaker fades in its cut on
            // the way out too (#3070).
            ease.open = MapFaceMarkEase.approach(
                ease.open, seatTarget, elapsed: elapsed,
                duration: reduceMotion ? MapFaceMarkEase.fadeDuration : MapFaceMarkEase.seatDuration
            )
            if fades {
                let shown = MapFaceMarkEase.approach(
                    ease.growth ?? 0, growthTarget, elapsed: elapsed, duration: MapFaceMarkEase.fadeDuration
                )
                ease.growth = shown == growthTarget && growthTarget == 0 ? nil : shown
            }
            ease.time = time
            records[id]?.markEase = ease
            easing.insert(id)
            moving = moving || ease.open != seatTarget || (ease.growth.map { $0 != growthTarget } ?? false)
        }
        return moving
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

    /// `ids` wear their tiles' words (#2952), each in its slot — its index;
    /// no other face does.
    mutating func setTextOwners(_ ids: [String]) {
        for (key, record) in records where record.textSlot != nil && !ids.contains(key) {
            records[key]?.textSlot = nil
        }
        for (slot, id) in ids.enumerated() where records[id] != nil && records[id]?.textSlot != slot {
            records[id]?.textSlot = slot
        }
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
        guard records[id] != nil else { return }
        records[id]?.isConcealed = concealed
        if concealed { self.concealed.insert(id) } else { self.concealed.remove(id) }
    }

    mutating func setHighlighted(_ id: String?) {
        for key in records.keys {
            let on = key == id
            if records[key]?.isHighlighted != on { records[key]?.isHighlighted = on }
        }
    }

    // MARK: - Layouts

    /// `entry` alone, now (free navigation's un-hearing): its face
    /// springs to that slot and tier; the others wait for the pass.
    mutating func apply(_ entry: PlacementEntry, at time: Double) {
        guard records[entry.id]?.isLeaving == false else { return }
        records[entry.id]?.tier = entry.tier
        records[entry.id]?.offset = entry.offset
        records[entry.id]?.diameter = entry.diameter
        records[entry.id]?.foldsTo = nil
        if !drawOrder.contains(entry.id) { drawOrder.append(entry.id) }
        retarget(entry.id, at: time)
    }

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
            records[entry.id]?.tier = entry.tier
            records[entry.id]?.offset = entry.offset
            records[entry.id]?.diameter = entry.diameter
            records[entry.id]?.foldsTo = nil
        }
        // A record with a place is in the draw order; the others have none to
        // lose, and nothing to spring to.
        for id in drawOrder where !placed.contains(id) {
            guard let tier = records[id]?.tier else { continue }
            before.updateValue(tier, forKey: id)
            records[id]?.tier = nil
            // It goes back into its city's dot (#3161).
            if records[id]?.place != nil { records[id]?.foldsTo = .zero }
        }
        var after: [String: PlacementTier?] = [:]
        for id in before.keys { after.updateValue(records[id]?.tier, forKey: id) }
        let staggered = Self.topChanges(before: before, after: after)
        for (step, id) in staggered.enumerated() {
            retarget(id, at: time, startingAt: time + Double(step) * Self.topStagger)
        }
        let changed = Set(staggered)
        for id in before.keys where !changed.contains(id) { retarget(id, at: time) }
        let laidOut = layout.entries.map(\.id).filter { placed.contains($0) }
        let rest = drawOrder.filter { !placed.contains($0) && records[$0] != nil }
        drawOrder = rest + laidOut.reversed()
        entrances.removeAll()
    }

    // MARK: - Places (#3161)

    /// `id` is drawn with `place` now, from `home`; nil: on its own, from its
    /// own point. `moved`: how far that takes its anchor on the screen — what
    /// it draws stays where it is, and what it does not draw yet will come
    /// from there. True when its anchor changed.
    @discardableResult
    mutating func regroup(
        _ id: String, place: String?, home: CLLocationCoordinate2D?, moved: CGVector?
    ) -> Bool {
        guard var record = records[id] else { return false }
        record.place = place
        let before = record.drawnCoordinate
        record.home = home
        let after = record.drawnCoordinate
        guard before.latitude != after.latitude || before.longitude != after.longitude else {
            records[id] = record
            return false
        }
        record.anchor = MapFaceAnchor(after)
        if let moved {
            let back = CGVector(dx: -moved.dx, dy: -moved.dy)
            if isOnTheMap(record) {
                record.offset = CGVector(dx: record.offset.dx + back.dx, dy: record.offset.dy + back.dy)
                record.motion.shift(by: back)
                record.current.dx += Double(back.dx)
                record.current.dy += Double(back.dy)
            } else {
                entrances[id] = back
            }
        }
        records[id] = record
        return true
    }

    /// Every face drawn shrinks away as it goes to its spot, off its anchor
    /// (none: where it stands): a level gives way to another. The face
    /// `staying`, the heard one, stays: it is of both.
    mutating func fold(at time: Double, to spots: [String: CGVector], staying: String? = nil) {
        stays = staying.flatMap { records[$0]?.isLeaving == false && drawOrder.contains($0) ? $0 : nil }
        for id in drawOrder where id != stays {
            guard let record = records[id] else { continue }
            records[id]?.foldsTo = spots[id] ?? CGVector(dx: record.current.dx, dy: record.current.dy)
            retarget(id, at: time)
            // One already on its way out goes as fast as the others: the
            // level coming waits for the last of them.
            if record.tier == nil, let response = quickSprings?.response(at: time) {
                records[id]?.motion.hurry(at: time, response: response)
            }
        }
    }

    /// Whether nothing drawn shows any more: a fold's end.
    var isFoldedAway: Bool {
        drawOrder.allSatisfy { id in
            guard id != stays, let now = records[id]?.current else { return true }
            return now.scale * largestDiameter < 4 || now.opacity < 0.02
        }
    }

    /// The next layout brings each face of a place out of its dot.
    mutating func enterFromTheirPlaces() {
        for (id, record) in records where record.place != nil && !isOnTheMap(record) { entrances[id] = .zero }
    }

    /// The fold is over: nothing is drawn but the face that stays, the
    /// leavers are gone.
    mutating func finishFold(at time: Double) {
        for id in drawOrder where id != stays {
            guard var record = records[id] else { continue }
            guard !record.isLeaving else {
                records[id] = nil
                active.remove(id)
                concealed.remove(id)
                continue
            }
            record.tier = nil
            record.foldsTo = nil
            var gone = record.current
            gone.scale = 0
            record.motion.snap(gone, at: time)
            record.current = gone
            records[id] = record
            active.remove(id)
        }
        drawOrder = stays.map { [$0] } ?? []
        stays = nil
    }

    /// Where `record` springs to now.
    func goal(of record: MapFaceRecord) -> MapFaceMotion.Sample {
        guard !record.isLeaving, record.foldsTo == nil, let tier = record.tier else {
            let now = record.current
            let to = record.foldsTo ?? CGVector(dx: now.dx, dy: now.dy)
            return (reduceMotion
                ? MapFaceMotion.Sample(dx: now.dx, dy: now.dy, scale: now.scale, opacity: 0, dot: now.dot)
                : MapFaceMotion.Sample(dx: Double(to.dx), dy: Double(to.dy), scale: 0, opacity: 1, dot: now.dot)
            ).cornered(now.corner).aspected(now.aspect)
        }
        let showsFace = tier.isFace && record.hasPicture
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
    /// sits `margin` inside `free` (#2811, the owner 2026-12-10: a face
    /// chosen at rest after a zoom out landed against the screen's edge):
    /// the least move — the face comes in, the map stays; too large to fit
    /// on an axis, it is centred on it. Nil when it already sits there.
    /// Pure.
    static func edgeShift(centre: CGPoint, halves: CGSize, free: CGRect, margin: CGFloat) -> CGVector? {
        guard halves != .zero, free.width > 0, free.height > 0 else { return nil }
        func axis(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat, _ mid: CGFloat) -> CGFloat {
            guard low <= high else { return mid - value }
            return value < low ? low - value : value > high ? high - value : 0
        }
        let dx = axis(centre.x, free.minX + halves.width + margin, free.maxX - halves.width - margin, free.midX)
        let dy = axis(centre.y, free.minY + halves.height + margin, free.maxY - halves.height - margin, free.midY)
        return dx == 0 && dy == 0 ? nil : CGVector(dx: dx, dy: dy)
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
    /// flower petal's, #2822), its tile's at the first top tier (#2952),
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
        // A face waits for its picture as a dot: it lands when it has one.
        let isFace = goal.dot == 0 && record.tier != nil && !record.isLeaving
        let landing = isFace ? record.landing : nil
        if isFace { record.landing = nil }
        if let landing {
            record.motion.snap(landing == .falls && !reduceMotion ? Self.above(goal) : Self.unseen(goal), at: time)
        } else if entering, record.tier != nil, !record.isLeaving {
            // Enter at the slot: from nothing, where it will stand — or out
            // of the place it comes from (#3161).
            let from = entrances[id] ?? CGVector(dx: goal.dx, dy: goal.dy)
            // At its shape (#2785): a top face never grows square, then turns.
            let nothing = (reduceMotion
                ? MapFaceMotion.Sample(dx: goal.dx, dy: goal.dy, scale: goal.scale, opacity: 0, dot: goal.dot)
                : MapFaceMotion.Sample(dx: Double(from.dx), dy: Double(from.dy), scale: 0, opacity: 1, dot: goal.dot)
            ).aspected(goal.aspect)
            record.motion.snap(nothing, at: time)
        } else if reduceMotion {
            // A cross-fade: the place and size jump, the look fades.
            let jump = MapFaceMotion.Sample(
                dx: goal.dx, dy: goal.dy, scale: goal.scale, opacity: record.current.opacity, dot: record.current.dot
            ).cornered(goal.corner).aspected(goal.aspect)
            record.motion.snap(jump, at: time)
        }
        record.motion.retarget(goal, at: max(time, start ?? time), response: quickSprings?.response(at: time))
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
        var sprungOut: Set<String> = []
        for id in active {
            guard var record = records[id] else { continue }
            record.current = record.motion.sample(at: time)
            if record.motion.isSettled(at: time) {
                record.current = record.motion.target
                active.remove(id)
                if record.tier == nil, record.current.scale <= 0.001 || record.current.opacity <= 0.001 {
                    sprungOut.insert(id)
                    if record.isLeaving { gone.append(id) }
                }
            }
            records[id] = record
        }
        for id in gone {
            records[id] = nil
            concealed.remove(id)
        }
        if !sprungOut.isEmpty { drawOrder.removeAll { sprungOut.contains($0) } }
        return moving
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
        work.walk(order.count)
        var aboveHalo = 0
        for (index, id) in order.enumerated() {
            if index == split { aboveHalo = out.count }
            guard let record = records[id] else { continue }
            let haloOnly = keepingHalo && record.isHidden && record.wearsHalo && isOnTheMap(record)
            guard isDrawn(record) || haloOnly else { continue }
            var face = Self.instance(of: record, size: Float(largestDiameter), corners: placement.cornerRule)
            // Its ONE round badge, drawn with it (#3046): a face above covers
            // a neighbour's badge as it covers the neighbour.
            if record.tier?.isFace == true, !haloOnly {
                face.mark = Float(markDiameter(of: record))
                face.markShare = Float(markShare(of: record))
                face.speaker = Float(speakerShare(of: record))
            }
            out.append(face)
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
        work.walk(drawOrder.count)
        return drawOrder.filter { !raised.contains($0) } + below + above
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
        if record.isBubble { flags |= MapFaceInstance.Flags.bubble }
        if let slot = record.textSlot {
            flags |= slot == 0 ? MapFaceInstance.Flags.textTile : MapFaceInstance.Flags.textTileSecond
        }
        // The corner rides in the flags' high bits (#2648): a circle's are 0.
        // At the face's drawn short side (#2949): the shaders, the author
        // mark and the halo read it there.
        let side = now.scale * Double(size) * MapFaceAspect.shortShare(of: now.aspect)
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
            offset: SIMD2(Float(now.dx), Float(now.dy)), scale: Float(now.scale), size: size,
            alpha: Float(now.opacity), dot: Float(now.dot), cell: record.cell,
            // A text post's tile loses its badge as it grows (#2952): its
            // words say what it is (`markShare(of:)`).
            badge: record.badge,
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
        let outline = outline(of: now)
        let scale = anchor.scale
        return MapFaceSlot(
            id: id, centre: CGPoint(x: anchor.point.x + now.dx, y: anchor.point.y + now.dy),
            radius: outline.radius * scale, isDot: now.dot >= 0.5, tier: tier,
            corner: outline.corner * scale, isBare: record.isBare,
            markDiameter: outline.radius > 0 ? markDiameter(of: record) / outline.radius : 0,
            aspect: outline.aspect
        )
    }

    /// What `sample` draws, in points: its radius (half its square's side),
    /// its corner — a rounded square's turning to the dot's circle as it
    /// fades to one (#2648) — and its aspect (#2785). A circle's corner is
    /// its radius; a rectangle's is measured on its short side, whose tile
    /// it wears. The corner is the one its size draws (#2949).
    func outline(of sample: MapFaceMotion.Sample) -> MapFaceOutline {
        let radius = sample.scale * largestDiameter / 2
        let short = radius * MapFaceAspect.shortShare(of: sample.aspect)
        guard sample.corner != 1 else { return MapFaceOutline(radius: radius, corner: short, aspect: sample.aspect) }
        let corner = placement.cornerRule.corner(sample.corner, side: 2 * short)
        return MapFaceOutline(
            radius: radius, corner: short * (corner * (1 - sample.dot) + sample.dot), aspect: sample.aspect
        )
    }
}
