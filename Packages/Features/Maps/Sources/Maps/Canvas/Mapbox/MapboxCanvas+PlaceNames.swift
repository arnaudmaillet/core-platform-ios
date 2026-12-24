import CoreGraphics
import CoreModels
import DesignSystem
@preconcurrency import MapboxMaps
import UIKit

// The places' names on the canvas (#3103): which face each city or country
// is named under, the one count under the heard face, and the base map's own
// label of a named place out of the way. The scene draws them
// (`MapPlaceLabels`); the screen says which place a face belongs to
// (`MapsViewController+Places`).

/// What the canvas keeps for the names.
struct MapPlaceNames {
    /// The place a face's post belongs to at this scale; nil: none, or no
    /// names here.
    var placeOf: ((any MapMarker) -> MapPlaceBook.Place?)?
    /// The count was tapped: its place's page.
    var onOpen: ((PostPlaceArea) -> Void)?
    /// The count shown: its place and how many posts it says.
    var counted: MapPlaceBook.Place?
    /// The names the base map leaves to us.
    var hiddenInBase: Set<String> = []
    /// The zoom and the heard face the names were laid for.
    var zoom: Double?
    /// The face each place's name hangs under at that zoom: kept there.
    var faces: [String: String] = [:]
    var heard: String?
    /// The heard face changed on the move: the next layout lays the names.
    var awaitsLayout = false
}

extension MapboxCanvas {
    // MARK: - Laying them

    /// The heard face the count hangs under: the one the reticle chose
    /// (#3067), none while the map is free.
    private var countedFace: String? {
        guard !focusIsFree, focusNav.focusID != nil else { return nil }
        return faces.topIDs.first
    }

    /// A layout landed. A pan lays no name again — nothing changes under a
    /// finger but the count (#2890) — a zoom, a rest or another heard face
    /// does.
    func placeNamesLaidOut() {
        let zoomed = placeNames.zoom.map { abs($0 - Double(map.cameraState.zoom)) > 0.01 } ?? true
        guard movers == 0 || zoomed || placeNames.awaitsLayout || placeNames.heard != countedFace else { return }
        placeNames.awaitsLayout = false
        layPlaceNames()
    }

    /// The heard face changed, or the map went free: the count follows at
    /// once, and the names once the faces have moved round it.
    func placeNamesFocusChanged() {
        placeNames.awaitsLayout = true
        layPlaceNames()
    }

