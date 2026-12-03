@preconcurrency import MapboxMaps
import UIKit

// The Mapbox map's set-up and its events (#2612): the base style, the
// gestures and ornaments, the camera's moves and the rest signal, the taps.

extension MapboxCanvas {
    // MARK: - Set-up

    /// The map's frame rate: up to 120 Hz.
    static let mapFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 120)

    /// The map's options, once.
    ///
    /// - **Double-tap zoom off**: a marker tap otherwise waits for the double
    ///   tap to fail — 377 ms on the owner's phone, 21 ms without (the spike).
    /// - **No pitch by hand**: the map is flat, as MapKit's (3D is off) —
    ///   unless `-map-zoom-tilt` (#2668) tilts it with the zoom; the viewer
    ///   never tilts it with two fingers either way.
    /// - **120 Hz**: MapKit pans at 120 Hz on a ProMotion phone, and the owner
    ///   compares the two side by side; Mapbox draws only while the camera
    ///   moves, so a resting map costs nothing more, and the spike measured it
    ///   at half MapKit's CPU at 60 Hz, which leaves the room.
    /// - **`.sync` presentation**: the featured view rides its marker in the
    ///   map's own frame (Mapbox's documented mode for views on the camera;
    ///   the spike filmed no lag either way and no cost).
    /// - **The logo and (i)** inside the map where the bars leave them
    ///   readable (Mapbox's terms): top left and top right, under the bar's
    ///   items — the bottom belongs to the tab bar and the filter pills.
    func configureMapView() {
        mapView.gestures.options.doubleTapToZoomInEnabled = false
        mapView.gestures.options.pitchEnabled = false
        // ⚠️ NO HEIGHT CONSTRAINT: Mapbox's default keeps the flat world's
        // height on screen, and at world zoom that pinned the globe's centre
        // to the equator — a fly home to Paris at 40 000 km landed over the
        // Gulf of Guinea, and the globe could not be turned north.
        map.setConstrainMode(.none)
        mapView.gestures.delegate = self
        mapView.preferredFrameRateRange = Self.mapFrameRateRange
        mapView.presentationTransactionMode = .sync
        var ornaments = mapView.ornaments.options
        ornaments.scaleBar.visibility = .hidden
        ornaments.logo.position = .topLeading
        ornaments.logo.margins = CGPoint(x: 12, y: 6)
        ornaments.attributionButton.position = .topTrailing
        ornaments.attributionButton.margins = CGPoint(x: 8, y: 2)
        ornaments.compass.position = .topTrailing
        ornaments.compass.margins = CGPoint(x: 10, y: 40)
        ornaments.compass.visibility = .adaptive
        mapView.ornaments.options = ornaments
        let touchDown = MapboxTouchDownRecognizer { [weak self] in self?.countryLayer.onTouchDown?() }
        mapView.addGestureRecognizer(touchDown)
        motionMeter.install(on: mapView)
        configureFaces()
        // VoiceOver's elements (#2614): built now, so the logo is labelled and
        // a VoiceOver turned on later is heard.
        _ = accessibility
        countryLayer.flags.onSettled = { [weak self] in self?.accessibility.setNeedsRebuild() }
        container.onLayout = { [weak self] in self?.containerDidLayOut() }
        container.onAppearance = { [weak self] in self?.applyLight() }
        container.onWindow = { [weak self] inWindow in if inWindow { self?.map.triggerRepaint() } }
    }

    func observeMap() {
        map.onStyleLoaded.observe { [weak self] _ in
            self?.styleDidLoad()
        }.store(in: &cancelables)
        map.onRenderFrameFinished.observe { [weak self] _ in
            self?.renderedFrame()
        }.store(in: &cancelables)
        map.onMapLoadingError.observe { error in
            // ⚠️ NEVER THE TOKEN: a rejected one reads 401/403 here, and the
            // message can carry the URL it was sent with.
            print("[mapbox] map loading error type=\(error.type) message=\(Self.redacted(error.message))")
        }.store(in: &cancelables)
        installTaps()
    }

    /// The base, the markers' layer and the countries under it — again after
    /// a style reload — and the featured view's prewarm.
    private func styleDidLoad() {
        applyBaseStyle()
        // The base's configuration has no 3D: the tilt's objects again.
        zoomTilt?.styleReloaded()
        do {
            try map.setProjection(StyleProjection(name: .globe))
        } catch {
            print("[mapbox] globe projection not taken: \(error)")
        }
        let wasInstalled = layer.isInstalled
        do {
            try layer.install()
        } catch {
            print("[mapbox] marker layer not installed: \(error)")
        }
        if !wasInstalled, layer.isInstalled { store.reinstall() }
        countryLayer.styleDidLoad(dark: container.traitCollection.userInterfaceStyle == .dark)
        applyDepthBound()
        if !isStyleLoaded {
            isStyleLoaded = true
            prewarmFeatured()
            #if DEBUG
            startFacesQAIfAsked()
            startZoomTiltQAIfAsked()
            #endif
        }
    }

    private func applyBaseStyle() {
        let dark = container.traitCollection.userInterfaceStyle == .dark
        let configs = style.configuration(dark: dark).mapValues(\.any)
        do {
            try map.setStyleImportConfigProperties(for: MapboxBaseStyle.importID, configs: configs)
        } catch {
            print("[mapbox] base style not taken: \(error)")
        }
    }

    /// Light or dark: the light the map is lit by.
    func applyLight() {
        guard isStyleLoaded else { return }
        let dark = container.traitCollection.userInterfaceStyle == .dark
        try? map.setStyleImportConfigProperty(
            for: MapboxBaseStyle.importID, config: "lightPreset", value: MapboxBaseStyle.lightPreset(dark: dark)
        )
        countryLayer.setDark(dark)
        faces?.setDark(dark)
    }

    private func containerDidLayOut() {
        guard container.bounds.width > 0, container.bounds.height > 0, let pending = pendingCamera else { return }
        pendingCamera = nil
        pending()
    }

    static func redacted(_ message: String) -> String {
        var text = message
        for pattern in ["pk\\.[A-Za-z0-9._-]+", "sk\\.[A-Za-z0-9._-]+", "access_token=[^&\\s]+"] {
            text = text.replacingOccurrences(of: pattern, with: "<redacted>", options: .regularExpression)
        }
        return text
    }

    // MARK: - The camera's moves

    /// Moves the camera. An instant move is a step (will move, then rest);
    /// an engine-standard one eases when short and flies when it goes far
    /// (`MapboxCameraMath.isFlight`); timed ones are what they say.
    func move(to target: CameraOptions, motion: MapCameraMotion) {
        // The tilt's rule (#2668): an instant move takes its zoom's pitch, an
        // animation none — the rule tilts it frame by frame.
        let target = tiltedTarget(target, instant: motion == .instant)
        switch motion {
        case .instant:
            map.setCamera(to: target)
            noteInstantMove()
        case .standard:
            let state = map.cameraState
            let from = map.point(for: state.center)
            let to = target.center.map { map.point(for: $0) } ?? from
            let width = max(Double(container.bounds.width), 1)
            let screens = to.x < 0 ? 3 : hypot(Double(to.x - from.x), Double(to.y - from.y)) / width
            let toZoom = Double(target.zoom ?? state.zoom)
            if MapboxCameraMath.isFlight(fromZoom: Double(state.zoom), toZoom: toZoom, screens: screens) {
                animate { mapView.camera.fly(to: target, completion: $0) }
            } else {
                animate {
                    mapView.camera.ease(to: target, duration: MapboxCameraMath.standardEaseDuration, completion: $0)
                }
            }
        case .ease(let duration, let curve):
            animate { mapView.camera.ease(to: target, duration: duration, curve: curve, completion: $0) }
        case .fly(let duration):
            animate { mapView.camera.fly(to: target, duration: duration, completion: $0) }
        }
        // The edge zoom's glide gives way (#2668).
        edgeZoom?.interrupt()
    }

    /// One camera animation: moving from its start, at rest once it — and
    /// every other move — is over. A cancelled one completes too.
    private func animate(_ start: (@escaping AnimationCompletion) -> Cancelable) {
        beginMoving()
        _ = start { [weak self] _ in
            MainActor.assumeIsolated { self?.endMoving() }
        }
    }

    private func noteInstantMove() {
        guard movers == 0 else { return }
        if !instantRestPending {
            instantRestPending = true
            delegate?.canvasWillMove(self)
            // At rest on the next turn, after every step this turn took.
            Task { @MainActor [weak self] in
                guard let self else { return }
                instantRestPending = false
                guard movers == 0 else { return }
                delegate?.canvasDidRest(self)
                accessibility.setNeedsRebuild()
            }
        }
    }

    func beginMoving() {
        movers += 1
        guard movers == 1 else { return }
        watchForLostRest()
        // The three keep their sizes while the map moves (#2637), and the
        // map draws at its full rate again (`facesPaceChanged`).
        topThreeRest.cancel()
        if faces != nil { mapView.preferredFrameRateRange = Self.mapFrameRateRange }
        // Measured every frame until the rest (#2621).
        motionMeter.start()
        guard !instantRestPending else { return }
        delegate?.canvasWillMove(self)
    }

    /// ⚠️ A REST THAT NEVER COMES IS A DEAD MAP: the pick, the query and the
    /// clustering all wait for it. Should a gesture or an animation never
    /// report its end, a camera that has not moved for 2 s with nothing
    /// animating it is at rest.
    private func watchForLostRest() {
        Task { @MainActor [weak self] in
            var still = 0
            var last: [Double] = []
            while let self, self.movers > 0 {
                try? await Task.sleep(for: .milliseconds(500))
                let state = self.map.cameraState
                let now = [state.center.latitude, state.center.longitude, Double(state.zoom), state.bearing]
                still = now == last && self.mapView.camera.cameraAnimators.isEmpty ? still + 1 : 0
                last = now
                if still >= 4, self.movers > 0 {
                    self.movers = 1
                    self.endMoving()
                }
            }
        }
    }

    /// ⚠️ THE REST IS OURS, NOT `onMapIdle`: Mapbox's idle also waits for every
    /// tile, so calm motion's pick (#2599) waited on the network. At rest is
    /// the gesture's end, its deceleration's end and every animation's
    /// completion.
    func endMoving() {
        movers = max(0, movers - 1)
        guard movers == 0 else { return }
        motionMeter.stop()
        applyDepthBound()
        // At rest: the faces' last pass runs at the exact camera (#2628).
        faces?.setNeedsFrame()
        scheduleTopThreePick()
        delegate?.canvasDidRest(self)
        accessibility.setNeedsRebuild()
    }

    // MARK: - Taps

    /// `TapInteraction` on the markers' layer (the featured view takes its
    /// own, `wireTaps`), on the flags' and the countries' layers, and on the
    /// map itself, at sea. Mapbox asks the topmost feature first — a marker,
    /// then a flag, then the country — and the map last, when none took it.
    private func installTaps() {
        // Mapbox calls interactions on the main queue, from its gestures.
        // The faces take their taps with our recogniser (`configureFaces`).
        if faces == nil { installMarkerTap() }
        installCountryTaps()
        AnyCancelable(map.addInteraction(TapInteraction { [weak self] context in
            MainActor.assumeIsolated {
                guard let self, !self.isOverFeatured(context.point) else { return }
                self.countryLayer.mapTapped(at: context.coordinate)
            }
            return false
        })).store(in: &cancelables)
    }

    private func installMarkerTap() {
        let markerTap = TapInteraction(.layer(MapboxMarkerLayerSpec.layerID)) { [weak self] feature, context in
            guard let self, case .string(let id)?? = feature.properties["id"] else { return false }
            return MainActor.assumeIsolated { self.layerMarkerTapped(id, at: context.point) }
        }
        AnyCancelable(map.addInteraction(markerTap)).store(in: &cancelables)
    }

    /// A layer marker was tapped — unless the featured view stands on it, or
    /// over the point (its bubble overflows onto other markers): the view's
    /// own recogniser has that tap.
    private func layerMarkerTapped(_ id: String, at point: CGPoint) -> Bool {
        guard featuredHosts[id] == nil, !isOverFeatured(point), let entry = store.entry(id) else { return true }
        delegate?.canvas(self, didTap: entry.marker, picture: entry.view.card.imageView.image)
        return true
    }
}

