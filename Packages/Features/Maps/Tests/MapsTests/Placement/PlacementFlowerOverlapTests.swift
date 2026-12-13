import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// **NO TWO DRAWN FACES OVERLAP, FLOWERS INCLUDED** (#2863, the owner's
/// device 2026-12-13: round Paris, petals of one flower over another's, over
/// the heard media and over single faces, at several zooms).
///
/// A dense region like Paris's: several places a few dozen points apart, each
/// hiding posts under its face, single faces between them, media among them,
/// the heard media large. Every drawn face is read at its real outline (a
/// circle, a rounded square, the heard media's 4:5) where it is drawn; no two
/// overlap, two petals of one flower keep 6 pt, and nothing covers a
/// flower's dot — from scratch at every zoom the flowers show at, and through
/// a selection stepping round the flowers, as the snapped map steps. The
/// focus grows to its full size and pushes the faces in its way aside (the
/// owner's device 2026-12-13, "la loupe qui pousse", `PlacementLens`): the
/// only overlap allowed is a face's last resort, under the focus.
@MainActor
struct PlacementFlowerOverlapTests {
    private static let region = MapRect(x: -2000, y: -2000, width: 4000, height: 4000)
    /// The phone's screen, the chrome off its top and bottom.
    private static let freeArea = CGRect(x: 0, y: 110, width: 440, height: 720)
    /// The app's: the heard media a third of the screen's width, in 4:5.
    private static let config: PlacementConfig = {
        var config = PlacementConfig.default
        config.topMediaDiameters = PlacementTopThree.mediaDiameters(screenWidth: 440)
        return config
    }()

    private static let media = PlacementShape(corner: 2 * MapFaceShape.cornerRatio, aspect: 0.8)

    /// A place: its top post and `count` more within 3 points of it, each
    /// less liked than the last, every third a media.
    private static func place(_ name: String, x: Double, y: Double, count: Int, top: Double) -> [PlacementCandidate] {
        (0...count).map { index in
            let dx = index == 0 ? 0 : Double(index % 3) - 1
            let dy = index == 0 ? 0 : Double(index / 3 % 3) - 1
            return PlacementCandidate(
                id: index == 0 ? "\(name)-top" : "\(name)-\(index - 1)", anchor: MapPoint(x: x + dx, y: y + dy),
                priority: PlacementPriority(rank: .rest, score: top - Double(index)),
                shape: index % 3 == 1 ? media : .circle
            )
        }
    }

    /// Paris and its suburbs, packed as on the owner's screen.
    private static let candidates: [PlacementCandidate] = {
        var all = place("paris", x: 220, y: 470, count: 14, top: 1_000)
            + place("stdenis", x: 236, y: 380, count: 10, top: 960)
            + place("nanterre", x: 140, y: 440, count: 8, top: 900)
            + place("boulogne", x: 168, y: 530, count: 8, top: 880)
            + place("creteil", x: 300, y: 560, count: 7, top: 860)
            + place("bobigny", x: 318, y: 420, count: 9, top: 940)
            + place("argenteuil", x: 150, y: 350, count: 5, top: 800)
            + place("versailles", x: 70, y: 560, count: 6, top: 780)
        let singles: [(Double, Double)] = [
            (60, 300), (380, 330), (400, 520), (260, 650), (120, 650), (360, 700), (60, 420), (230, 280),
            (330, 260), (90, 720),
        ]
        for (index, point) in singles.enumerated() {
            all.append(PlacementCandidate(
                id: "single-\(index)", anchor: MapPoint(x: point.0, y: point.1),
                priority: PlacementPriority(rank: .rest, score: 700 - Double(index)),
                shape: index.isMultiple(of: 2) ? media : .circle
            ))
        }
        return all
    }()

    private static let index = PlacementIndex(candidates)

