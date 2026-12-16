import CoreGraphics
import LaunchArguments
@preconcurrency import MapboxMaps
import MediaCore
import UIKit

// The top three on the faces (#2637; their default since #2645): the three
// most popular faces in view, at their ranks' tiers, the videos among them
// animating their sprite sheets in the shader. The canvas picks them at rest
// (`MapboxCanvas+FacesTopThree`); the scene boosts them in the placement and
// keeps their sheets on the GPU.

extension MapFacesScene {
    /// The faces the pick may take, where their slots stand in the last
    /// frame: placed as faces in the pick's layout (`pickableLayout`: no
    /// three, no boost, the flowers open — the same whatever the three are),
    /// with their picture (a face waiting for it is a dot), open (a locked
    /// country's face is a teaser), staying. Nil while the last frame is
    /// stale or the last pass ran on the move.
    func topThreeCandidates(camera: CameraState) -> [PlacementTopThree.Candidate]? {
        guard let frame = freshFrame(camera), let pickable = pickableLayout else { return nil }
        return pickable.entries.compactMap { entry in
            guard entry.tier.isFace, let record = model.records[entry.id], !record.isLeaving, !record.isLocked,
                  record.hasPicture, let anchor = frame.screenPoint(record.anchor) else { return nil }
            var candidate = PlacementTopThree.Candidate(
                id: entry.id, priority: record.priority,
                centre: CGPoint(x: anchor.x + entry.offset.dx, y: anchor.y + entry.offset.dy)
            )
            candidate.tier = entry.tier
            return candidate
        }
    }

    /// The three are `ids` now, by rank: the next frame's schedule runs a
    /// pass that boosts them (`PlacementSchedule`, `topThreeChanged`).
    /// True when they changed.
    @discardableResult
    func setTopThree(_ ids: [String]) -> Bool {
        guard ids != topIDs else { return false }
        topIDs = ids
        // A pin holds for its face only while it is heard (#2982).
        if focusPin?.id != ids.first { focusPin = nil }
        refreshSheets()
        setHaloFace(ids.first)
        // A text post's words, drawn before its bubble grows (#2952).
        if let first = ids.first { prepareTextTile(first) }
        setNeedsFrame()
        return true
    }

    /// The heard face's move off the screen's edge this frame (#2811): the
    /// first of the three, a media at its large size, kept
    /// `MapSnappedNavTuning.faceMargin` inside the free map.
    func heardEdgeShift(_ frame: MapFacesFrame) -> (id: String, shift: CGVector)? {
        guard let free = freeArea, let id = topIDs.first,
              let record = model.records[id], record.tier == .topFirst, record.shape == .square || record.tile != nil,
              record.hasPicture, let point = frame.screenPoint(record.anchor) else { return nil }
        // A media's heard size (#2811), a text post's tile (#2952).
        let radius = model.placement.radius(of: .topFirst, shape: record.placementShape)
        let aspect = MapFacesModel.aspect(of: record, tier: .topFirst, showsFace: true)
        let halves = PlacementShape.halves(radius: radius, aspect: aspect)
        let centre = CGPoint(x: point.x + record.offset.dx, y: point.y + record.offset.dy)
        return MapFacesModel.edgeShift(
            centre: centre, halves: CGSize(width: halves.width, height: halves.height), free: free,
            margin: MapSnappedNavTuning.standard.faceMargin
        ).map { (id, $0) }
    }

