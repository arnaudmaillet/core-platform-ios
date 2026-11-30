#if DEBUG
import CoreLocation
import LaunchArguments
@preconcurrency import MapboxMaps
import UIKit

// The featured post over the packed faces (#2629, epic #2607 step 10): the one
// view annotation (`.sync`) — a text post's bubble, a media post's own face
// grown to its media's shape and live — handed over with its Metal face by
// instance flag (`MapFacesHandover`), standing where its face stands, and
// making room among the faces while it is grown.

extension MapboxCanvas {
    /// The room the featured view takes, for the placement: the view that
    /// stands grown (`MapFacesHandover.roomID`), at the size it last reached
    /// while featured — a folding view keeps its room until its face is back.
    var facesRoom: CGSize? {
        facesHandover.roomID.flatMap { featuredRooms[$0] }
    }

    /// Each frame, as the springs step: a featured view stands where its face
    /// stands — its offset from the anchor, which a pass may still be
    /// springing when the view goes on.
    func followFaces() {
        guard let faces, !featuredHosts.isEmpty else { return }
        for (id, featured) in featuredHosts {
            guard let pose = faces.model.pose(of: id) else { continue }
            featured.host.markerOffset = pose.offset
        }
    }

    /// `id`'s featured view took another room (it grew, learnt its shape,
    /// opened its bubble): kept while featured, and the faces asked for a
    /// frame, whose schedule makes room for it.
    func featuredFootprintChanged(_ id: String) {
        guard let marker = featuredHosts[id]?.host.marker as? any MapFeaturingMarker,
              let phase = facesHandover.phases[id], phase != .folding, phase != .returning,
              let footprint = marker.featuredHalo.footprint else { return }
        let peak = MapFeaturedHalo.motionPeak
        featuredRooms[id] = CGSize(
            width: (footprint.width * peak).rounded(), height: (footprint.height * peak).rounded()
        )
        faces?.setNeedsFrame()
    }

    /// The featured view's card posed as `id`'s face: `side` wide, a circle,
    /// centred in its marker view. The halo grows from there and folds back.
    private func poseAsFace(_ marker: any MapMotionMarker, side: CGFloat) {
        let card = marker.card
        UIView.performWithoutAnimation {
            card.layer.removeAllAnimations()
            card.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            card.center = CGPoint(x: marker.bounds.midX, y: marker.bounds.midY)
            card.restingCornerOverride = side / 2
            card.setCornerRadius(side / 2)
            card.layoutIfNeeded()
        }
    }

    /// The marker view back to its own pose, the one the store draws from.
    private func poseAsMarker(_ marker: any MapMotionMarker) {
        let card = marker.card
        UIView.performWithoutAnimation {
            card.restingCornerOverride = nil
            card.bounds = CGRect(origin: .zero, size: marker.bounds.size)
            card.center = CGPoint(x: marker.bounds.midX, y: marker.bounds.midY)
            card.setCornerRadius(card.face.cornerRadius)
            card.layoutIfNeeded()
        }
    }
}

// MARK: - The handover's steps

extension MapboxCanvas: MapFacesHandoverSteps {
    func placeTwin(_ id: String) {
        guard let faces, let entry = store.entry(id) else { return }
        // The face holds still under its twin: a pick can land on a face
        // still springing in, which grew a few points past its twin.
        faces.freeze(id)
        let pose = faces.model.pose(of: id)
        let measured = CGFloat(pose?.diameter ?? 0)
        let side = measured > 1 ? measured : CGFloat(faces.model.largestDiameter)
        let marker = entry.view
        poseAsFace(marker, side: side)
        faceTwins.removeValue(forKey: id)?.removeFromSuperview()
        if let picture = faces.picture(of: id) {
            let twin = MapFaceTwinView(
                picture: picture, side: side, dark: container.traitCollection.userInterfaceStyle == .dark
            )
            // On the card, centred: it rides the card's moves — a text
            // post's card slides into its bubble's corner as it fades.
            let card = marker.card
            twin.center = CGPoint(x: card.bounds.midX, y: card.bounds.midY)
            twin.autoresizingMask = [
                .flexibleLeftMargin, .flexibleRightMargin, .flexibleTopMargin, .flexibleBottomMargin,
            ]
            card.addSubview(twin)
            faceTwins[id] = twin
        }
        if let featuring = marker as? any MapFeaturingMarker {
            featuring.featuredHalo.facePose = MapFeaturedHalo.FacePose(side: side)
            featuring.featuredHalo.onFootprintChange = { [weak self] in self?.featuredFootprintChanged(id) }
        }
        let host = MapboxFeaturedHost(marker: marker)
        host.markerOffset = pose?.offset ?? .zero
        host.hold()
        let annotation = ViewAnnotation(coordinate: entry.marker.coordinate, view: host)
        annotation.allowOverlap = true
        annotation.ignoreCameraPadding = true
        annotation.variableAnchors = [ViewAnnotationAnchorConfig(anchor: .center)]
        mapView.viewAnnotations.add(annotation)
        featuredHosts[id] = (host, annotation)
        featuredRooms[id] = CGSize(width: side, height: side)
        wireTaps(of: entry)
        accessibility.setNeedsRebuild()
        logHandover(id, "place", side: side)
    }

