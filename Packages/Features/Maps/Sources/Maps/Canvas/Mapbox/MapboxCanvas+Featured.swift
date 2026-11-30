#if DEBUG
import LaunchArguments
@preconcurrency import MapboxMaps
import UIKit

// The featured post on Mapbox (#2612): one view annotation on its marker,
// handed over from the layer in the spike's order, and a marker hidden for a
// transition. Over the symbol layer (flag off): by feature state
// (`MapFeaturedHandover`), a stand-in holding the marker's place on the way
// back. Over the packed faces (#2629): by instance flag
// (`MapFacesHandover`, `MapboxCanvas+FacesFeatured`), no stand-in.

extension MapboxCanvas {
    // MARK: - MapCanvas: the featured view

    /// Off under `-map-no-featured`, and under `-map-top-three`, whose three
    /// discs replace it (#2637).
    static let showsFeatured = !DebugFlags.isOn("-map-no-featured") && !showsTopThree

    /// `marker` is featured now (nil: none is). The one before folds — the
    /// host calls its `setFeatured(false)` — and its view leaves once its
    /// marker is drawn again; the new one's view goes on its marker first,
    /// held, and unfolds once the marker under it is hidden.
    func setFeaturedMarker(_ marker: (any MapMarker)?) {
        // `-map-no-featured`: no preview at all, every post stays a marker
        // (the owner, to judge the faces without it, 2026-11-30).
        guard Self.showsFeatured else { return }
        let id = marker.flatMap { store.id(of: $0) }
        guard id != featuredID else { return }
        let before = featuredID
        featuredID = id
        if faces != nil {
            if let before { facesHandover.fold(before) }
            if let id { facesHandover.unfold(id) }
            return
        }
        if let before { handover.fold(before) }
        if let id { handover.unfold(id) }
    }

    /// The model view featuring `marker`, while its view stands — featured,
    /// or folding back.
    func featuredView(for marker: any MapMarker) -> (any MapFeaturingMarker)? {
        guard let id = store.id(of: marker), let featured = featuredHosts[id] else { return nil }
        return featured.host.marker as? any MapFeaturingMarker
    }

    // MARK: - MapCanvas: a marker hidden while its twin flies

    /// Hides or shows `marker` for a transition.
    ///
    /// - **The featured post** hides its view (`content`; Mapbox owns the
    ///   annotation's `isHidden`), in the transaction the card comes or goes.
    /// - **A layer marker** hides by feature state. On the way back, a
    ///   STAND-IN — the marker's own bitmap, a view — holds its place until
    ///   the layer has drawn it again: the state shows on Mapbox's next frame,
    ///   not in the card's transaction (the spike: 2 frames; without it the
    ///   landing card left a gap).
    func setMarkerHidden(_ hidden: Bool, for marker: any MapMarker) {
        guard let id = store.id(of: marker) else { return }
        if hidden { concealedIDs.insert(id) } else { concealedIDs.remove(id) }
        if let featured = featuredHosts[id] {
            featured.host.content.isHidden = hidden
        }
        // A face hides by its instance flag, drawn in the next frame: no
        // stand-in (#2626 filmed no gap on the phone without one).
        if let faces {
            faces.setState(MapboxMarkerLayerSpec.concealedKey, hidden, for: id, applied: nil)
            return
        }
        if !hidden, featuredHosts[id] == nil { holdPlace(of: id) }
        layer.setState(MapboxMarkerLayerSpec.concealedKey, hidden, for: id) { [weak self] in
            guard let self, !hidden else { return }
            // The frame after the state is taken draws the marker; the
            // stand-in leaves after it.
            afterNextFrame { [weak self] in
                self?.afterNextFrame { [weak self] in
                    self?.standIns.removeValue(forKey: id)?.removeFromSuperview()
                }
            }
        }
    }