    /// The post faces drawn now, where the last frame lays them (#2803):
    /// what a step may land on — placed as faces, with their picture, open,
    /// staying. A face hiding a group (#2794) is one.
    func drawnFaces() -> [MapSnappedPick.Candidate] {
        guard let frame = lastFrame, let layout = lastLayout else { return [] }
        return layout.entries.compactMap { entry in
            guard entry.tier.isFace, let record = model.records[entry.id], !record.isLeaving, !record.isLocked,
                  record.hasPicture, let anchor = frame.screenPoint(record.anchor) else { return nil }
            // Where the pass laid it, not where the focus pushed it (#2863,
            // `PlacementLens`): the camera centres a step's post there.
            let offset = layout.undisplaced[entry.id] ?? entry.offset
            var candidate = MapSnappedPick.Candidate(
                id: entry.id, centre: CGPoint(x: anchor.x + offset.dx, y: anchor.y + offset.dy)
            )
            // And as it is drawn now (#2982): what the swipe's corridor
            // meets — the taps' slot (`MapFaceSlot`), the lens's push
            // included. A swipe reads them once, as it starts, and holds
            // them still till it lifts (`MapSnappedNavigator.aimCandidates`).
            if let slot = model.slot(of: entry.id, includingHidden: true, placing: { frame.placed($0) }) {
                let halves = slot.halves
                candidate.drawn = MapSnappedPick.Frame(
                    centre: slot.centre, halves: CGSize(width: halves.width, height: halves.height),
                    corner: CGFloat(slot.corner)
                )
            }
            return candidate
        }
    }

    /// The faces as the last pass laid them, before the lens (#2982,
    /// `laidLayout`): what the satellites are frozen from. A face the
    /// crown's keep-out dropped to a dot, or whose picture has not landed
    /// yet, counts — `drawnFaces` leaves both out, and a crown frozen from
    /// them starved itself (r19). Each at its laid place, at its drawn size
    /// when drawn.
    func laidFaces() -> [MapSnappedPick.Candidate] {
        guard let frame = lastFrame, let laid = laidLayout else { return [] }
        var drawn: [String: MapSnappedPick.Frame] = [:]
        for face in drawnFaces() { drawn[face.id] = face.drawn }
        return laid.entries.compactMap { entry in
            guard entry.tier.isFace, let record = model.records[entry.id], !record.isLeaving, !record.isLocked,
                  let anchor = frame.screenPoint(record.anchor) else { return nil }
            let centre = CGPoint(x: anchor.x + entry.offset.dx, y: anchor.y + entry.offset.dy)
            var candidate = MapSnappedPick.Candidate(id: entry.id, centre: centre)
            candidate.drawn = drawn[entry.id].map { face in
                MapSnappedPick.Frame(centre: centre, halves: face.halves, corner: face.corner)
            }
            return candidate
        }
    }

    /// The faces the map holds but does not draw because they are off the
    /// screen, where the last frame's projection puts them (#2803): where a
    /// step goes when nothing on screen lies that way.
    func offscreenFaces() -> [MapSnappedPick.Candidate] {
        guard let frame = lastFrame else { return [] }
        let drawn = Set(lastLayout?.entries.map(\.id) ?? [])
        let screen = CGRect(x: 0, y: 0, width: frame.width, height: frame.height)
        return model.records.compactMap { id, record in
            guard !drawn.contains(id), !record.isLeaving, !record.isLocked,
                  let point = frame.screenPoint(record.anchor), !screen.contains(point) else { return nil }
            return MapSnappedPick.Candidate(id: id, centre: point)
        }
    }

    // MARK: - Sheets

    /// Each top face that is a video animates its sheet once it is on the
    /// GPU; any other face stands still. Under Reduce Motion, none moves.
    func refreshSheets() {
        let sheets = renderer.sheets
        guard sheets.isEnabled else { return }
        // One meaning for the light (#2922): the heard face's sheet alone
        // moves at rest.
        let animated = Self.sheetFaces(topIDs)
        let members = Set(animated)
        // A frozen face stands still on its last frame (#2950).
        for (id, record) in model.records where record.sheet != MapFaceInstance.noCell {
            if !members.contains(id) || record.tier?.isTop != true || model.reduceMotion || heardPicture.isFrozen(id) {
                setSheet(MapFaceInstance.noCell, rate: 0, for: id)
            }
        }
        guard !model.reduceMotion else { return }
        var changed = false
        // QA (`-map-top-three-sheets-qa`): every top face wears a sheet, the
        // first clip's when it has none, for the budget with three animating.
        let stand = Self.forcesSheets ? sheetSources.values.min { $0.sheetID < $1.sheetID } : nil
        for id in animated where !heardPicture.isFrozen(id) {
            guard let source = sheetSources[id] ?? stand, let record = model.records[id], record.tier?.isTop == true
            else { continue }
            // Cropped to the face's shape (#2785): a new shape, a new sheet.
            let aspect = record.aspect
            let key = Self.sheetKey(source.sheetID, aspect: aspect)
            // A sheet cropped to another shape stands still until this one is
            // up: its frames would show stretched.
            if record.sheet != MapFaceInstance.noCell,
               sheets.key(of: MapFaceSheetCode.slot(record.sheet)) != key {
                setSheet(MapFaceInstance.noCell, rate: 0, for: id)
                changed = true
            }
            guard let slot = sheets.existingSlot(for: key) ?? requestSheet(key, id: source.sheetID, aspect: aspect)
            else { continue }
            guard let ready = sheets.ready[slot] else { continue }
            let code = MapFaceSheetCode.pack(slot: slot, frames: ready.frames, phase: source.phase)
            if record.sheet != code {
                setSheet(code, rate: ready.rate, for: id)
                changed = true
            }
        }
        if changed { setNeedsFrame() }
    }