    /// The names now, from the faces as the last layout laid them.
    func layPlaceNames() {
        let zoom = Double(map.cameraState.zoom)
        if placeNames.zoom.map({ abs($0 - zoom) > 0.01 }) ?? true { placeNames.faces = [:] }
        placeNames.zoom = zoom
        placeNames.heard = countedFace
        guard let placeOf = placeNames.placeOf, let frame = faces.lastFrame, let layout = faces.lastLayout else {
            return showPlaceNames([], counted: nil)
        }
        let laid = faces.laidFaces(layout, in: frame)
        var places: [String: MapPlaceBook.Place] = [:]
        var facesOf: [String: [String]] = [:]
        var placeOfFace: [String: String] = [:]
        var pointOf: [String: CGPoint] = [:]
        // In the layout's order: the heard face, then by priority.
        for face in laid where !face.isDot {
            guard let marker = store.entry(face.id)?.marker, let place = placeOf(marker) else { continue }
            places[place.area.id] = place
            facesOf[place.area.id, default: []].append(face.id)
            placeOfFace[face.id] = place.area.id
            pointOf[place.area.id] = face.point
        }
        let look = placeLabelLook
        var labels: [MapPlaceLabels.Label] = []
        var room = MapPlaceLabelPlan.Room(
            faces: laid.map { MapPlaceLabelPlan.Face(id: $0.id, frame: $0.frame) },
            dots: pointOf.filter { (facesOf[$0.key]?.count ?? 0) > 1 }.map { MapPlaceLabelPlan.dot(at: $0.value) },
            screen: mapView.bounds, chrome: faces.keepOut, disc: frame.phase > 0 ? frame.globeDisc : nil
        )
        // The ring stands on the ground at rest, unless a face is heard.
        if countedFace == nil, let reticle = faces.reticle {
            let side = CGFloat(MapFreeNavReticle.ringDiameter)
            room.taken.append(CGRect(x: reticle.x - side / 2, y: reticle.y - side / 2, width: side, height: side))
        }
        var counted: MapPlaceBook.Place?
        if let heard = countedFace, let id = placeOfFace[heard], let place = places[id], let posts = place.posts,
           let face = laid.first(where: { $0.id == heard }) {
            let art = look(place.name, CountFormatter.compactString(for: posts))
            labels.append(MapPlaceLabels.Label(place: id, face: heard, art: art))
            room.taken.append(
                MapPlaceLabelPlan.spot(under: face.frame, size: art.size, gap: MapPlaceLabelPlan.countGap)
            )
            counted = place
        } else if let id = placeInReticle(laid, placeOfFace), let place = places[id], let posts = place.posts {
            let art = look(place.name, CountFormatter.compactString(for: posts))
            if let spot = MapPlaceLabelPlan.face(
                for: art.size, among: facesOf[id] ?? [], gap: MapPlaceLabelPlan.countGap,
                nudges: MapPlaceLabelPlan.countNudges, in: room
            ) {
                labels.append(MapPlaceLabels.Label(place: id, face: spot.id, art: art, nudge: spot.nudge))
                room.taken.append(spot.label)
                counted = place
            }
        }
        let named = places.filter { $0.key != counted?.area.id }
        let names = MapPlaceLabelPlan.names(
            named.map { id, place in
                MapPlaceLabelPlan.Place(
                    id: id, weight: place.posts ?? facesOf[id]?.count ?? 0, size: look(place.name, nil).size,
                    faces: facesOf[id] ?? []
                )
            },
            keeping: placeNames.faces, in: room
        )
        placeNames.faces.merge(names.faces) { $1 }
        for id in names.shown.sorted() {
            guard let place = places[id], let face = names.faces[id] else { continue }
            labels.append(MapPlaceLabels.Label(place: id, face: face, art: look(place.name, nil)))
        }
        showPlaceNames(labels, counted: counted)
    }

    /// The place on the reticle while no face is heard there, at rest: a
    /// city whose posts stand round its dot (#2863) leaves the ring empty,
    /// and the viewer aims at the dot. The nearest true point the ring
    /// reaches. Nil while the map moves: no count then.
    private func placeInReticle(_ laid: [MapFacesScene.LaidFace], _ placeOfFace: [String: String]) -> String? {
        guard movers == 0, countedFace == nil, let reticle = faces.reticle else { return nil }
        let reach = Double(MapFreeNavReticle.ringDiameter) / 2 + PlacementFlower.dotDiameter / 2
        let near = laid.compactMap { face -> (id: String, distance: Double)? in
            guard let place = placeOfFace[face.id] else { return nil }
            let distance = Double(hypot(face.point.x - reticle.x, face.point.y - reticle.y))
            return distance <= reach ? (place, distance) : nil
        }
        return near.min { $0.distance != $1.distance ? $0.distance < $1.distance : $0.id < $1.id }?.id
    }

    /// The map starts to move: a count with no heard face goes at once.
    func placeNamesWillMove() {
        guard countedFace == nil, placeNames.counted != nil else { return }
        layPlaceNames()
    }

    /// A label's picture in today's look: the appearance, the text size.
    private var placeLabelLook: (_ name: String, _ count: String?) -> MapPlaceLabelArt {
        let traits = container.traitCollection
        let isDark = traits.userInterfaceStyle == .dark
        let size = MapPlaceLabelArt.fontSize(for: traits)
        let scale = max(traits.displayScale, 1)
        return { MapPlaceLabelArt(name: $0, count: $1, isDark: isDark, fontSize: size, scale: scale) }
    }

    private func showPlaceNames(_ labels: [MapPlaceLabels.Label], counted: MapPlaceBook.Place?) {
        faces.setPlaceLabels(labels)
        hideInBase(Set(labels.map(\.art.name)))
        guard placeNames.counted != counted else { return }
        placeNames.counted = counted
        accessibility.setNeedsRebuild()
    }

