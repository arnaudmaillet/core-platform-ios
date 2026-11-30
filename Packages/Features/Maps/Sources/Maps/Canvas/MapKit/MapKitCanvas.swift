import MapKit
import MediaCore
import UIKit

/// The map engine on MapKit (#2611): an `MKMapView` behind `MapCanvas`.
///
/// It draws the markers the feature hands it as annotation views
/// (`MapAnnotationView`, `MapClusterAnnotationView`, from the feature's model
/// and dress), pops them in and out (`MapAnnotationPopChoreographer`), draws
/// the countries (`CountryLayer`), and turns MapKit's callbacks into the
/// canvas's events (`MapKitCanvas+Delegate`). Every fix MapKit needed lives
/// here or beside it, with its note:
///
/// - the sentinel MapKit leaves frozen after an interactive pop
///   (`hostDidAppear`);
/// - the instant tap, and its echo in MapKit's own selection (`noteInstantTap`,
///   `MKAnnotationView.installInstantTap`);
/// - collisions that ignore a hidden view (`onReappear` → `CountryLayer
///   .giveWay(to:)`);
/// - the `edgePadding` trap (`fit(_:insets:motion:)`);
/// - `init(overlay:)` (`CountryRenderer`).
@MainActor
final class MapKitCanvas: NSObject, MapCanvas {
    let mapView: MKMapView
    weak var delegate: (any MapCanvasDelegate)?
    /// The countries' borders and discs — see `CountryLayer`.
    let countryLayer: CountryLayer
    /// Runs the pins' staggered pop-in/pop-out and owns the in-flight
    /// animators — including the marker-reclaim that keeps a fast filter
    /// flip-flop from doubling a pin (see `MapAnnotationPopChoreographer`).
    lazy var popChoreographer = MapAnnotationPopChoreographer(mapView: mapView)
    /// What a marker view draws with.
    let imagePipeline: ImagePipeline
    let iconCatalog: (any AnimatedIconProviding)?
    let previewCatalog: AnimatedIconCatalog?
    /// The annotations the feature put on the map, awaiting their views.
    ///
    /// ⚠️ `didAdd` IS NOT "SOMETHING NEW HAPPENED". MapKit calls it for every
    /// view it realizes — including the whole visible set when the map comes
    /// back from a push — so popping in whatever it hands over meant the entire
    /// map scale-and-faded in again on every return, with nothing having
    /// changed. Only what the feature actually added is an arrival.
    var pendingPopIn: Set<ObjectIdentifier> = []
    /// The marker the instant tap just opened, and when: MapKit's own
    /// selection of it lands about 0.3 s later and must not open it twice (#760).
    var instantTap: (annotation: ObjectIdentifier, at: CFTimeInterval)?

    init(
        imagePipeline: ImagePipeline,
        iconCatalog: (any AnimatedIconProviding)?,
        previewCatalog: AnimatedIconCatalog?
    ) {
        self.imagePipeline = imagePipeline
        self.iconCatalog = iconCatalog
        self.previewCatalog = previewCatalog
        let mapView = MKMapView()
        self.mapView = mapView
        countryLayer = CountryLayer(host: mapView)
        super.init()
        mapView.delegate = self
        // Once, and never again — see `MapBaseConfiguration`.
        mapView.preferredConfiguration = MapBaseConfiguration.make()
        mapView.register(
            MapAnnotationView.self,
            forAnnotationViewWithReuseIdentifier: MapAnnotationView.reuseIdentifier
        )
        mapView.register(
            MapClusterAnnotationView.self,
            forAnnotationViewWithReuseIdentifier: MapClusterAnnotationView.reuseIdentifier
        )
    }

    var view: UIView { mapView }
    var countries: any MapCountryLayer { countryLayer }

    // MARK: Projection

    func point(for coordinate: CLLocationCoordinate2D) -> CGPoint {
        mapView.convert(coordinate, toPointTo: mapView)
    }

    func coordinate(for point: CGPoint) -> CLLocationCoordinate2D {
        mapView.convert(point, toCoordinateFrom: mapView)
    }

    var visibleRect: MapRect { MapRect(mapView.visibleMapRect) }
    var region: MapRegion { MapRegion(mapView.region) }
    var centerCoordinate: CLLocationCoordinate2D { mapView.centerCoordinate }

