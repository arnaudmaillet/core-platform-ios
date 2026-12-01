#if DEBUG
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
    /// a face waits as a dot for its picture, as MapKit holds a bare marker.
    var cell: UInt32 = MapFaceInstance.noCell
    var badge: UInt32 = MapFaceInstance.noCell
    /// Its sprite sheet on the GPU, packed (`MapFaceSheetCode`), and its
    /// frames per second: drawn only while it is one of the top three
    /// (#2637). `noCell`: none.
    var sheet: UInt32 = MapFaceInstance.noCell
    var sheetRate: Float = 0
    /// The featured view stands on it (the spike's handover).
    var isFeatured = false
    /// A transition's twin flies in its place.
    var isConcealed = false
    var isHighlighted = false
    /// Its place in the last layout; nil when the layout left it out.
    var tier: PlacementTier?
    var offset: CGVector = .zero
    /// It left the map: it springs out, then goes.
    var isLeaving = false
    var motion: MapFaceMotion
    /// What it shows now (stepped while it moves).
    var current: MapFaceMotion.Sample

    var isHidden: Bool { isFeatured || isConcealed }
    var hasPicture: Bool { cell != MapFaceInstance.noCell }
}

/// Where a face or dot is on screen now: what a tap, VoiceOver and the hero
/// read (the layout model).
struct MapFaceSlot: Equatable {
    let id: String
    /// Its centre, in the map view's points.
    let centre: CGPoint
    /// Its drawn radius, in points.
    let radius: Double
    let isDot: Bool
    let tier: PlacementTier

    var frame: CGRect {
        CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2)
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
    /// The records whose springs move.
    private(set) var active: Set<String> = []
    /// The rim's width, in points: faces and dots.
    static let rimWidth: Float = 2
    static let dotRimWidth: Float = 1.5

    init(placement: PlacementConfig = .default, springs: MapFaceSpringConfig = .default, reduceMotion: Bool = false) {
        self.placement = placement
        self.springs = springs
        self.reduceMotion = reduceMotion
    }

    var largestDiameter: Double { placement.largeDiameter }

    // MARK: - Markers in and out