extension MapboxCanvas {
    /// A flag disc's tap, and a country's (#2613). Over a featured view, the
    /// view's own recogniser has the tap: the layers take it and do nothing.
    func installCountryTaps() {
        let flagTap = TapInteraction(.layer(MapboxCountryFlagSpec.layerID)) { [weak self] feature, context in
            guard let self, let code = Self.countryCode(of: feature) else { return false }
            return MainActor.assumeIsolated {
                if !self.isOverFeatured(context.point) { self.countryLayer.flagTapped(code) }
                return true
            }
        }
        AnyCancelable(map.addInteraction(flagTap)).store(in: &cancelables)
        let countryTap = TapInteraction(.layer(MapboxCountrySpec.fillLayerID)) { [weak self] feature, context in
            guard let self else { return false }
            let code = Self.countryCode(of: feature)
            return MainActor.assumeIsolated {
                guard !self.isOverFeatured(context.point) else { return true }
                self.countryLayer.countryTapped(code, at: context.coordinate)
                return true
            }
        }
        AnyCancelable(map.addInteraction(countryTap)).store(in: &cancelables)
    }

    /// The ISO code a country's (or a flag's) feature carries.
    nonisolated static func countryCode(of feature: FeaturesetFeature) -> String? {
        guard case .string(let code)?? = feature.properties[MapboxCountrySpec.codeKey] else { return nil }
        return code
    }
}