    // MARK: Camera

    var camera: MapCamera { MapCamera(mapView.camera) }

    func setCamera(_ camera: MapCamera, motion: MapCameraMotion) {
        move(motion) { [mapView] animated in mapView.setCamera(camera.mapKit, animated: animated) }
    }

    func setRegion(_ region: MapRegion, motion: MapCameraMotion) {
        move(motion) { [mapView] animated in mapView.setRegion(region.mapKit, animated: animated) }
    }

    func setVisibleRect(_ rect: MapRect, motion: MapCameraMotion) {
        move(motion) { [mapView] animated in mapView.setVisibleMapRect(rect.mapKit, animated: animated) }
    }

    /// ⚠️ NOT `setVisibleMapRect(_:edgePadding:)`: with the offer sheet's tall
    /// bottom padding it zoomed out ~3.7x too far (Spain above its offer came
    /// out a third of the band it was given). The visible rect is worked out
    /// here instead: the scale that fits `rect` in the band, and the band's
    /// centre on the rect's.
    func fit(_ rect: MapRect, insets: UIEdgeInsets, motion: MapCameraMotion) {
        let size = mapView.bounds.size
        let band = CGSize(
            width: max(size.width - insets.left - insets.right, 1),
            height: max(size.height - insets.top - insets.bottom, 1)
        )
        let scale = max(rect.width / band.width, rect.height / band.height)
        let visible = MapRect(
            x: rect.midX - (insets.left + band.width / 2) * scale,
            y: rect.midY - (insets.top + band.height / 2) * scale,
            width: size.width * scale, height: size.height * scale
        )
        setVisibleRect(visible, motion: motion)
    }

    /// MapKit's own animation for `.standard`; a UIKit animation around an
    /// unanimated move for a timed one (MapKit animates its camera inside
    /// one), which has no flight of its own.
    private func move(_ motion: MapCameraMotion, _ apply: @escaping (Bool) -> Void) {
        switch motion {
        case .instant:
            apply(false)
        case .standard:
            apply(true)
        case .ease(let duration, let curve):
            let options = UIView.AnimationOptions(rawValue: UInt(curve.rawValue) << 16)
            UIView.animate(withDuration: duration, delay: 0, options: options) { apply(false) }
        case .fly(let duration):
            UIView.animate(withDuration: duration, delay: 0, options: .curveEaseInOut) { apply(false) }
        }
    }

    var minimumCameraDistance: Double? {
        didSet {
            mapView.cameraZoomRange = minimumCameraDistance.flatMap {
                MKMapView.CameraZoomRange(minCenterCoordinateDistance: $0)
            }
        }
    }

    var showsCompass: Bool {
        get { mapView.showsCompass }
        set { mapView.showsCompass = newValue }
    }

    // MARK: Markers

    var markers: [any MapMarker] {
        mapView.annotations.compactMap { $0 as? any MapMarker }
    }

    func markers(in rect: MapRect) -> [any MapMarker] {
        mapView.annotations(in: rect.mapKit).compactMap { $0 as? any MapMarker }
    }

    func addMarkers(_ markers: [any MapMarker]) {
        pendingPopIn.formUnion(markers.map { ObjectIdentifier($0) })
        mapView.addAnnotations(markers.compactMap { $0 as? any MKAnnotation })
    }

    /// Hands the leaving markers to the choreographer to scale-and-fade out
    /// (mirroring the arrival), which removes them from the map when the
    /// animation ends. A marker that leaves before its view was ever realized
    /// is no longer an arrival, and its identifier would otherwise sit in
    /// `pendingPopIn` for the life of the screen.
    func removeMarkers(_ leaving: [(id: String, marker: any MapMarker)]) {
        for item in leaving {
            pendingPopIn.remove(ObjectIdentifier(item.marker))
        }
        popChoreographer.popOut(leaving.compactMap { item in
            (item.marker as? any MKAnnotation).map { (id: item.id, annotation: $0) }
        })
    }

    var departingMarkers: [String: any MapMarker] {
        popChoreographer.departingMarkers.compactMapValues { $0 as? any MapMarker }
    }

    func reclaimMarker(_ id: String) -> (any MapMarker)? {
        guard let reclaimed = popChoreographer.reclaim(id) else { return nil }
        return reclaimed as? any MapMarker
    }

