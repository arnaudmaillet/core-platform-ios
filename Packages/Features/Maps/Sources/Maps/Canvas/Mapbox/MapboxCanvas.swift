import CoreLocation
import CoreModels
@preconcurrency import MapboxMaps
import MediaCore
import UIKit

/// The map's engine (#2612, step 4 of the epic #2607; the only one, in Debug
/// and Release, since #2675): a Mapbox `MapView` behind `MapCanvas`, drawing
/// the model the owner approved in #2610.
///
/// - **The base** (`MapboxBaseStyle`): Standard, faded (or monochrome), no
///   POI, transit or 3D, road labels for the owner to judge, the globe at
///   world zoom, `lightPreset` following light and dark mode.
/// - **Markers** (`MapboxMarkerStore`): the packed faces in Metal
///   (`MapFacesScene`, `MapboxCanvas+Faces`, #2628), the only markers since
///   #2676 — they pack and turn into dots, never cluster — the three most
///   popular in view drawn as bigger graded discs
///   (`MapboxCanvas+FacesTopThree`, #2637, #2645).
/// - **The edge zoom** (`MapboxCanvas+EdgeZoom`, #2668): with
///   `-map-edge-zoom`, a one-thumb zoom along either edge and its ruler.
/// - **The zoom tilt** (`MapboxCanvas+ZoomTilt`, #2668): with
///   `-map-zoom-tilt`, the pitch follows the zoom (`MapZoomTilt`), the 3D
///   buildings with it; the faces stay upright through the tilted camera.
/// - **The featured post** (`MapboxCanvas+Featured`): over the symbol layer
///   only, the one view, handed over from its layer marker in the spike's
///   order. The packed faces show none: the top three stand in its place.
/// - **Camera and events** (`MapboxCanvas+Events`): `fly`/`ease`, the rest
///   signal from the gesture's end and the animation's completion (never
///   `onMapIdle`, which waits for tiles), double-tap zoom off, 120 Hz.
/// - **Countries** (`MapboxCountryLayer`, #2613): our borders as a GeoJSON
///   source with the locked shade by feature state, the selected country's
///   lift approximated, the empty countries' flags in a symbol layer.
/// - **VoiceOver** (`MapboxAccessibility`, #2614): elements for the layer's
///   markers and flags, read from the centre.
/// - **Telemetry** (`MapboxTelemetry`, #2614): off until the viewer's
///   analytics consent says otherwise.
///
/// ⚠️ **MAPBOXCOMMON RUNS A LOCATION MANAGER OF ITS OWN**, telemetry off or
/// not (mapbox-maps-ios#2460, open; no public API stops it). Here it gets no
/// more than the app's own set-up gives: nothing without the viewer's
/// permission, when-in-use only, approximate unless the viewer chose precise
/// (`NSLocationDefaultAccuracyReduced`), and no `location` background mode,
/// so nothing once the app is in the background. Release makes no Mapbox map.
@MainActor
final class MapboxCanvas: NSObject, MapCanvas {
    let container = MapboxCanvasView()
    let mapView: MapView
    weak var delegate: (any MapCanvasDelegate)?
    let style: MapboxBaseStyle
    let countryLayer: MapboxCountryLayer
    /// The markers: the packed faces drawn in Metal (#2628), the map's only
    /// markers since #2676 — no symbol layer, no flag.
    let faces: MapFacesScene
    let store: MapboxMarkerStore
    /// The heard face's sharp cover (#2811).
    let heardCovers: MapHeardCovers
    var cancelables = Set<AnyCancelable>()

    // MARK: State the extensions keep