extension MapboxCanvas {
    /// Whether `point` (in the map view) is on a featured view: its own
    /// recogniser takes that tap, and the map's must not take it too — a
    /// marker under the bubble, a country under the post.
    func isOverFeatured(_ point: CGPoint) -> Bool {
        featuredHosts.values.contains { featured in
            let host = featured.host
            return host.window != nil && host.point(inside: mapView.convert(point, to: host), with: nil)
        }
    }
}

// MARK: - Gestures: moving and at rest

extension MapboxCanvas: GestureManagerDelegate {
    // UIKit's gesture callbacks: on the main queue. A single tap moves
    // nothing — it is a tap, never a "will move" and a rest.
    nonisolated func gestureManager(_ gestureManager: GestureManager, didBegin gestureType: GestureType) {
        guard gestureType != .singleTap else { return }
        MainActor.assumeIsolated {
            countryLayer.onMapGesture?()
            beginMoving()
            // A pinch or a pan stops the edge zoom's glide (#2668).
            edgeZoom?.interrupt()
        }
    }

    nonisolated func gestureManager(
        _ gestureManager: GestureManager, didEnd gestureType: GestureType, willAnimate: Bool
    ) {
        guard gestureType != .singleTap, !willAnimate else { return }
        MainActor.assumeIsolated { endMoving() }
    }

    nonisolated func gestureManager(_ gestureManager: GestureManager, didEndAnimatingFor gestureType: GestureType) {
        guard gestureType != .singleTap else { return }
        MainActor.assumeIsolated { endMoving() }
    }
}

/// Reports a finger landing on the map, and takes nothing: it fails at once,
/// so every other gesture runs as if it were not there.
final class MapboxTouchDownRecognizer: UIGestureRecognizer {
    private let onTouchDown: @MainActor () -> Void

    init(onTouchDown: @escaping @MainActor () -> Void) {
        self.onTouchDown = onTouchDown
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        onTouchDown()
        state = .failed
    }
}