    /// Re-faces the view of a marker the reconcile kept, for its recomputed
    /// model — and only a marker with a view: the dress is asked for then.
    func refreshMarker(_ marker: any MapMarker) {
        if let cluster = marker as? MapComputedCluster {
            (mapView.view(for: cluster) as? MapClusterAnnotationView)?
                .configure(
                    with: cluster, dress: dress(for: cluster), imagePipeline: imagePipeline,
                    iconCatalog: iconCatalog, previewCatalog: previewCatalog
                )
        } else if let single = marker as? MapAnnotation {
            (mapView.view(for: single) as? MapAnnotationView)?
                .configure(
                    with: single.pin, dress: dress(for: single), imagePipeline: imagePipeline,
                    iconCatalog: iconCatalog, previewCatalog: previewCatalog
                )
        }
    }

    func markerView(for marker: any MapMarker) -> UIView? {
        (marker as? any MKAnnotation).flatMap { mapView.view(for: $0) }
    }

    func markerCard(for marker: any MapMarker) -> PinCardView? {
        // The concrete classes, as the `MKMapView` lookups before #2611 read
        // them — not an `any MapMotionMarker` cast (see `MapCanvas.markerCard`).
        switch markerView(for: marker) {
        case let pin as MapAnnotationView: pin.card
        case let cluster as MapClusterAnnotationView: cluster.card
        default: nil
        }
    }

    func setMarkerHidden(_ hidden: Bool, for marker: any MapMarker) {
        markerView(for: marker)?.isHidden = hidden
    }

    /// MapKit's own selection, which lands in `didSelect` like a tap.
    /// Programmatic, so it works on a map whose touches are off: the DEBUG
    /// openers and any deep link.
    func selectMarker(_ marker: any MapMarker) {
        guard let annotation = marker as? any MKAnnotation else { return }
        mapView.selectAnnotation(annotation, animated: true)
    }

    /// Nothing to place: the featured marker is its own view (below).
    func setFeaturedMarker(_ marker: (any MapMarker)?) {}

    /// The featured marker is its own view, grown or speaking (#2203, #2610).
    func featuredView(for marker: any MapMarker) -> (any MapFeaturingMarker)? {
        markerView(for: marker) as? any MapFeaturingMarker
    }

    /// What the feature dresses `marker` in.
    func dress(for marker: any MapMarker) -> MapMarkerDress {
        delegate?.canvas(self, dressFor: marker) ?? .neutral
    }

    // MARK: Lifecycle

    func hostDidAppear() {
        Self.releaseFrozenAnimations(in: mapView)
    }

    /// Ends every animation left frozen at `speed == 0` on `view` and its
    /// subviews, landing each on its model value.
    ///
    /// ⚠️ A FINGER-DRIVEN CLOSE LEFT THE WHOLE MAP DEAD TO TOUCH. A custom
    /// interactive pop runs UIKit's coordinated changes (the tab bar coming
    /// back, the safe area moving with it) inside a PAUSED animation context,
    /// and MapKit answers the inset change by adding its own
    /// `__mapkit_edgeInsetsSentinel` to the map's layer with those paused
    /// settings. UIKit resumes the animations it tracks when the transition
    /// finishes; this one it never resumes. A view with a UIKit animation in
    /// flight is not hit-tested into, so every touch on the map stopped at
    /// `MKMapView` itself and was never delivered — markers, pans, pinches,
    /// all of it, until relaunch. The chevron's pop is not interactive, its
    /// sentinel runs at speed 1 and is gone in 0.2 s, which is why only the
    /// grab broke the map. Measured 2026-09-26: speed 0, `fillMode` both,
    /// still attached seconds after `viewDidAppear`.
    ///
    /// Removing an animation reports it stopped to its delegate, which is what
    /// hands the map its touches back. Every transition is over by
    /// `viewDidAppear`, so nothing legitimately paused can be caught here.
    private static func releaseFrozenAnimations(in view: UIView) {
        let layer = view.layer
        for key in layer.animationKeys() ?? [] where layer.animation(forKey: key)?.speed == 0 {
            layer.removeAnimation(forKey: key)
        }
        for subview in view.subviews {
            releaseFrozenAnimations(in: subview)
        }
    }
}