    private func holdPlace(of id: String) {
        guard let entry = store.entry(id), entry.inSource else { return }
        standIns.removeValue(forKey: id)?.removeFromSuperview()
        let standIn = UIImageView(image: store.picture(of: entry))
        standIn.isUserInteractionEnabled = false
        standIn.center = mapView.convert(point(for: entry.marker.coordinate), from: container)
        // ⚠️ UNDER THE VIEW ANNOTATIONS, as the layer marker it stands for:
        // over them, it covered the featured bubble for its frames.
        if let metal = mapView.subviews.first(where: { $0.layer is CAMetalLayer }) {
            mapView.insertSubview(standIn, aboveSubview: metal)
        } else {
            container.addSubview(standIn)
        }
        standIns[id] = standIn
    }

    // MARK: - Prewarm

    /// Builds the bubble's glass and a view annotation once, off sight, so
    /// the first featured post does not pay for them in its unfold (the
    /// spike: one 41–52 ms frame on the owner's phone).
    func prewarmFeatured() {
        guard Self.showsFeatured else { return }
        let bubble = MapTextBubbleView()
        bubble.markerSide = PinCardView.Face.text.side * MapFeaturedHalo.scale
        bubble.setGlass(true)
        bubble.setWordsShown(true)
        bubble.alpha = 0.02
        bubble.isUserInteractionEnabled = false
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
        host.addSubview(bubble)
        bubble.frame = host.bounds
        // Over the faces (#2629), a media post's unfold grows a card from the
        // face's circle onto the tile: its first mask and layout, here.
        if faces != nil {
            let card = PinCardView(frame: CGRect(x: 0, y: 0, width: 48, height: 48))
            card.setFace(.media)
            card.restingCornerOverride = 24
            card.bounds = CGRect(x: 0, y: 0, width: 168, height: 168)
            card.restingCornerOverride = nil
            card.alpha = 0.02
            card.isUserInteractionEnabled = false
            host.addSubview(card)
            card.layoutIfNeeded()
        }
        let annotation = ViewAnnotation(coordinate: map.cameraState.center, view: host)
        annotation.allowOverlap = true
        mapView.viewAnnotations.add(annotation)
        afterNextFrame { [weak self] in
            self?.afterNextFrame {
                annotation.remove()
            }
        }
    }

    // MARK: - Frames

    /// Runs `body` once the map has drawn its next frame — asking for one, as
    /// an idle map draws none, and giving up after 100 ms (a map off-window
    /// draws nothing), so no handover waits forever.
    ///
    /// ⚠️ WITH THE FACES, A FRAME DRAWN AFTER THE WAIT BEGAN. Mapbox's
    /// "frame finished" can arrive after the main thread has run on: a flag
    /// set in between was not in that frame, and a fold took its view away in
    /// the very frame its face came back — none of the two drawn (filmed,
    /// #2629). The faces count the frames they draw; a wait is due on the
    /// first finish after one more of them.
    func afterNextFrame(_ body: @escaping @MainActor () -> Void) {
        frameWaiters.append((target: (faces?.frameCount ?? -1) + 1, body: body))
        map.triggerRepaint()
        frameWaitToken += 1
        let token = frameWaitToken
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(100))
            guard let self, self.frameWaitToken == token, !self.frameWaiters.isEmpty else { return }
            self.renderedFrame(force: true)
        }
    }

    /// The map drew a frame: whatever waited for it runs — with the faces,
    /// what waited for a frame they have drawn since (`force`: everything,
    /// the map drawing none).
    func renderedFrame(force: Bool = false) {
        guard !frameWaiters.isEmpty else { return }
        let drawn = faces?.frameCount ?? 0
        let due = frameWaiters.filter { force || $0.target <= drawn }
        guard !due.isEmpty else { return }
        frameWaiters.removeAll { force || $0.target <= drawn }
        due.forEach { $0.body() }
    }
}

// MARK: - The handover's steps

extension MapboxCanvas: MapFeaturedHandoverSteps {
    func placeView(_ id: String) {
        guard let entry = store.entry(id) else { return }
        let host = MapboxFeaturedHost(marker: entry.view)
        host.hold()
        let annotation = ViewAnnotation(coordinate: entry.marker.coordinate, view: host)
        annotation.allowOverlap = true
        annotation.ignoreCameraPadding = true
        annotation.variableAnchors = [ViewAnnotationAnchorConfig(anchor: .center)]
        mapView.viewAnnotations.add(annotation)
        featuredHosts[id] = (host, annotation)
        wireTaps(of: entry)
        accessibility.setNeedsRebuild()
    }