    /// The camera moves under way: gestures and animations. At rest at zero.
    var movers = 0
    var instantRestPending = false
    /// A camera asked for before the view had a size, applied at its first
    /// layout.
    var pendingCamera: (@MainActor () -> Void)?
    var isStyleLoaded = false
    /// The elements VoiceOver reads for the layers (#2614).
    lazy var accessibility = MapboxAccessibility(canvas: self)
    /// The markers hidden while their twin flies (`setMarkerHidden`), by id:
    /// what the arrival check counts on this engine.
    var concealedIDs: Set<String> = []
    /// The face under a finger, for its press (#2628).
    var pressedFaceID: String?
    let facesTapDelegate = MapFacesTapDelegate()
    /// The top three's pick, waiting for the map to rest (#2637).
    lazy var topThreeRest = MapRestPick()
    /// When the free mode's loupe last picked while the map moved (#2809).
    var loupePickedAt: CFTimeInterval = 0
    /// Whether a post has a sound the map can play (#2809): the largest of
    /// the three is the best one that does. Nil: none is told apart.
    var postHasSound: ((PostID) -> Bool)?
    /// The room the screen's chrome takes over the map, in its view: the
    /// pick looks inside the rest, the free map (#2766).
    var topThreeChrome: (() -> UIEdgeInsets)?
    /// Each candidate's score and centre factor at the last pick, for the
    /// run's lines (logged only, #2766).
    var topThreeScores: [String: (score: Double, factor: Double)] = [:]
    /// The three changed (#2769): the heard face is chosen again.
    var onTopThreeChange: (() -> Void)?
    /// What VoiceOver says for a face (#2925, `-map-mvp`): who, when, what,
    /// where, new, playing. Nil, or nil for a face: today's words.
    var faceWords: ((any MapMarker, _ isHeard: Bool) -> String?)?
    /// A face's verbs for VoiceOver (#2928, `-map-mvp`): its long press's
    /// menu as custom actions. Nil: none.
    var faceActions: ((any MapMarker) -> [UIAccessibilityCustomAction])?
    /// The edge zoom (#2668, `MapboxCanvas+EdgeZoom`): VoiceOver's "Zoom"
    /// always (#2842); the thumb's gesture only with `-map-edge-zoom`
    /// (`hasGesture`).
    var edgeZoom: MapEdgeZoomController?
    /// Where the map screen's bottom chrome (the filter pills) starts, in
    /// the container: the edge zoom's strips end above it.
    var edgeZoomBottomChrome: (() -> CGFloat?)?
    /// The tilt that follows the zoom (#2668, `-map-zoom-tilt`,
    /// `MapboxCanvas+ZoomTilt`); nil with the flag off: the map stays flat.
    var zoomTilt: MapZoomTiltDriver?
    /// Snapped navigation between posts (#2803, `-map-snapped-nav`,
    /// `MapboxCanvas+Snapped`); nil with the flag off: the map is today's.
    var snappedNav: MapSnappedNavigator?
    /// The snapped gestures' delegate (#2803): they recognise alongside the
    /// map's.
    let snappedGestureDelegate = MapSnappedGestureDelegate()
    /// The lasting free mode (#2809): the ground's double tap's delegate,
    /// and the frame or pill it wears.
    let freeToggleDelegate = MapFreeToggleDelegate()
    var freeIndicator: (any MapFreeIndicator)?
    var freeGlow: (any MapFreeIndicator)?
    /// The swipe's arc toward a target off the screen (#2832).
    var aimArc: MapFreeGlowMetalView?
    /// The MVP's off-screen target's thumbnail at the stage's edge (#2931).
    var aimThumb: MapAimEdgeThumb?
    /// The posts in a region, asked aside (`MapsViewModel.probe`): where a
    /// snapped reach looks farther (#2803). Nil: no reach, a rebound.
    var snappedProbe: ((MapViewport) async -> [MapSnappedReach.Post])?
    /// A reach's flight begins, to the region it lands on: the feature asks
    /// for that region's posts at once, and none on the way.
    var onSnappedFlight: ((MapRegion) -> Void)?
    /// Where the running quick zoom began: the point it zooms about.
    var tiltQuickZoomAnchor: CGPoint?
    /// The screen's chrome the MVP's map keeps clear of (#2921,
    /// `refreshCalmChrome`); nil, or the flag off: none.
    var calmChrome: (() -> MapCalmChrome)?
    /// The MVP's camera (#2923): its move under way (a touch bumps it).
    var calmMoveToken = 0
    /// Nothing that way on the whole map (#2923): the screen's note.
    var onNothingThisWay: (() -> Void)?
    /// The usage measure (#2935): the camera's segments, the next move's
    /// cause, and where the canvas's events go (`MapboxCanvas+Usage`).
    var usageWatch = MapUsageCameraWatch()
    var usageCause: MapUsageEvent.CameraCause?
    var onUsage: ((MapUsageEvent) -> Void)?
    #if DEBUG
    /// The debug style picker (#2932): shown with the dashboard's switch.
    var stylePicker: MapStylePicker?
    #endif