    func isTwinOnScreen(_ id: String) -> Bool {
        isViewOnScreen(id)
    }

    func setFaceHidden(_ hidden: Bool, _ id: String) {
        faces?.setState(MapboxMarkerLayerSpec.featuredKey, hidden, for: id, applied: nil)
        logHandover(id, hidden ? "hide-face" : "show-face", side: nil)
    }

    /// The fold lands on the face as it will stand when it comes back: its
    /// spring's resting size (a pass made it large while it was hidden). A
    /// text post's card, which does not reshape, eases there with its fold.
    func prepareFold(_ id: String) {
        guard let faces, let pose = faces.model.pose(of: id), pose.restingDiameter > 1,
              let marker = featuredHosts[id]?.host.marker else { return }
        let side = CGFloat(pose.restingDiameter)
        guard let featuring = marker as? any MapFeaturingMarker else { return }
        featuring.featuredHalo.facePose = MapFeaturedHalo.FacePose(side: side)
        if let twin = faceTwins[id] {
            twin.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            twin.layer.shadowPath = UIBezierPath(ovalIn: twin.bounds).cgPath
            UIView.animate(
                withDuration: MapFaceTwinView.fade, delay: MapFaceTwinView.foldDelay, options: [.beginFromCurrentState]
            ) { twin.alpha = 1 }
        }
        let card = marker.card
        guard !featuring.featuredHalo.isGrown, abs(card.bounds.width - side) > 0.01 else { return }
        card.restingCornerOverride = side / 2
        UIView.animate(springDuration: 0.5, bounce: 0, options: [.beginFromCurrentState]) {
            card.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            card.setCornerRadius(side / 2)
            card.layoutIfNeeded()
        }
        logHandover(id, "fold-to", side: side)
    }

    func dismissView(_ id: String) {
        guard let featured = featuredHosts.removeValue(forKey: id) else { return }
        featured.annotation.remove()
        let marker = featured.host.marker
        marker.removeFromSuperview()
        marker.transform = .identity
        if let featuring = marker as? any MapFeaturingMarker {
            featuring.featuredHalo.facePose = nil
            featuring.featuredHalo.onFootprintChange = nil
        }
        poseAsMarker(marker)
        faceTwins.removeValue(forKey: id)?.removeFromSuperview()
        featuredRooms[id] = nil
        if let entry = store.entry(id) { unwireTaps(of: entry) }
        store.featuringEnded(id)
        accessibility.setNeedsRebuild()
        logHandover(id, "remove", side: nil)
    }

    func roomChanged() {
        faces?.setNeedsFrame()
    }

    // `releaseView`, `afterNextFrame`, `afterFold` and `isViewOnScreen` are
    // the symbol layer's own (`MapboxCanvas+Featured`).
}

// MARK: - QA

extension LaunchArgument {
    /// `-map-faces-featured-run`: the featured post's handover over the faces,
    /// scripted — a rest, a small pan, a slow pan across posts, a jump — each
    /// rendered frame of a handover logged (`MAPFACES frame`), the faces whose
    /// centre a grown view covers counted (#2629).
    static let mapFacesFeaturedRun = LaunchArgument("-map-faces-featured-run")
    /// With `-map-faces-featured-run`: after the first rest, the featured post
    /// is opened (its hero), and the run stops there — pair it with
    /// `-maps-demo-grab` for the way back.
    static let mapFacesFeaturedOpen = LaunchArgument("-map-faces-featured-open")
    /// With `-map-faces-featured-run`: `<lat>,<lng>`, where the run starts
    /// (a photo post's place, say) instead of the mock's Paris posts.
    static let mapFacesFeaturedAt = LaunchArgument("-map-faces-featured-at")
}