    /// The faces whose sheet animates (#2922, "at rest, the only motion is
    /// the heard post's own video"): the first of the three alone, the heard
    /// face. Pure.
    nonisolated static func sheetFaces(_ topIDs: [String]) -> [String] {
        Array(topIDs.prefix(1))
    }

    static func sheetKey(_ sheetID: String, aspect: MapFaceAspect = .square) -> String {
        "sheet:\(sheetID)" + (aspect == .square ? "" : "@" + aspect.code)
    }

    /// `-map-top-three-sheets-qa`: a photo or text post among the three
    /// animates a clip's sheet too — the budget with three sheets, which
    /// the mock's posts rarely give. Never a product behaviour.
    static let forcesSheets = LaunchArgument.mapTopThreeSheetsQA.isPassed()

    /// A slot for the sheet `sheetID`, drawn off the main thread from the
    /// catalogue's art; fetched first when the catalogue does not hold it
    /// (then nil, and the pick's sheets are refreshed once it lands).
    private func requestSheet(_ key: String, id sheetID: String, aspect: MapFaceAspect) -> Int? {
        guard let catalog = previewCatalog else { return nil }
        guard let art = catalog.cached(sheetID) else {
            guard !sheetLoads.contains(sheetID) else { return nil }
            sheetLoads.insert(sheetID)
            Task { [weak self] in
                _ = try? await catalog.art(for: sheetID)
                guard let self else { return }
                sheetLoads.remove(sheetID)
                refreshSheets()
            }
            return nil
        }
        guard case .sheet(let sheet) = art else { return nil }
        let ratio = aspect.ratio
        let slot = renderer.sheets.slot(for: key, frame: frameCount) { MapFacesSheets.pixels(of: sheet, ratio: ratio) }
        setNeedsFrame()
        return slot
    }

    // MARK: - Instruments

    /// One of the three as the HUD and the `MAPFACES top3` lines read it.
    struct TopThreeEntry {
        let id: String
        /// 1 the most popular.
        let rank: Int
        /// Its disc's diameter now, in points: its square's side (#2648).
        let diameter: Double
        let animates: Bool
        /// Its outline (#2648): a circle, or a media face's rounded square.
        let shape: MapFaceShape
        /// Its media's shape (#2785), and its width and height now.
        let aspect: MapFaceAspect
        let size: CGSize
    }

    /// The three, by rank: each id, its diameter now and whether its sheet
    /// animates.
    var topThreeSummary: [TopThreeEntry] {
        topIDs.enumerated().map { rank, id in
            let record = model.records[id]
            let diameter = (record?.current.scale ?? 0) * model.largestDiameter
            let animates = record.map { $0.sheet != MapFaceInstance.noCell && $0.tier?.isTop == true } ?? false
            let halves = MapFaceAspect.halves(radius: diameter / 2, ratio: record?.current.aspect ?? 1)
            return TopThreeEntry(
                id: id, rank: rank + 1, diameter: diameter, animates: animates, shape: record?.shape ?? .circle,
                aspect: record?.aspect ?? .square, size: CGSize(width: halves.width * 2, height: halves.height * 2)
            )
        }
    }
}