    func isViewOnScreen(_ id: String) -> Bool {
        guard let host = featuredHosts[id]?.host else { return false }
        return !host.isHidden && host.window != nil
    }

    func setMarkerFeatured(_ featured: Bool, _ id: String, applied: @escaping @MainActor () -> Void) {
        if !featured { store.redrawAtRest(id) }
        layer.setState(MapboxMarkerLayerSpec.featuredKey, featured, for: id, applied: applied)
    }

    func releaseView(_ id: String) {
        featuredHosts[id]?.host.release()
        // Over a face (#2629): the face it wore fades as the view grows.
        if let twin = faceTwins[id] {
            UIView.animate(withDuration: MapFaceTwinView.fade, delay: 0, options: [.beginFromCurrentState]) {
                twin.alpha = 0
            }
        }
    }

    func removeView(_ id: String) {
        guard let featured = featuredHosts.removeValue(forKey: id) else { return }
        featured.annotation.remove()
        let marker = featured.host.marker
        marker.removeFromSuperview()
        marker.transform = .identity
        if let entry = store.entry(id) { unwireTaps(of: entry) }
        store.featuringEnded(id)
        accessibility.setNeedsRebuild()
    }

    /// The halo's fold is over: the bubble's spring (0.5 s) or the grown
    /// card's swell and spring (0.1 + 0.4 s), with a little room.
    func afterFold(_ id: String, _ body: @escaping @MainActor () -> Void) {
        let motion = MapFeaturedHalo.motion
        let seconds = max(0.5, motion.swellDuration + motion.shrink.duration) + 0.1
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            body()
        }
    }

    /// The featured view's own taps (our recogniser, not the layer's): the
    /// model view's instant tap and touch-down, as on MapKit.
    func wireTaps(of entry: MapboxMarkerStore.Entry) {
        let marker = entry.marker
        let picture: () -> UIImage? = { [weak view = entry.view] in view?.card.imageView.image }
        let didTap: () -> Void = { [weak self] in
            guard let self else { return }
            delegate?.canvas(self, didTap: marker, picture: picture())
        }
        if let view = entry.view as? MapAnnotationView {
            view.onSelect = didTap
            view.onTouchDown = { [weak self] in
                guard let self else { return }
                delegate?.canvas(self, touchDownOn: marker)
            }
            view.onTouchEnd = { [weak self] cancelled in
                guard let self else { return }
                delegate?.canvas(self, touchEndedOn: marker, cancelled: cancelled)
            }
        } else if let view = entry.view as? MapClusterAnnotationView {
            view.onSelect = didTap
        }
    }

    func unwireTaps(of entry: MapboxMarkerStore.Entry) {
        if let view = entry.view as? MapAnnotationView {
            view.onSelect = nil
            view.onTouchDown = nil
            view.onTouchEnd = nil
        } else if let view = entry.view as? MapClusterAnnotationView {
            view.onSelect = nil
        }
    }
}

// MARK: - The marker store's host

extension MapboxCanvas: MapboxMarkerStoreHost {
    func isFeaturing(_ id: String) -> Bool { featuredHosts[id] != nil }

    func didFirstDraw(_ markers: [any MapMarker]) {
        // `-map-icon-hud-log`: each marker the layer draws, its face's post
        // and kind — what a capture centres the map on.
        if LaunchArgument.mapIconHudLog.isPassed() {
            for marker in markers {
                guard let pin = MapsViewController.featuredPin(of: marker) else { continue }
                print(String(
                    format: "MAPBOXMARKER %@ kind=%@ cover=%@ at=%.5f,%.5f", pin.postID.rawValue, "\(pin.kind)",
                    pin.thumbnailURL?.host() ?? "-", marker.coordinate.latitude, marker.coordinate.longitude
                ))
            }
        }
        delegate?.canvas(self, didShow: markers)
        accessibility.setNeedsRebuild()
    }
}
#endif
