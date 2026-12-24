import CoreLocation
import LaunchArguments
@preconcurrency import MapboxMaps
import UIKit
import UIKit.UIGestureRecognizerSubclass

// The packed faces on the canvas (#2628; the map's only markers since #2676): the layer
// installed, our own tap on the layout model, the faces' frames for the hero
// and VoiceOver, and the projection the drawing uses.

extension MapboxCanvas {
    /// The markers `marker`'s face stands for (#2794): the ones the last
    /// placement hid and gave to it (`PlacementLayout.groups`), in the pass's
    /// priority order. Empty for a face that hides nothing.
    func markersHidden(by marker: any MapMarker) -> [any MapMarker] {
        guard let id = store.id(of: marker), let ids = faces.lastLayout?.groups[id] else { return [] }
        return ids.compactMap { store.entry($0)?.marker }
    }

    /// Sets the faces up, once: the shader compile started off the main
    /// thread, the scene's host, our tap.
    func configureFaces() {
        MapFacesShaderCache.shared.prewarm()
        faces.host = self
        faces.onWorld = { [weak self] world in self?.worldDrawn(world) }
        faces.setDark(container.traitCollection.userInterfaceStyle == .dark)
        let tap = MapFacesTapRecognizer(target: self, action: #selector(facesTapped(_:)))
        tap.delegate = facesTapDelegate
        tap.onDown = { [weak self] point in self?.facesTouchDown(at: point) }
        tap.onReset = { [weak self] tapped in self?.facesTouchEnded(tapped: tapped) }
        mapView.addGestureRecognizer(tap)
        // Mapbox's own tap (the countries, the sea) waits for ours to fail:
        // a face's tap is never also a country's. Ours fails at the touch's
        // end when no face is under it, so the map's tap is not delayed.
        mapView.gestures.singleTapGestureRecognizer.require(toFail: tap)
        facesTapDelegate.canvas = self
    }

    /// Where `coordinate` is drawn, from the last frame's matrices while it
    /// is the camera's (#2626: never `point(for:)` for a face).
    func facesPoint(for coordinate: CLLocationCoordinate2D) -> CGPoint? {
        guard let frame = faces.freshFrame(map.cameraState) else { return nil }
        return frame.project(MapFaceAnchor(coordinate)).point
    }

    /// The face `marker` is drawn as, in the container: what the hero flies
    /// from and lands on — its disc's square, its rounded square (#2648) or
    /// its rounded rectangle (#2785).
    /// Nil when it shows no face; Mapbox's projection with the
    /// face's offset while the last frame is stale (the map draws nothing
    /// while the feed covers it).
    func markerFrame(for marker: any MapMarker) -> CGRect? {
        markerOutline(for: marker)?.frame
    }

    /// `markerFrame`, once the map has drawn its current camera: covered by
    /// a reader the map draws nothing, and a face's record is then the one
    /// laid before the camera moved (#2934, the row's stories).
    func drawnMarkerFrame(for marker: any MapMarker) -> CGRect? {
        guard faces.freshFrame(map.cameraState) != nil else { return nil }
        return markerFrame(for: marker)
    }

    /// The corner the face of `marker` is drawn with: its circle's (half its
    /// side), or its rounded square's (#2648) — the hero card's resting
    /// corner, both ways.
    func markerCorner(for marker: any MapMarker) -> CGFloat? {
        markerOutline(for: marker)?.corner
    }

    /// The super-ellipse exponent the face of `marker` is drawn with (#2949):
    /// its tile across its whole short side, at the corner its size draws —
    /// the outline a hero lands on and takes off from. Nil for a circle.
    func markerExponent(for marker: any MapMarker) -> CGFloat? {
        guard let outline = markerOutline(for: marker) else { return nil }
        let short = min(outline.frame.width, outline.frame.height) / 2
        guard short > 0.5, outline.corner < short - 0.01 else { return nil }
        return CGFloat(MapFaceShape.exponent(corner: Double(outline.corner / short)))
    }

    private func markerOutline(for marker: any MapMarker) -> (frame: CGRect, corner: CGFloat)? {
        guard let id = store.id(of: marker), let record = faces.model.records[id],
              record.tier != nil, !record.isLeaving else { return nil }
        let now = record.current
        let outline = faces.model.outline(of: now)
        let radius = CGFloat(outline.radius)
        guard radius > 0.5 else { return nil }
        // Smaller in the distance on a tilted camera (#2668), as drawn.
        let placed = faces.freshFrame(map.cameraState)?.placed(record.anchor)
        let scale = CGFloat(placed?.scale ?? 1)
        let anchor = placed?.point ?? mapView.convert(map.point(for: record.drawnCoordinate), to: container)
        let centre = CGPoint(x: anchor.x + now.dx, y: anchor.y + now.dy)
        // A top face at its media's shape (#2785): its rectangle, its corner
        // its short side's tile's — the hero takes off from it.
        let halves = outline.halves
        let across = CGFloat(halves.width) * scale, down = CGFloat(halves.height) * scale
        let frame = CGRect(x: centre.x - across, y: centre.y - down, width: across * 2, height: down * 2)
        let corner = CGFloat(outline.corner) * scale
        // A hero lands on this (#2934): never a rect or a corner a flight
        // cannot pose — a degenerate projection is no face.
        guard across > 0, down > 0, frame.minX.isFinite, frame.minY.isFinite, frame.width.isFinite,
              frame.height.isFinite, corner.isFinite, corner >= 0 else { return nil }
        return (frame, min(corner, min(across, down)))
    }

    /// The faces drawn now, as the HUD reads them.
    var facesCounts: (faces: Int, dots: Int, moving: Int)? { faces.model.counts }

    /// The faces drawn by shape (#2648), `shapes=c:…,s:…`; nil without the
    /// packed faces.
    var facesShapesColumn: String? {
        let counts = faces.model.shapeCounts
        return "shapes=" + MapFaceShape.allCases.map { "\($0.code):\(counts[$0] ?? 0)" }.joined(separator: ",")
    }

    // MARK: - Taps

    /// The face under `point` (in the map view). No featured view stands
    /// over the faces (#2645): every tap on a face is the faces'.
    func faceHit(at point: CGPoint) -> String? {
        guard let slots = faces.slots(camera: map.cameraState) else { return nil }
        // Only a face with a post behind it takes the tap: a synthetic face
        // (`-map-faces-synthetic`) leaves it to the map.
        let posts = slots.filter { store.entry($0.id) != nil }
        // A face takes the tap first; then a flower's dot (#2863: it opens
        // its anchor's post, then the group); then the nearest face within
        // a 44-point target.
        if let face = posts.first(where: { !$0.isDot && $0.contains(point) }) { return face.id }
        // The count hanging under the heard face is the heard face's (#3103):
        // never the ground, nor a neighbour.
        if let count = placeCountHit(at: point) { return count.face }
        if let anchor = MapFlowerShadows.hitTest(point, in: faces.flowerDots), store.entry(anchor) != nil {
            return anchor
        }
        return MapFacesModel.hitTest(point, in: posts)
    }

    @objc func facesTapped(_ recognizer: MapFacesTapRecognizer) {
        let point = recognizer.location(in: mapView)
        if placeCountHit(at: point) != nil {
            recognizer.didTap = true
            openCountedPlace()
            return
        }
        guard let id = faceHit(at: point), let entry = store.entry(id) else { return }
        recognizer.didTap = true
        // The press ends at the tap, before the post opens (#2773): its frame
        // is the one the map holds while the page builds.
        faces.setHighlighted(nil)
        // A place with no room for a face (#3161): the map goes in until it
        // opens.
        if openPlaceDot(id) { return }
        // The finger's lift to the handler: what a tap waits (#2628: < 50 ms).
        let latency = (CACurrentMediaTime() - recognizer.touchUpTime) * 1000
        delegate?.canvas(self, didTap: entry.marker, picture: entry.view.card.imageView.image)
        if LaunchArgument.mapIconHudLog.isPassed() {
            print(String(format: "MAPFACES tap id=%@ latency_ms=%.1f", id, latency))
        }
        #if DEBUG
        // #2773: from the finger's lift to the card's take-off (`flight staged`).
        if LaunchArgument.zoomLiveLog.isPassed() {
            print(String(
                format: "[zoom-live] %.3f tap opened, touch-up at %.3f", CACurrentMediaTime(), recognizer.touchUpTime
            ))
        }
        #endif
    }

    private func facesTouchDown(at point: CGPoint) {
        if placeCountHit(at: point) != nil { return faces.pressPlaceCount(true) }
        guard let id = faceHit(at: point), let entry = store.entry(id) else {
            #if DEBUG
            logRefusedTouchDown(at: point)
            #endif
            return
        }
        pressedFaceID = id
        faces.setHighlighted(id)
        delegate?.canvas(self, touchDownOn: entry.marker)
    }

    #if DEBUG
    /// Why a touch-down found no face (#2725): no frame drawn yet, a stale
    /// frame (the frame's camera and the map's printed side by side), no
    /// face under the finger, or a face with no post behind it. Without it,
    /// "the map is dead" could not be told from "the finger missed".
    func logRefusedTouchDown(at point: CGPoint) {
        let camera = map.cameraState
        guard let frame = faces.lastFrame else { return print("MAPFACES refused reason=no-frame") }
        guard let slots = faces.slots(camera: camera) else {
            return print(String(
                format: "MAPFACES refused reason=stale-frame frame=(lat %.9f lon %.9f z %.9f b %.7f p %.7f) "
                    + "camera=(lat %.9f lon %.9f z %.9f b %.7f p %.7f)",
                frame.latitude, frame.longitude, frame.zoom, frame.bearing, frame.pitch,
                camera.center.latitude, camera.center.longitude, Double(camera.zoom), camera.bearing,
                Double(camera.pitch)
            ))
        }
        if let id = MapFacesModel.hitTest(point, in: slots) {
            print("MAPFACES refused reason=no-store-entry id=\(id)")
        } else {
            print(String(
                format: "MAPFACES refused reason=no-face point=(%.0f, %.0f) slots=%d", point.x, point.y, slots.count
            ))
        }
    }
    #endif

    private func facesTouchEnded(tapped: Bool) {
        faces.pressPlaceCount(false)
        guard let id = pressedFaceID else { return }
        pressedFaceID = nil
        faces.setHighlighted(nil)
        guard let entry = store.entry(id) else { return }
        delegate?.canvas(self, touchEndedOn: entry.marker, cancelled: !tapped)
    }

    // MARK: - VoiceOver

    /// The placed faces and the dots, grouped by area, as VoiceOver reads
    /// them (#2628), each framed where it is drawn.
    func facesAccessibilityItems() -> [MapboxAccessibilitySpec.Item] {
        guard let slots = faces.slots(camera: map.cameraState) else { return [] }
        return MapFacesAccessibility.items(slots: slots, place: { [weak self] in self?.placeDotWords($0) }) { [weak self] id in
            guard let entry = self?.store.entry(id) else { return nil }
            let isHeard = self?.faces.heardID == id
            let label = self?.faceWords?(entry.marker, isHeard) ?? MapFacesAccessibility.label(
                MapboxAccessibilitySpec.markerLabel(for: entry.marker), isHeard: isHeard
            )
            return (label, entry.view.accessibilityHint, entry.view.accessibilityValue)
        }
    }

    /// A group of dots, activated: the camera frames them, where they open
    /// into faces.
    func zoom(toDots ids: [String]) -> Bool {
        if ids.count == 1, let id = ids.first, openPlaceDot(id) { return true }
        let points = ids.compactMap { store.entry($0).map { MapPoint($0.marker.coordinate) } }
        guard let first = points.first else { return false }
        var rect = MapRect(x: first.x, y: first.y, width: 0, height: 0)
        for point in points.dropFirst() {
            let minX = min(rect.minX, point.x)
            let minY = min(rect.minY, point.y)
            rect = MapRect(
                x: minX, y: minY, width: max(rect.maxX, point.x) - minX, height: max(rect.maxY, point.y) - minY
            )
        }
        let pad = max(rect.width, rect.height, 2_000) * 0.6
        fit(MapRect(x: rect.minX - pad, y: rect.minY - pad, width: rect.width + pad * 2, height: rect.height + pad * 2),
            insets: .zero, motion: .standard)
        return true
    }
}

extension MapboxCanvas: MapFacesSceneHost {
    /// The faces' layout held through the app's camera moves is laid again
    /// (#2863, `PlacementFreeze`).
    func releaseHeldLayout() { faces.releaseLayout() }