    /// Adds or moves `id`. True when it is new.
    @discardableResult
    mutating func upsert(
        id: String, coordinate: CLLocationCoordinate2D, priority: PlacementPriority, isLocked: Bool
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
        let hidden = MapFaceMotion.Sample(dx: 0, dy: 0, scale: 0, opacity: 0, dot: 1)
        records[id] = MapFaceRecord(
            id: id, coordinate: coordinate, anchor: MapFaceAnchor(coordinate), priority: priority,
            isLocked: isLocked, motion: MapFaceMotion(
                offset: .zero, scale: 0, opacity: 0, dot: 1, config: springs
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

    mutating func setPicture(cell: UInt32, for id: String, at time: Double) {
        guard records[id]?.cell != cell else { return }
        records[id]?.cell = cell
        retarget(id, at: time)
    }

    mutating func setBadge(_ cell: UInt32, for id: String) {
        records[id]?.badge = cell
    }

    /// `id` animates the sprite sheet `code` names at `rate` frames per
    /// second while it is a top face (`noCell`: it stands still).
    mutating func setSheet(_ code: UInt32, rate: Float, for id: String) {
        guard records[id] != nil else { return }
        records[id]?.sheet = code
        records[id]?.sheetRate = code == MapFaceInstance.noCell ? 0 : rate
    }

    mutating func setFeatured(_ featured: Bool, for id: String) {
        records[id]?.isFeatured = featured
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
            records[entry.id]?.tier = entry.tier
            records[entry.id]?.offset = entry.offset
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
            return reduceMotion
                ? MapFaceMotion.Sample(dx: now.dx, dy: now.dy, scale: now.scale, opacity: 0, dot: now.dot)
                : MapFaceMotion.Sample(dx: now.dx, dy: now.dy, scale: 0, opacity: 1, dot: now.dot)
        }
        let showsFace = tier.isFace && record.hasPicture
        let diameter = showsFace ? placement.radius(of: tier) * 2 : placement.dotDiameter
        return MapFaceMotion.Sample(
            dx: Double(record.offset.dx), dy: Double(record.offset.dy),
            scale: diameter / largestDiameter, opacity: 1, dot: showsFace ? 0 : 1
        )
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
            let from = reduceMotion
                ? MapFaceMotion.Sample(dx: goal.dx, dy: goal.dy, scale: goal.scale, opacity: 0, dot: goal.dot)
                : MapFaceMotion.Sample(dx: goal.dx, dy: goal.dy, scale: 0, opacity: 1, dot: goal.dot)
            record.motion.snap(from, at: time)
        } else if reduceMotion {
            // A cross-fade: the place and size jump, the look fades.
            let jump = MapFaceMotion.Sample(
                dx: goal.dx, dy: goal.dy, scale: goal.scale, opacity: record.current.opacity, dot: record.current.dot
            )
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

    /// Whether `record` draws anything now.
    func isDrawn(_ record: MapFaceRecord) -> Bool {
        !record.isHidden && record.current.scale * largestDiameter > 0.1 && record.current.opacity > 0.002
    }

    /// The GPU's instances, in draw order (the highest priority last).
    func instances() -> [MapFaceInstance] {
        var out: [MapFaceInstance] = []
        out.reserveCapacity(drawOrder.count)
        for id in drawOrder {
            guard let record = records[id], isDrawn(record) else { continue }
            out.append(Self.instance(of: record, size: Float(largestDiameter)))
        }
        return out
    }

    /// One record's instance.
    static func instance(of record: MapFaceRecord, size: Float) -> MapFaceInstance {
        let split = MapFacesGeo.split(record.anchor.mercator)
        let ecef = record.anchor.ecef
        let now = record.current
        var flags: UInt32 = 0
        if record.isHidden { flags |= MapFaceInstance.Flags.hidden }
        if record.isHighlighted { flags |= MapFaceInstance.Flags.highlight }
        if record.isLocked { flags |= MapFaceInstance.Flags.locked }
        let rim = Float(now.dot) * dotRimWidth + Float(1 - now.dot) * rimWidth
        // Only a top face animates its sheet: one that left the three stands
        // still at once, whatever the scene has not let go yet.
        let animates = record.sheet != MapFaceInstance.noCell && record.tier?.isTop == true
        return MapFaceInstance(
            mercHi: split.hi, mercLo: split.lo, ecef: SIMD4(Float(ecef.x), Float(ecef.y), Float(ecef.z), 0),
            offset: SIMD2(Float(now.dx), Float(now.dy)), scale: Float(now.scale), size: size,
            alpha: Float(now.opacity), dot: Float(now.dot), cell: record.cell, badge: record.badge,
            flags: flags, rim: rim, sheet: animates ? record.sheet : MapFaceInstance.noCell,
            sheetRate: animates ? record.sheetRate : 0
        )
    }

    // MARK: - The layout model

    /// Every placed, drawn face and dot where it stands now, topmost first.
    /// `project` is the frame's projection (`MapFacesFrame.screenPoint`).
    func slots(project: (MapFaceAnchor) -> CGPoint?) -> [MapFaceSlot] {
        var out: [MapFaceSlot] = []
        for id in drawOrder.reversed() {
            guard let record = records[id], let tier = record.tier, !record.isLeaving, isDrawn(record),
                  let anchor = project(record.anchor) else { continue }
            let now = record.current
            out.append(MapFaceSlot(
                id: id, centre: CGPoint(x: anchor.x + now.dx, y: anchor.y + now.dy),
                radius: now.scale * largestDiameter / 2, isDot: now.dot >= 0.5, tier: tier
            ))
        }
        return out
    }

    // MARK: - The featured post (#2629)

    /// Where each face stands now, for the centre pick: every placed face —
    /// the featured one too, though its view hides it — never a dot (a
    /// face still waiting for its picture is one), a leaving face or one the
    /// layout left out. `project` is the frame's projection.
    func pickCentres(project: (MapFaceAnchor) -> CGPoint?) -> [String: CGPoint] {
        var out: [String: CGPoint] = [:]
        for (id, record) in records {
            guard let tier = record.tier, tier.isFace, !record.isLeaving, record.current.dot < 0.5,
                  record.current.scale * largestDiameter > 0.1, record.current.opacity > 0.002,
                  let anchor = project(record.anchor) else { continue }
            out[id] = CGPoint(x: anchor.x + record.current.dx, y: anchor.y + record.current.dy)
        }
        return out
    }

    /// Holds `id` where it stands now: its springs stop on their current
    /// sample. The featured view's twin goes over the face at the face's
    /// frame, so the face must not go on growing or moving under it — a pick
    /// can land on a face still springing in (#2629).
    mutating func freeze(_ id: String, at time: Double) {
        guard var record = records[id] else { return }
        let now = record.motion.sample(at: time)
        record.motion.snap(now, at: time)
        record.current = now
        records[id] = record
    }

    /// What the featured view matches when it stands over `id`'s face: the
    /// face's offset from its anchor now, its diameter now, and the diameter
    /// its spring rests at — where a fold lands.
    func pose(of id: String) -> (offset: CGVector, diameter: Double, restingDiameter: Double)? {
        guard let record = records[id], record.tier != nil, !record.isLeaving else { return nil }
        let now = record.current
        return (CGVector(dx: now.dx, dy: now.dy), now.scale * largestDiameter,
                record.motion.target.scale * largestDiameter)
    }

    /// The smallest radius a tap reaches, in points: a 44-point target.
    static let minimumHitRadius = 22.0

    /// The face a tap at `point` lands on: the topmost face whose disc holds
    /// it; else the nearest face or dot within a 44-point target. A dot is a
    /// post with no room for its face: its tap opens the post as a face's
    /// does (#2628, 2026-11-30), but a face beside it wins.
    static func hitTest(_ point: CGPoint, in slots: [MapFaceSlot]) -> String? {
        let faces = slots.filter { !$0.isDot }
        for slot in faces where distance(slot.centre, point) <= slot.radius {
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
#endif