    init(
        imagePipeline: ImagePipeline,
        iconCatalog: (any AnimatedIconProviding)?,
        previewCatalog: AnimatedIconCatalog?,
        style: MapboxBaseStyle = .launch(),
        edgeZooms: Bool = MapFlags.drawsEdgeZoom(),
        zoomTilts: Bool = MapFlags.drawsZoomTilt(),
        snappedNavs: Bool = MapFlags.drawsSnappedNav()
    ) {
        self.style = style
        // ⚠️ BEFORE ANY MAPBOX OBJECT: the SDK starts its events service with
        // the map view, and reads the opt-out then (#2614).
        MapboxTelemetry.prepare()
        #if DEBUG
        // The look the debug style picker starts on (#2932): the shipped one
        // unless it is on.
        let picker = MapStylePicker(base: style)
        let styleURI = picker.launchStyleURI
        #else
        let styleURI = StyleURI.standard
        #endif
        let options = MapInitOptions(
            cameraOptions: CameraOptions(center: CLLocationCoordinate2D(latitude: 20, longitude: 0), zoom: 1),
            styleURI: styleURI
        )
        mapView = MapView(frame: .zero, mapInitOptions: options)
        faces = MapFacesScene(map: mapView.mapboxMap)
        countryLayer = MapboxCountryLayer(map: mapView.mapboxMap)
        heardCovers = MapHeardCovers(pipeline: imagePipeline)
        store = MapboxMarkerStore(
            faces: faces, imagePipeline: imagePipeline, iconCatalog: iconCatalog, previewCatalog: previewCatalog
        )
        super.init()
        store.host = self
        // The top three's sheets come from the store's catalogue (#2637):
        // the faces always draw the three (#2645).
        faces.previewCatalog = previewCatalog
        faces.renderer.sheets.isEnabled = true
        container.addSubview(mapView)
        mapView.frame = container.bounds
        mapView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        configureMapView()
        observeMap()
        if zoomTilts { installZoomTilt() }
        installEdgeZoom(gesture: edgeZooms)
        if snappedNavs { installSnappedNav() }
        #if DEBUG
        stylePicker = picker
        picker.attach(to: self)
        #endif
    }

    var view: UIView { container }
    var countries: any MapCountryLayer { countryLayer }
    var map: MapboxMap { mapView.mapboxMap }

    // MARK: Projection

    /// With the faces, the projection they are drawn with while the last
    /// frame is the camera's (#2628): Mapbox's `point(for:)` is 16–28 pt off
    /// during the globe ↔ Mercator switch (#2626).
    func point(for coordinate: CLLocationCoordinate2D) -> CGPoint {
        if let drawn = facesPoint(for: coordinate) { return drawn }
        return mapView.convert(map.point(for: coordinate), to: container)
    }

    func coordinate(for point: CGPoint) -> CLLocationCoordinate2D {
        map.coordinate(for: container.convert(point, to: mapView))
    }

    /// The map points the view shows at the centre's scale — where the globe
    /// and the flat map agree, and what the clustering grids in.
    var visibleRect: MapRect {
        let state = map.cameraState
        return MapboxCameraMath.visibleRect(center: state.center, zoom: state.zoom, size: container.bounds.size)
    }

    /// The viewport's region, from Mapbox's own bounds of the camera
    /// (`coordinateBounds(for:)`, unwrapped across the antimeridian): what the
    /// viewport query and the banding read.
    var region: MapRegion { region(for: CameraOptions(cameraState: map.cameraState)) }

    /// The region `camera` would show (`region`'s rule): where a camera move
    /// lands, before it starts.
    func region(for camera: CameraOptions) -> MapRegion {
        let center = camera.center ?? map.cameraState.center
        guard container.bounds.width > 0 else {
            return MapRegion(center: center, span: MapSpan(latitudeDelta: 0, longitudeDelta: 0))
        }
        let bounds = map.coordinateBoundsUnwrapped(for: camera)
        return MapRegion(
            center: center,
            span: MapSpan(
                latitudeDelta: max(0, min(180, bounds.northeast.latitude - bounds.southwest.latitude)),
                longitudeDelta: max(0, min(360, bounds.northeast.longitude - bounds.southwest.longitude))
            )
        )
    }

    var centerCoordinate: CLLocationCoordinate2D { map.cameraState.center }

    // MARK: Camera

    var camera: MapCamera {
        let state = map.cameraState
        return MapCamera(
            centerCoordinate: state.center,
            centerCoordinateDistance: MapboxCameraMath.distance(
                zoom: state.zoom, latitude: state.center.latitude, viewHeight: Double(container.bounds.height)
            ),
            pitch: Double(state.pitch), heading: state.bearing
        )
    }

    func setCamera(_ camera: MapCamera, motion: MapCameraMotion) {
        whenSized { [weak self] in
            guard let self else { return }
            let zoom = MapboxCameraMath.zoom(
                distance: camera.centerCoordinateDistance, latitude: camera.centerCoordinate.latitude,
                viewHeight: Double(container.bounds.height)
            )
            move(to: CameraOptions(
                center: camera.centerCoordinate, zoom: zoom, bearing: camera.heading, pitch: camera.pitch
            ), motion: motion)
        }
    }

    func setRegion(_ region: MapRegion, motion: MapCameraMotion) {
        whenSized { [weak self] in
            guard let self else { return }
            let zoom = MapboxCameraMath.zoom(fitting: region, in: container.bounds.size)
            move(to: CameraOptions(center: region.center, zoom: zoom), motion: motion)
        }
    }