    /// The shown and resting layouts, as the app asks for them.
    private static func layouts(
        allowance: Double, memory: PlacementSpread.Memory = .empty, focus: String?, resting: PlacementLayout?,
        scale: Double = 1
    ) -> PlacementRoomLayouts {
        PlacementEngine.layouts(PlacementSnapshot(
            index: index, region: region,
            projection: .mercator(origin: MapPoint(x: 0, y: 0), pointsPerMapPoint: scale),
            topIDs: focus.map { [$0] } ?? [], previous: resting, config: config,
            spread: PlacementSpread(allowance: allowance, memory: memory, freeArea: freeArea)
        ))
    }

    /// A drawn face: where, at what outline, and the flower it is a petal
    /// of (its anchor), if any.
    private struct Drawn {
        let id: String
        let centre: CGVector
        let outline: PlacementSpread.Outline
        let flower: String?
    }

    /// `entry`'s outline as the faces' layer draws it, the same size at
    /// every zoom: a petal at its diameter, a top at its rank's size (the
    /// heard media's at its 4:5), a media a rounded square, a dot a circle.
    private static func outline(_ entry: PlacementEntry, shape: PlacementShape) -> PlacementSpread.Outline {
        let media = !shape.isCircle
        let radius = entry.diameter.map { $0 / 2 } ?? config.radius(of: entry.tier, media: media)
        guard entry.tier.isFace, media else { return .circle(radius) }
        let halves = entry.tier.isTop
            ? PlacementShape.halves(radius: radius, aspect: shape.aspect) : (width: radius, height: radius)
        return PlacementSpread.Outline(
            halfWidth: halves.width, halfHeight: halves.height, corner: min(halves.width, halves.height) * shape.corner
        )
    }

    private static func drawn(_ layout: PlacementLayout, scale: Double) -> [Drawn] {
        var flowerOf: [String: String] = [:]
        for (anchor, petals) in layout.flowers {
            for petal in petals { flowerOf[petal] = anchor }
        }
        return layout.entries.compactMap { entry in
            guard let slot = index.slot(of: entry.id) else { return nil }
            let candidate = index.candidates[slot]
            return Drawn(
                id: entry.id,
                centre: CGVector(dx: candidate.anchor.x * scale + entry.offset.dx,
                                 dy: candidate.anchor.y * scale + entry.offset.dy),
                outline: outline(entry, shape: candidate.shape), flower: flowerOf[entry.id]
            )
        }
    }

    /// Every overlap in `layout`: two faces over each other, two petals of
    /// one flower nearer than 6 pt, a face over a flower's dot or a petal
    /// nearer its own dot than 16 pt. Under `focus` (the lens's last resort,
    /// the focus drawn on top) none counts.
    private static func overlaps(_ layout: PlacementLayout, scale: Double = 1, focus: String? = nil) -> [String] {
        let faces = drawn(layout, scale: scale)
        var found: [String] = []
        for (first, one) in faces.enumerated() {
            for other in faces.dropFirst(first + 1) where one.id != focus && other.id != focus {
                let sameFlower = one.flower != nil && one.flower == other.flower
                let least = sameFlower ? 6.0 : 0
                let gap = PlacementSpread.gap(one.outline, at: one.centre, other.outline, at: other.centre)
                if gap < least - 1e-6 {
                    found.append("\(one.id) / \(other.id) \(String(format: "%.1f", gap)) pt")
                }
            }
        }
        for anchor in layout.flowers.keys {
            guard let slot = index.slot(of: anchor) else { continue }
            let point = index.candidates[slot].anchor
            let dot = CGVector(dx: point.x * scale, dy: point.y * scale)
            for face in faces where face.id != focus || face.flower == anchor {
                let least = face.flower == anchor ? 16.0 : 0
                let gap = PlacementSpread.dotGap(
                    face.outline, at: CGVector(dx: dot.dx - face.centre.dx, dy: dot.dy - face.centre.dy)
                )
                if gap < least - 1e-6 {
                    found.append("\(face.id) / \(anchor)'s dot \(String(format: "%.1f", gap)) pt")
                }
            }
        }
        return found
    }

