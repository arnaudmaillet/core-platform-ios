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
    ///   The ground's own double tap zooms instead (#2924).
    /// - **Mapbox's quick zoom off**: it zooms in as the finger goes DOWN;
    ///   ours, up in like the edge zoom, takes its place (#2941,
    ///   `MapQuickZoomRule`).
    /// - **No pitch by hand**: the zoom tilts the map (#2668); the viewer
    ///   never tilts it with two fingers.
    /// - **120 Hz** on a ProMotion phone: Mapbox draws only while the camera
    ///   moves, so a resting map costs nothing more.
    /// - **`.sync` presentation**: Mapbox's documented mode for views on the
    ///   camera (#2612's featured view, gone since #2688); kept, as the spike
    ///   filmed no lag either way and no cost.
    /// - **The logo and (i)** inside the map where the bars leave them
    ///   readable (Mapbox's terms): bottom-left, just above the row, the (i)
    ///   in a secondary grey (#2921, `refreshCalmChrome`).
    func configureMapView() {
        mapView.gestures.options.doubleTapToZoomInEnabled = false
        mapView.gestures.options.quickZoomEnabled = false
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
        // Bottom-left, above the row, once the screen says where it is
        // (#2921, `refreshCalmChrome`).
        ornaments.logo.position = .bottomLeading
        ornaments.logo.margins = CGPoint(x: 12, y: 6)
        ornaments.attributionButton.position = .bottomLeading
        ornaments.attributionButton.margins = CGPoint(x: 8, y: 2)
        ornaments.compass.position = .topTrailing
        ornaments.compass.margins = CGPoint(x: 10, y: 40)
        ornaments.compass.visibility = .adaptive
        mapView.ornaments.options = ornaments
        applyInfoInk(animated: false)
        let touchDown = MapboxTouchDownRecognizer { [weak self] in
            // A touch against the app's move is a fight (#2935).
            self?.usageTouched()
            self?.countryLayer.onTouchDown?()
            // Any touch stops the MVP's automatic move at once (#2923).
            self?.stopCalmMove()
            // A touch catching the glide frees the map.
            self?.freeNavTouchedDown()
        }
        mapView.addGestureRecognizer(touchDown)
        mapView.addGestureRecognizer(fingerWatch)
        configureFaces()
        // VoiceOver's elements (#2614): built now, so the logo is labelled and
        // a VoiceOver turned on later is heard.
        _ = accessibility
        container.onLayout = { [weak self] in self?.containerDidLayOut() }
        container.onAppearance = { [weak self] in self?.applyLight() }
        container.onWindow = { [weak self] inWindow in
            // Off the window Mapbox ends its inertia; a steered glide too.
            if inWindow { self?.map.triggerRepaint() } else { self?.glideSteering.stop() }
        }
    }

    func observeMap() {
        map.onStyleLoaded.observe { [weak self] _ in
            self?.styleDidLoad()
        }.store(in: &cancelables)
        map.onMapLoadingError.observe { error in
            // ⚠️ NEVER THE TOKEN: a rejected one reads 401/403 here, and the
            // message can carry the URL it was sent with.
            print("[mapbox] map loading error type=\(error.type) message=\(Self.redacted(error.message))")
        }.store(in: &cancelables)
        // While it moves, every camera step (#2758): the host asks for the
        // new zoom's posts under the fingers, throttled.
        map.onCameraChanged.observe { [weak self] _ in
            guard let self, movers > 0 else { return }
            delegate?.canvasDidMove(self)
        }.store(in: &cancelables)
        // Every camera step, gesture or flight: the countries' threshold.
        map.onCameraChanged.observe { [weak self] change in
            self?.countryLayer.cameraDidChange(zoom: change.cameraState.zoom)
        }.store(in: &cancelables)
        installTaps()
    }

    /// The base, the markers' layer and the countries under it — again after
    /// a style reload — and the featured view's prewarm.
    private func styleDidLoad() {
        // ⚠️ LOADED BEFORE THE TILT'S OBJECTS ARE SET AGAIN: `setTiltObjects`
        // waits for the style, and the driver remembers what it asked for. A
        // map whose first camera is already tilted (a street-level region at
        // launch) otherwise kept its buildings flat until the next tilt (#2747).
        let isFirstLoad = !isStyleLoaded
        isStyleLoaded = true
        applyBaseStyle()
        // The base's configuration has no 3D: the tilt's objects again.
        zoomTilt.styleReloaded()
        do {
            try map.setProjection(StyleProjection(name: .globe))
        } catch {
            print("[mapbox] globe projection not taken: \(error)")
        }
        let wasInstalled = faces.isInstalled
        do {
            try faces.install()
            // The faces blur the map behind an icon: its drawable must be
            // readable (`MapFacesBackdrop`).
            MapFacesBackdrop.makeReadable(in: mapView)
        } catch {
            print("[mapbox] faces' layer not installed: \(error)")
        }
        if !wasInstalled, faces.isInstalled { store.reinstall() }
        countryLayer.styleDidLoad()
        // The MVP's own place labels (#2921): over the borders.
        installCalmPlaces()
        applyHiddenInBase()
        applyDepthBound()
        if isFirstLoad {
            #if DEBUG
            startFacesQAIfAsked()
            #endif
        }
    }

    private func applyBaseStyle() {
        #if DEBUG
        // The debug style picker's look, key by key (#2932).
        if let stylePicker, stylePicker.isOn {
            stylePicker.styleDidLoad()
            return
        }
        #endif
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
        #if DEBUG
        if let stylePicker, stylePicker.isOn {
            stylePicker.appearanceDidChange()
            applyCalmInk(dark: dark)
            faces.setDark(dark)
            return
        }
        #endif
        // The diet's palette is light's or dark's (#2921).
        applyBaseStyle()
        applyCalmInk(dark: dark)
        // The whole base was set again: the 3D objects as they were.
        zoomTilt.styleReloaded()
        faces.setDark(dark)
        layPlaceNames()
    }

    private func containerDidLayOut() {
        refreshCalmChrome()
        #if DEBUG
        stylePicker?.layOut(in: container.bounds, safe: container.safeAreaInsets)
        #endif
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
    ///
    /// The app's move holds the faces' layout (#2863, `PlacementFreeze`)
    /// when it keeps the zoom, the bearing and the pitch: the faces slide
    /// with the map, none comes or goes. Any other — or one that may not
    /// hold (`holdsFaces`) — lays them as the camera goes.
    ///
    /// The calm camera (#2923, `calmMove`): an `automatic` animated move —
    /// every one but the viewer's own —
    /// takes one of three shapes by distance, at most a second, north and
    /// the tilt kept.
    func move(to target: CameraOptions, motion: MapCameraMotion, holdsFaces: Bool = true, automatic: Bool = true) {
        if holdsFaces, keepsScale(target) { faces.holdLayout() } else { faces.releaseLayout() }
        if automatic, motion != .instant {
            let asked: TimeInterval? = switch motion {
            case .ease(let duration, _): duration
            default: nil
            }
            calmMove(to: target, asked: asked, holdsFaces: holdsFaces)
            edgeZoom?.interrupt()
            return
        }
        // The tilt's rule (#2668): an instant move takes its zoom's pitch, an
        // animation none — the rule tilts it frame by frame.
        let target = tiltedTarget(target, instant: motion == .instant)
        switch motion {
        case .instant:
            glideSteering.giveWay()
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

    /// Whether `target` keeps the camera's zoom, bearing and pitch: a pan,
    /// whose screen distances are the camera's now.
    private func keepsScale(_ target: CameraOptions) -> Bool {
        let state = map.cameraState
        let zoom = target.zoom.map { abs(Double($0) - Double(state.zoom)) <= PlacementFreeze.zoomTolerance } ?? true
        let bearing = target.bearing.map { abs($0 - state.bearing) < 0.01 } ?? true
        let pitch = target.pitch.map { abs(Double($0) - Double(state.pitch)) < 0.01 } ?? true
        return zoom && bearing && pitch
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
        // The move's cause, for the usage measure (#2935).
        usageMoveBegan()
        movers += 1
        // A steered glide gives way, as Mapbox's inertia does (#3213).
        glideSteering.giveWay()
        guard movers == 1 else { return }
        #if DEBUG
        MapZoomTimeline.gestureBegan()
        #endif
        watchForLostRest()
        // The three keep their sizes while the map moves (#2637), and the
        // map draws at its full rate again (`facesPaceChanged`).
        topThreeRest.cancel()
        topThreeLatch.inputChanged()
        #if DEBUG
        debugOverlay?.latchReset("the camera moved")
        #endif
        focusNav.mapMoved()
        placeNamesWillMove()
        mapView.preferredFrameRateRange = Self.mapFrameRateRange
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
        usageRested()
        #if DEBUG
        debugOverlay?.cameraRested()
        #endif
        #if DEBUG
        MapZoomTimeline.gestureEnded()
        #endif
        applyDepthBound()
        // The chrome where it rests (#2921): a held face on it is laid again.
        refreshCalmChrome()
        faces.clearChromeAtRest(camera: map.cameraState)
        // At rest: the faces' last pass runs at the exact camera (#2628).
        faces.setNeedsFrame()
        scheduleTopThreePick()
        focusNav.mapRested()
        freeNavRested()
        delegate?.canvasDidRest(self)
        layPlaceNames()
        accessibility.setNeedsRebuild()
    }

    // MARK: - Taps

    /// `TapInteraction` on the countries' layer, and on the map itself, at
    /// sea (the faces take theirs with our recogniser). Mapbox asks the
    /// country first and the map last, when none took it.
    private func installTaps() {
        // Mapbox calls interactions on the main queue, from its gestures.
        // The faces take their taps with our recogniser (`configureFaces`).
        installCountryTaps()
        AnyCancelable(map.addInteraction(TapInteraction { [weak self] context in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.countryLayer.mapTapped(at: context.coordinate)
            }
            return false
        })).store(in: &cancelables)
    }
}

extension MapboxCanvas {
    /// A country's tap (#2613).
    func installCountryTaps() {
        let countryTap = TapInteraction(.layer(MapboxCountrySpec.fillLayerID)) { [weak self] feature, context in
            guard let self else { return false }
            let code = Self.countryCode(of: feature)
            return MainActor.assumeIsolated {
                self.countryLayer.countryTapped(code, at: context.coordinate)
                return true
            }
        }
        AnyCancelable(map.addInteraction(countryTap)).store(in: &cancelables)
        // A disputed area belongs to nobody (#2772): its tap selects nothing —
        // no lift, no sheet — and never falls through to the atlas's country
        // under it (`MapboxCountryTap`'s fallback). Interactions are handled in
        // the features' rendering order: its layer is drawn above the
        // countries' fill, so it is asked first where a country overlaps it.
        let disputedTap = TapInteraction(.layer(MapboxCountrySpec.disputedFillLayerID)) { _, _ in true }
        AnyCancelable(map.addInteraction(disputedTap)).store(in: &cancelables)
    }

    /// The ISO code a country's feature carries.
    nonisolated static func countryCode(of feature: FeaturesetFeature) -> String? {
        guard case .string(let code)?? = feature.properties[MapboxCountrySpec.codeKey] else { return nil }
        return code
    }
}

// MARK: - Gestures: moving and at rest

extension MapboxCanvas: GestureManagerDelegate {
    // UIKit's gesture callbacks: on the main queue. A single tap moves
    // nothing — it is a tap, never a "will move" and a rest.
    nonisolated func gestureManager(_ gestureManager: GestureManager, didBegin gestureType: GestureType) {
        guard gestureType != .singleTap else { return }
        MainActor.assumeIsolated {
            // The viewer's pinches bring the edge zoom's hint (#2940).
            if gestureType == .pinch { pinchBegan() }
            countryLayer.onMapGesture?()
            // The viewer moves the map: the faces are laid again (#2863).
            faces.releaseLayout()
            // A pan, a pinch or a rotation: free, no face heard on the move —
            // but a pan's own under `-map-live-preview` (#3249).
            freeNavGestureBegan(gestureType)
            usageCause = .finger
            beginMoving()
            // A pinch or a pan stops the edge zoom's glide (#2668).
            edgeZoom?.interrupt()
        }
    }

    nonisolated func gestureManager(
        _ gestureManager: GestureManager, didEnd gestureType: GestureType, willAnimate: Bool
    ) {
        guard gestureType != .singleTap else { return }
        MainActor.assumeIsolated {
            if gestureType == .pinch { pinchEnded() }
            freeNavGestureEnded(gestureType, willAnimate: willAnimate)
            if !willAnimate { endMoving() }
        }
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