extension MapboxCanvas {
    /// The featured run (`-map-faces-featured-run`): over the mock's Paris
    /// posts at zoom 13 — a rest (an unfold), a 12 pt pan (the pick stays),
    /// a slow pan across the posts (the live pick hands over while the map
    /// moves), a quick move and a rest (a fold, an unfold), then back.
    func runFeaturedQA() async {
        await pause(6)
        let given = LaunchArgument.mapFacesFeaturedAt.value()?.split(separator: ",").compactMap { Double($0) }
        let start = given.flatMap { $0.count == 2 ? CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) : nil }
            ?? CLLocationCoordinate2D(latitude: 48.857, longitude: 2.340)
        let east = CLLocationCoordinate2D(latitude: 48.848, longitude: 2.366)
        let south = CLLocationCoordinate2D(latitude: 48.828, longitude: 2.372)
        let steps: [(String, CLLocationCoordinate2D, MapCameraMotion, Double)] = [
            ("rest", start, .instant, 4),
            ("small-pan", CLLocationCoordinate2D(latitude: start.latitude, longitude: start.longitude + 0.001),
             .ease(duration: 0.4, curve: .easeInOut), 3),
            ("slow-pan", east, .ease(duration: 4, curve: .easeInOut), 4),
            ("quick-move", south, .ease(duration: 0.7, curve: .easeInOut), 4),
            ("back", start, .ease(duration: 1, curve: .easeInOut), 4),
        ]
        for (name, centre, motion, hold) in steps {
            print("MAPFACES featured-run step=\(name) frame=\(faces?.frameCount ?? 0)")
            camera(centre, zoom: 13, motion)
            await pause(hold)
            logFeaturedRoom(name)
            if LaunchArgument.mapFacesFeaturedOpen.isPassed(), let id = facesHandover.roomID,
               let entry = store.entry(id) {
                print("MAPFACES featured-run open id=\(id) frame=\(faces?.frameCount ?? 0)")
                selectMarker(entry.marker)
                await pause(10)
                break
            }
        }
        print("MAPFACES featured-run done")
    }

    /// At a rest: the featured face, its view's room, and the face centres
    /// under the view — none, once the springs rest.
    private func logFeaturedRoom(_ step: String) {
        guard let faces, let slots = faces.slots(camera: map.cameraState) else { return }
        let id = facesHandover.roomID ?? "none"
        let room = facesRoom ?? .zero
        var covered = 0
        if let featured = featuredHosts[id] {
            let card = featured.host.marker.card
            let frame = card.convert(card.bounds, to: mapView)
            covered = slots.count { $0.id != id && frame.contains($0.centre) }
        }
        print(String(
            format: "MAPFACES featured-room step=%@ id=%@ room=%.0fx%.0f faces=%d covered=%d", step, id,
            Double(room.width), Double(room.height), slots.count { !$0.isDot }, covered
        ))
    }

    /// Whether the handover's frames are logged.
    static let logsHandover = LaunchArgument.mapFacesFeaturedRun.isPassed()
        || LaunchArgument.mapIconHudLog.isPassed()

    func logHandover(_ id: String, _ step: String, side: CGFloat?) {
        guard Self.logsHandover, let faces else { return }
        print(String(
            format: "MAPFACES handover step=%@ id=%@ frame=%d side=%.1f", step, id, faces.frameCount,
            Double(side ?? 0)
        ))
    }

    /// One rendered frame while a featured view stands (QA): for each, its
    /// phase, whether its face was drawn, whether the view showed and its
    /// size against the face's, and how many face centres the view covers.
    func logFacesFrame() {
        guard Self.logsHandover, let faces, !featuredHosts.isEmpty else { return }
        let slots = faces.slots(camera: map.cameraState) ?? []
        for (id, featured) in featuredHosts {
            let host = featured.host
            let card = host.marker.card
            let size = card.layer.presentation()?.bounds.size ?? card.bounds.size
            let frame = card.convert(
                CGRect(x: card.bounds.midX - size.width / 2, y: card.bounds.midY - size.height / 2,
                       width: size.width, height: size.height), to: mapView
            )
            let shown = host.window != nil && !host.isHidden && !host.content.isHidden
            let covered = shown ? slots.filter { $0.id != id && frame.insetBy(dx: 1, dy: 1).contains($0.centre) } : []
            let face = faces.model.pose(of: id)
            // Whether the face would show on screen at all (a view whose
            // anchor left the screen is hidden by Mapbox, as the face is).
            let radius = (face?.diameter ?? 0) / 2
            let onScreen = store.entry(id).flatMap { facesPoint(for: $0.marker.coordinate) }.map { anchor in
                let centre = CGPoint(x: anchor.x + (face?.offset.dx ?? 0), y: anchor.y + (face?.offset.dy ?? 0))
                return mapView.bounds.insetBy(dx: -radius, dy: -radius).contains(centre)
            } ?? false
            let phase = facesHandover.phases[id].map { "\($0)" } ?? "none"
            let format = "MAPFACES frame=%d id=%@ phase=%@ face_drawn=%d view_shown=%d view=%.1fx%.1f "
                .appending("face=%.1f covered=%d on_screen=%d")
            print(String(
                format: format, faces.frameCount, id, phase, faces.drawnIDs.contains(id) ? 1 : 0, shown ? 1 : 0,
                Double(size.width), Double(size.height), face?.diameter ?? 0, covered.count, onScreen ? 1 : 0
            ))
        }
    }
}
#endif