    var facesVisibleRect: MapRect { visibleRect }
    var facesCameraIsMoving: Bool { movers > 0 }
    var facesSheetsMayPlay: Bool {
        mapView.window != nil && UIApplication.shared.applicationState != .background
    }

    /// ⚠️ MAPBOX DRAWS ON AFTER A REPAINT: one asked for at a sheet's 12 Hz
    /// had the map draw about 54 frames a second at rest on the simulator
    /// (#2637). At the sheets' pace, the map's own display link slows to it;
    /// anything else — a gesture, a camera move, a spring — takes the full
    /// rate back first (`beginMoving`).
    func facesPaceChanged(_ pace: MapFacesRepaintPace) {
        if case .sheets(let rate) = pace, movers == 0 {
            let fps = rate.rounded()
            mapView.preferredFrameRateRange = CAFrameRateRange(minimum: fps, maximum: fps, preferred: fps)
        } else {
            mapView.preferredFrameRateRange = Self.mapFrameRateRange
        }
    }

    func facesDidLayOut() {
        placeNamesLaidOut()
        accessibility.setNeedsRebuild()
        // A pass at rest (markers arriving, a zoom's last pass): the three
        // are picked again from it (#2637).
        if movers == 0, !fingerWatch.isDown, !topThreeRest.isPending { scheduleTopThreePick() }
    }
}

/// Our tap on the faces (#2628): a tap recogniser that begins only over a
/// face (its delegate asks the layout model), reports the finger landing and
/// lifting for the press's feedback, and keeps the touch's lift time — the
/// tap's latency is measured from it.
final class MapFacesTapRecognizer: UITapGestureRecognizer {
    var onDown: ((CGPoint) -> Void)?
    var onReset: ((Bool) -> Void)?
    private(set) var touchUpTime: CFTimeInterval = 0
    /// Set by the action: the reset reports a tap, not a cancel.
    var didTap = false

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        if let touch = touches.first { onDown?(touch.location(in: view)) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        touchUpTime = touches.first?.timestamp ?? CACurrentMediaTime()
        super.touchesEnded(touches, with: event)
    }

    override func reset() {
        super.reset()
        let tapped = didTap
        didTap = false
        onReset?(tapped)
    }
}

/// Lets our tap begin only on a face.
@MainActor
final class MapFacesTapDelegate: NSObject, UIGestureRecognizerDelegate {
    weak var canvas: MapboxCanvas?

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let canvas else { return false }
        return canvas.faceHit(at: gestureRecognizer.location(in: canvas.mapView)) != nil
    }
}
