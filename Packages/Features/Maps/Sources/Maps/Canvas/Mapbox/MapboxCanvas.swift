#if DEBUG
import CoreLocation
@preconcurrency import MapboxMaps
import MediaCore
import UIKit

/// The map engine on Mapbox (#2612, step 4 of the epic #2607), behind the
/// DEBUG flag `-map-engine-mapbox` (`MapEngine`): a Mapbox `MapView` behind
/// `MapCanvas`, drawing the model the owner approved in #2610.
///
/// - **The base** (`MapboxBaseStyle`): Standard, faded (or monochrome), no
///   POI, transit or 3D, road labels for the owner to judge, the globe at
///   world zoom, `lightPreset` following light and dark mode.
/// - **Markers** (`MapboxMarkerStore`, `MapboxMarkerLayer`): still bitmaps of
///   MapKit's own marker views in one symbol layer, always drawn, our
///   clustering deciding what shows. With `-map-packed-markers` (#2628), the
///   packed faces in Metal instead (`MapFacesScene`, `MapboxCanvas+Faces`).
/// - **The featured post** (`MapboxCanvas+Featured`): the one view, handed
///   over from its layer marker in the spike's order.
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
    /// Where the markers are drawn: the symbol layer, or the faces.
    let layer: any MapboxMarkerSurface
    /// The packed faces (`-map-packed-markers`, #2628); nil: the symbol layer.
    let faces: MapFacesScene?
    let store: MapboxMarkerStore
    /// The featured view's handover with a symbol-layer marker, by feature
    /// state (flag off).
    lazy var handover = MapFeaturedHandover(steps: self)
    /// The featured view's handover with a packed face, by instance flag
    /// (`-map-packed-markers`, #2629).
    lazy var facesHandover = MapFacesHandover(steps: self)
    var cancelables = Set<AnyCancelable>()

    // MARK: State the extensions keep

    /// The featured views by marker id — the featured one and any folding.
    var featuredHosts: [String: (host: MapboxFeaturedHost, annotation: ViewAnnotation)] = [:]
    /// The featured marker's id.
    var featuredID: String?
    /// The room each featured view took, by marker id, while featured: what
    /// the faces make room for (#2629).
    var featuredRooms: [String: CGSize] = [:]
    /// The face each featured view wears while it stands as its face.
    var faceTwins: [String: MapFaceTwinView] = [:]
    /// Stand-ins holding a marker's place while the layer draws it back.
    var standIns: [String: UIView] = [:]
    /// Run after the map's next rendered frame — with the faces, the first
    /// frame finished whose drawing came after the wait began (`target`, the
    /// faces' frame count).
    var frameWaiters: [(target: Int, body: @MainActor () -> Void)] = []
    var frameWaitToken = 0
    /// The camera moves under way: gestures and animations. At rest at zero.
    var movers = 0
    var instantRestPending = false
    /// A camera asked for before the view had a size, applied at its first
    /// layout (MapKit keeps a region set early the same way).
    var pendingCamera: (@MainActor () -> Void)?
    var isStyleLoaded = false
    /// The camera's motion each frame while it moves, and the fingers on the
    /// map (#2621).
    lazy var motionMeter = MapMotionMeter(canvas: self)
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

    init(
        imagePipeline: ImagePipeline,
        iconCatalog: (any AnimatedIconProviding)?,
        previewCatalog: AnimatedIconCatalog?,
        style: MapboxBaseStyle = .launch(),
        packedMarkers: Bool = MapEngine.drawsPackedMarkers()
    ) {
        self.style = style
        // ⚠️ BEFORE ANY MAPBOX OBJECT: the SDK starts its events service with
        // the map view, and reads the opt-out then (#2614).
        MapboxTelemetry.prepare()
        let options = MapInitOptions(
            cameraOptions: CameraOptions(center: CLLocationCoordinate2D(latitude: 20, longitude: 0), zoom: 1),
            styleURI: .standard
        )
        mapView = MapView(frame: .zero, mapInitOptions: options)
        if packedMarkers {
            let scene = MapFacesScene(map: mapView.mapboxMap)
            faces = scene
            layer = scene
        } else {
            faces = nil
            layer = MapboxMarkerLayer(map: mapView.mapboxMap)
        }
        countryLayer = MapboxCountryLayer(map: mapView.mapboxMap)
        store = MapboxMarkerStore(
            layer: layer, imagePipeline: imagePipeline, iconCatalog: iconCatalog, previewCatalog: previewCatalog
        )
        super.init()
        store.host = self
        // The top three's sheets come from the store's catalogue (#2637).
        faces?.previewCatalog = previewCatalog
        faces?.renderer.sheets.isEnabled = Self.showsTopThree
        container.addSubview(mapView)
        mapView.frame = container.bounds
        mapView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        configureMapView()
        observeMap()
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

    /// With the faces, the face where it is drawn (`MapFacesScene.pickCentre`):
    /// a dot, or a post the layout left out, is never featured (#2629).
    func pickPoint(for marker: any MapMarker) -> CGPoint? {
        guard let faces else { return point(for: marker.coordinate) }
        guard let id = store.id(of: marker), let centre = faces.pickCentre(of: id, camera: map.cameraState) else {
            return nil
        }
        return mapView.convert(centre, to: container)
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
    var region: MapRegion {
        let state = map.cameraState
        guard container.bounds.width > 0 else {
            return MapRegion(center: state.center, span: MapSpan(latitudeDelta: 0, longitudeDelta: 0))
        }
        let bounds = map.coordinateBoundsUnwrapped(for: CameraOptions(cameraState: state))
        return MapRegion(
            center: state.center,
            span: MapSpan(
                latitudeDelta: max(0, min(180, bounds.northeast.latitude - bounds.southwest.latitude)),
                longitudeDelta: max(0, min(360, bounds.northeast.longitude - bounds.southwest.longitude))
            )
        )
    }

    var centerCoordinate: CLLocationCoordinate2D { map.cameraState.center }

    /// The globe below zoom 6, as the screen shows it (`MapGlobeProjection`).
    var clusterPositions: MapClusterPositions {
        let state = map.cameraState
        guard state.zoom < MapGlobeProjection.flatFromZoom else { return .mercator }
        return MapClusterPositions(globe: MapGlobeProjection(center: state.center))
    }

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
    /// A featured marker's view goes with it, no handover: its marker is gone.
    func removeMarkers(_ leaving: [(id: String, marker: any MapMarker)]) {
        for item in leaving {
            guard let id = store.id(of: item.marker) else { continue }
            if featuredID == id { featuredID = nil }
            if faces == nil { handover.drop(id) } else { facesHandover.drop(id) }
            standIns.removeValue(forKey: id)?.removeFromSuperview()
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
        if let id = store.id(of: marker), let featured = featuredHosts[id] {
            featured.annotation.annotatedFeature = .geometry(Point(marker.coordinate))
            featured.annotation.setNeedsUpdateSize()
        }
    }

    /// Layer markers are no views.
    func markerView(for marker: any MapMarker) -> UIView? { nil }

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
    /// off-window. MapKit's frozen sentinel is MapKit's: the interactive pop
    /// (cancelled, then committed) left this map idle and open on the
    /// simulator, with nothing to release.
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
#endif