    /// From scratch, at every zoom a flower shows at: open (zoom 6–8),
    /// closing (8–9.6).
    @Test(arguments: [1.0, 0.6, 0.45, 0.35, 0.25, 0.15])
    func noFaceOverlapsAnotherFromScratch(allowance: Double) {
        let layout = Self.layouts(allowance: allowance, focus: nil, resting: nil).shown
        #expect(!layout.flowers.isEmpty, "flowers at \(allowance)")
        let found = Self.overlaps(layout)
        #expect(found.isEmpty, "allowance \(allowance): \(found.count) overlaps: \(found.prefix(12))")
    }

    /// Stepping the selection round the flowers — a petal, an anchor, a
    /// single face, a post hidden past a flower's ten, none — as the snapped
    /// map does: no face ever overlaps another but under the focus, and
    /// #2829 holds — no face drops, and every petal of a flower the focus is
    /// not in was laid where it rested (the lens may push it aside).
    @Test(arguments: [1.0, 0.35])
    func noFaceOverlapsAnotherThroughASelection(allowance: Double) throws {
        var shown = Self.layouts(allowance: allowance, focus: nil, resting: nil)
        let rested = Self.layouts(
            allowance: allowance, memory: shown.shown.spreadMemory, focus: nil, resting: shown.resting
        ).shown
        let before = Dictionary(uniqueKeysWithValues: Self.drawn(rested, scale: 1).map { ($0.id, $0.centre) })
        #expect(rested.flowers.count >= 4, "flowers: \(rested.flowers.keys.sorted())")
        let steps: [String?] = [
            "paris-0", "paris-3", "stdenis-top", "bobigny-1", "single-2", "paris-top", "paris-12", "nanterre-2",
            "creteil-top", nil,
        ]
        for focus in steps {
            shown = Self.layouts(
                allowance: allowance, memory: shown.shown.spreadMemory, focus: focus, resting: shown.resting
            )
            let label = "\(focus ?? "none") at \(allowance)"
            let found = Self.overlaps(shown.shown, focus: focus)
            #expect(found.isEmpty, "\(label): \(found.count) overlaps: \(found.prefix(12))")
            let after = Dictionary(uniqueKeysWithValues: Self.laid(shown.shown).map { ($0.id, $0.centre) })
            let dropped = Set(before.keys).subtracting(after.keys).sorted()
            #expect(dropped.isEmpty, "\(label): faces dropped: \(dropped)")
            if let focus { #expect(after[focus] != nil, "\(label): the focus drawn") }
            let host = focus.flatMap { id in shown.shown.flowers.first { $0.value.contains(id) }?.key }
            for (anchor, petals) in rested.flowers where anchor != host {
                for id in petals {
                    #expect(after[id] == before[id], "\(label): \(id) of \(anchor) laid elsewhere")
                }
            }
        }
    }

    /// Through a zoom the flowers hold (half a level either way), then past
    /// it, the allowance following the zoom: no face overlaps another at any
    /// step.
    @Test func noFaceOverlapsAnotherThroughAZoom() {
        var shown = Self.layouts(allowance: 0.6, focus: "paris-2", resting: nil)
        for scale in [1.2, 1.45, 1.7, 1.3, 0.8] {
            let allowance = 0.6 - log2(scale) / (PlacementSpread.noneZoom - PlacementSpread.fullZoom)
            shown = Self.layouts(
                allowance: allowance, memory: shown.shown.spreadMemory, focus: "paris-2", resting: shown.resting,
                scale: scale
            )
            let found = Self.overlaps(shown.shown, scale: scale, focus: "paris-2")
            #expect(found.isEmpty, "scale \(scale): \(found.count) overlaps: \(found.prefix(12))")
        }
    }

    // MARK: - The lens (the owner's device 2026-12-13)

    /// Every drawn face where the pass laid it, before the lens pushed it
    /// (`PlacementLayout.undisplaced`).
    private static func laid(_ layout: PlacementLayout) -> [Drawn] {
        let entries = layout.entries.map { entry in
            PlacementEntry(
                id: entry.id, tier: entry.tier, offset: layout.undisplaced[entry.id] ?? entry.offset,
                diameter: entry.diameter
            )
        }
        var result = PlacementLayout(
            entries: entries, region: layout.region, considered: layout.considered, groups: layout.groups
        )
        result.flowers = layout.flowers
        return drawn(result, scale: 1)
    }

    /// Each drawn face's frame: where, at what outline.
    private static func frames(_ layout: PlacementLayout) -> [String: String] {
        Dictionary(uniqueKeysWithValues: drawn(layout, scale: 1).map { face in
            let frame = String(
                format: "%.4f %.4f %.4f %.4f", Double(face.centre.dx), Double(face.centre.dy),
                face.outline.halfWidth, face.outline.halfHeight
            )
            return (face.id, frame)
        })
    }

    /// Every face of the dense Paris scene focused in turn, from the layout
    /// at rest: the focus at its full size and drawn on top; no face over
    /// another, nor under the focus (the last resort is never needed here);
    /// the same faces drawn as with no focus; and once the focus leaves,
    /// every face back on its frame at rest.
    @Test(arguments: [1.0, 0.35])
    func theFocusGrowsWholeAndPushesTheFacesInItsWayAside(allowance: Double) throws {
        let first = Self.layouts(allowance: allowance, focus: nil, resting: nil)
        let rest = Self.layouts(
            allowance: allowance, memory: first.shown.spreadMemory, focus: nil, resting: first.resting
        )
        let restFrames = Self.frames(rest.shown)
        let faces = rest.shown.entries.filter(\.tier.isFace).map(\.id)
        #expect(faces.count >= 30, "a dense scene: \(faces.count) faces")
        var pushedAny = false
        for focus in faces {
            let label = "\(focus) at \(allowance)"
            let focused = Self.layouts(
                allowance: allowance, memory: rest.shown.spreadMemory, focus: focus, resting: rest.resting
            ).shown
            let entry = try #require(focused.entries.first { $0.id == focus }, "\(label): drawn")
            #expect(entry.tier == .topFirst && entry.diameter == nil, "\(label): at its full size, \(entry)")
            #expect(focused.entries.first?.id == focus, "\(label): drawn on top")
            let found = Self.overlaps(focused, focus: focus)
            #expect(found.isEmpty, "\(label): \(found.count) overlaps: \(found.prefix(12))")
            let under = Self.under(focus, in: focused)
            #expect(under.isEmpty, "\(label): under the focus (the last resort, never needed here): \(under)")
            #expect(Set(focused.entries.map(\.id)) == Set(rest.shown.entries.map(\.id)),
                    "\(label): the same faces drawn")
            pushedAny = pushedAny || !focused.undisplaced.isEmpty
            let back = Self.layouts(
                allowance: allowance, memory: focused.spreadMemory, focus: nil, resting: rest.resting
            ).shown
            #expect(back.undisplaced.isEmpty, "\(label): nothing pushed once it leaves")
            let moved = Self.frames(back).filter { restFrames[$0.key] != $0.value }.map(\.key).sorted()
            #expect(moved.isEmpty && Set(restFrames.keys) == Set(Self.frames(back).keys),
                    "\(label): back on their frames: \(moved)")
        }
        #expect(pushedAny, "the focus pushed some faces aside")
    }

    /// The faces under `focus` in `layout` (the lens's last resort), and how
    /// deep, in points.
    private static func under(_ focus: String, in layout: PlacementLayout) -> [(id: String, depth: Double)] {
        let faces = drawn(layout, scale: 1)
        guard let grown = faces.first(where: { $0.id == focus }) else { return [] }
        return faces.compactMap { face in
            guard face.id != focus else { return nil }
            let gap = PlacementSpread.gap(grown.outline, at: grown.centre, face.outline, at: face.centre)
            return gap < -1e-6 ? (face.id, -gap) : nil
        }
    }
}