    func setVisibleRect(_ rect: MapRect, motion: MapCameraMotion) {
        whenSized { [weak self] in
            guard let self else { return }
            let zoom = MapboxCameraMath.zoom(fitting: rect, in: container.bounds.size)
            let centre = MapPoint(x: rect.midX, y: rect.midY).coordinate
            move(to: CameraOptions(center: centre, zoom: zoom), motion: motion)
        }
    }

    func fit(_ rect: MapRect, insets: UIEdgeInsets, motion: MapCameraMotion) {
        whenSized { [weak self] in
            guard let self else { return }
            setVisibleRect(rect.fitting(in: container.bounds.size, insets: insets), motion: motion)
        }
    }

    /// The depth ceiling (#1907) as Mapbox's own bound: `CameraBoundsOptions`'
    /// `maxZoom`, the zoom of that camera distance over the centre — re-read
    /// at rest, as the latitude moves it.
    var minimumCameraDistance: Double? {
        didSet { applyDepthBound() }
    }

    var showsCompass: Bool = true {
        didSet { mapView.ornaments.options.compass.visibility = showsCompass ? .adaptive : .hidden }
    }

    func applyDepthBound() {
        let maxZoom = minimumCameraDistance.map {
            MapboxCameraMath.zoom(
                distance: $0, latitude: map.cameraState.center.latitude, viewHeight: Double(container.bounds.height)
            )
        } ?? MapboxCameraMath.zoomRange.upperBound
        do {
            try map.setCameraBounds(with: CameraBoundsOptions(maxZoom: CGFloat(maxZoom)))
        } catch {
            print("[mapbox] camera bounds not taken: \(error)")
        }
    }

    // MARK: Markers

    var markers: [any MapMarker] { store.markers }

    func markers(in rect: MapRect) -> [any MapMarker] {
        store.markers.filter { rect.contains(MapPoint($0.coordinate)) }
    }

    func addMarkers(_ markers: [any MapMarker]) {
        store.add(markers)
    }

    /// Mapbox's own leaving: the features go at once, no pop-out (the owner).
    func removeMarkers(_ leaving: [(id: String, marker: any MapMarker)]) {
        for item in leaving {
            guard let id = store.id(of: item.marker) else { continue }
            concealedIDs.remove(id)
        }
        store.remove(leaving.map(\.marker))
        accessibility.setNeedsRebuild()
    }

    /// Nothing is ever on its way out: a feature leaves at once.
    var departingMarkers: [String: any MapMarker] { [:] }
    func reclaimMarker(_ id: String) -> (any MapMarker)? { nil }

    func refreshMarker(_ marker: any MapMarker) {
        store.refresh(marker)
    }

    /// Layer markers are no views.
    /// The view a marker's bitmap is drawn from, off screen — what the icon
    /// HUD reads on this engine (`-map-icon-hud`, #2614).
    func modelView(for marker: any MapMarker) -> (any MapMotionMarker)? {
        store.entry(for: marker)?.view
    }

    /// The markers drawn on the layer now (the faces' and dots', #2628).
    var layerMarkerCount: Int {
        facesCounts.map { $0.faces + $0.dots } ?? store.drawnCount
    }

    /// The card the marker's bitmap is drawn from — what a transition flies.
    func markerCard(for marker: any MapMarker) -> PinCardView? {
        store.entry(for: marker)?.view.card
    }

    /// A tap, as the layer's would be.
    func selectMarker(_ marker: any MapMarker) {
        guard let entry = store.entry(for: marker) else { return }
        delegate?.canvas(self, didTap: marker, picture: entry.view.card.imageView.image)
    }

    func dress(for marker: any MapMarker) -> MapMarkerDress {
        delegate?.canvas(self, dressFor: marker) ?? .neutral
    }

    // MARK: Lifecycle

    /// Back on top: the map draws its frame again — it renders nothing while
    /// off-window. The interactive pop (cancelled, then committed) left this
    /// map idle and open on the simulator, with nothing to release.
    func hostDidAppear() {
        map.triggerRepaint()
    }

    /// Runs `body` now if the view has a size, else at its first layout.
    func whenSized(_ body: @escaping @MainActor () -> Void) {
        guard container.bounds.width > 0, container.bounds.height > 0 else {
            pendingCamera = body
            return
        }
        body()
    }
}

/// The Mapbox engine's view: the map, full-bleed, and the hooks the canvas
/// needs from it — its first size, the window, the appearance.
@MainActor
final class MapboxCanvasView: UIView {
    var onLayout: (() -> Void)?
    var onWindow: ((Bool) -> Void)?
    var onAppearance: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: MapboxCanvasView, _) in
            view.onAppearance?()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        onWindow?(window != nil)
    }
}