    /// The room the count takes under face `id` once it is heard: the lens
    /// keeps the others off it (`PlacementConfig.heardLabel`).
    func heardLabelSize(_ id: String) -> CGSize? {
        guard let marker = store.entry(id)?.marker, let place = placeNames.placeOf?(marker),
              let posts = place.posts else { return nil }
        return placeLabelLook(place.name, CountFormatter.compactString(for: posts)).size
    }

    // MARK: - The base map's own

    /// The base map writes none of `names`: a place is never named twice.
    func hideInBase(_ names: Set<String>) {
        guard names != placeNames.hiddenInBase else { return }
        placeNames.hiddenInBase = names
        applyHiddenInBase()
    }

    /// The labels' filters for the names hidden now — again after a style
    /// reload.
    func applyHiddenInBase() {
        for (id, filter) in MapboxCalmBase.placeFilters(hiding: placeNames.hiddenInBase)
        where map.layerExists(withId: id) {
            try? map.setLayerProperty(for: id, property: "filter", value: filter)
        }
    }

    // MARK: - The count, touched and read

    /// The count under `point`, within a 44-point target; a face there comes
    /// first.
    func placeCountHit(at point: CGPoint) -> MapPlaceLabels.Label? {
        guard let count = faces.placeLabels.count, count.share > 0.5,
              let frame = faces.freshFrame(map.cameraState),
              let rect = faces.placeLabelRect(count, in: frame) else { return nil }
        let room = max(0, CGFloat(MapFacesModel.minimumHitRadius) - rect.height / 2)
        guard rect.insetBy(dx: -room / 2, dy: -room).contains(point) else { return nil }
        if rect.contains(point) { return count }
        let onFace = faces.slots(camera: map.cameraState)?.contains { !$0.isDot && $0.contains(point) } ?? false
        return onFace ? nil : count
    }

    /// The count was tapped, or activated by VoiceOver.
    @discardableResult
    func openCountedPlace() -> Bool {
        guard let counted = placeNames.counted, let onOpen = placeNames.onOpen else { return false }
        onOpen(counted.area)
        return true
    }

    /// The count as VoiceOver reads it: "Lyon, 214 posts", once for the
    /// place. The grey names are the map's labels, and read as none.
    func placeAccessibilityItems() -> [MapboxAccessibilitySpec.Item] {
        guard let counted = placeNames.counted, let posts = counted.posts, let count = faces.placeLabels.count,
              let frame = faces.freshFrame(map.cameraState),
              let rect = faces.placeLabelRect(count, in: frame) else { return [] }
        return [MapboxAccessibilitySpec.placeItem(name: counted.name, posts: posts, frame: rect)]
    }
}

extension MapFacesScene {
    /// A face or a dot as a layout laid it, whatever its springs draw now.
    struct LaidFace {
        let id: String
        /// Its outline, down to the end of the badge under it.
        let frame: CGRect
        /// Its true point.
        let point: CGPoint
        let isDot: Bool
    }

    /// Every marker of `layout` on the screen, in its order.
    func laidFaces(_ layout: PlacementLayout, in frame: MapFacesFrame) -> [LaidFace] {
        layout.entries.compactMap { entry in
            guard let record = model.records[entry.id], !record.isLeaving, let placed = frame.placed(record.anchor)
            else { return nil }
            let shape = record.placementShape
            let outline = PlacementLens.outline(
                tier: entry.tier, diameter: entry.diameter, shape: shape, config: model.placement, scale: placed.scale
            )
            let diameter = entry.diameter ?? 2 * model.placement.radius(of: entry.tier, shape: shape)
            let mark = shape.at(entry.tier).markDiameter(at: entry.tier, faceDiameter: diameter) * placed.scale
            return LaidFace(
                id: entry.id,
                frame: MapPlaceLabelPlan.frame(
                    centre: CGPoint(x: placed.point.x + entry.offset.dx, y: placed.point.y + entry.offset.dy),
                    halves: (outline.halfWidth, outline.halfHeight), mark: mark
                ),
                point: placed.point, isDot: !entry.tier.isFace
            )
        }
    }
}
