import CoreLocation
import UIKit

/// The map engine, as the map feature sees it (#2611, step 3 of the Mapbox
/// epic #2607): what the Explore tab needs from whatever draws the map, and
/// nothing more. The feature — the clustering, the banding, the viewport
/// query, the open gate, the featured pick and the transitions — reads only
/// this; the engine sits behind it (`MapKitCanvas` today, a Mapbox adapter
/// next, #2612).
///
/// Engine-neutral values only (`MapGeometry`): no MapKit or Mapbox type
/// crosses it. What one engine needs fixed for itself (MapKit's sentinel
/// freeze, its instant tap, its collisions, its `edgePadding`) stays inside
/// that engine's adapter, with its note.
///
/// - **Projection:** coordinates to points in `view`, and back; the visible
///   rect and region.
/// - **Camera:** read it, move it (`MapCameraMotion`), fit a rect, bound how
///   close it comes.
/// - **Events** (`MapCanvasDelegate`): the map starts moving, moves (its
///   speed and zoom each frame, `MapMotionMeter`, #2621), comes to rest (calm
///   motion's signal, #2599), shows markers, a marker is touched.
/// - **Markers:** the engine's markers in (`MapMarker`: an identity and a
///   coordinate), drawn from the feature's model and dress; a marker hidden
///   while its twin flies.
/// - **The featured view:** the one view that features a marker
///   (`MapFeaturingMarker`) — on MapKit the marker's own view, grown.
/// - **Overlays:** the countries and their taps (`MapCountryLayer`).
@MainActor
protocol MapCanvas: AnyObject {
    /// The engine's view: full-bleed, under the map's chrome. Every point the
    /// canvas speaks in is in its space.
    var view: UIView { get }
    var delegate: (any MapCanvasDelegate)? { get set }

    // MARK: Projection

    /// Where `coordinate` is drawn, in `view`.
    func point(for coordinate: CLLocationCoordinate2D) -> CGPoint
    /// The coordinate under `point` (in `view`).
    func coordinate(for point: CGPoint) -> CLLocationCoordinate2D
    /// The part of the world on screen.
    var visibleRect: MapRect { get }
    /// The same, as a region.
    var region: MapRegion { get }
    /// The coordinate at the view's centre.
    var centerCoordinate: CLLocationCoordinate2D { get }
    /// Where the clustering measures a pin: the flat world, or — an engine
    /// drawing a globe at world zoom — the globe the screen shows (#2612).
    var clusterPositions: MapClusterPositions { get }

    // MARK: Camera

    var camera: MapCamera { get }
    func setCamera(_ camera: MapCamera, motion: MapCameraMotion)
    func setRegion(_ region: MapRegion, motion: MapCameraMotion)
    func setVisibleRect(_ rect: MapRect, motion: MapCameraMotion)
    /// Frames `rect` in the part of `view` left inside `insets`: the scale
    /// that fits it there, its centre on the band's.
    func fit(_ rect: MapRect, insets: UIEdgeInsets, motion: MapCameraMotion)
    /// The closest the camera may come, in metres of camera distance; nil
    /// for no bound. Every zoom stops there — pinch, double tap, code.
    var minimumCameraDistance: Double? { get set }
    var showsCompass: Bool { get set }

    // MARK: Markers

    /// Every marker on the map, departing ones included.
    var markers: [any MapMarker] { get }
    /// The markers inside `rect`.
    func markers(in rect: MapRect) -> [any MapMarker]
    /// Markers arrive (MapKit pops them in once they have a picture).
    func addMarkers(_ markers: [any MapMarker])
    /// Markers leave, each under the identity it was kept by: the engine may
    /// see one out before it is gone (`departingMarkers`).
    func removeMarkers(_ leaving: [(id: String, marker: any MapMarker)])
    /// The markers still on their way out, by identity.
    var departingMarkers: [String: any MapMarker] { get }
    /// Takes a departing marker back, so a reconcile keeps it rather than
    /// adding its twin; nil when nothing by that identity is leaving.
    func reclaimMarker(_ id: String) -> (any MapMarker)?
    /// Draws `marker` again from its model and dress, after a reconcile
    /// changed them.
    func refreshMarker(_ marker: any MapMarker)
    /// The view drawing `marker`, for an engine that draws markers as views
    /// (MapKit); nil otherwise, or while it has none.
    func markerView(for marker: any MapMarker) -> UIView?
    /// The card `marker` shows, as it shows it now — what a transition reads
    /// to fly its twin: its author (`textAvatar`), cover (`imageView.image`),
    /// icon (`wornIcon`), dress, preview (`shownPreview`,
    /// `previewDisplayedFrame`) and the calm map's holds (`wornHolds`).
    /// MapKit: its view's card; an engine drawing bitmaps keeps the card it
    /// drew from.
    ///
    /// Asked of the VIEW rather than of the model, and asked LATE — when the
    /// transition builds its card, not when its source was made — because that
    /// is the picture on screen: avatars, covers and icons load
    /// asynchronously, and a transition must carry what the viewer sees.
    ///
    /// ⚠️ READ IT AT THE CALL SITE, NEVER THROUGH A HELPER IN AN
    /// `extension MapCanvas`. Every such helper (`wornPreview`, then
    /// `wornPreviewFrame`, `MapCanvas+Worn.swift`) crashed the Xcode 26.6
    /// compiler in Release with the optimiser on, specialising it for
    /// `MapKitCanvas` (OwnershipModelEliminator). Pull requests build Release
    /// at -Onone, so only the develop run meets it.
    func markerCard(for marker: any MapMarker) -> PinCardView?
    /// Hides or shows `marker` — while its twin flies, or is open.
    func setMarkerHidden(_ hidden: Bool, for marker: any MapMarker)
    /// Selects `marker` as a tap would: the delegate hears `didTap`.
    func selectMarker(_ marker: any MapMarker)
    /// Where `marker` stands for the featured pick, in `view`: its point; on
    /// the packed faces, its face where it is drawn — nil for a dot or a post
    /// the layout left out, which is never featured (#2629).
    func pickPoint(for marker: any MapMarker) -> CGPoint?

    // MARK: The featured view

    /// `marker` is the featured one now (nil: none is): the engine puts the
    /// one featured view on its coordinate. MapKit: nothing to do, the
    /// marker's own view is it. A layer engine adds a view there and hides the
    /// marker by its feature state — the view first, then the marker; and on
    /// a fold, the marker back first, the view leaving a frame later (#2612).
    func setFeaturedMarker(_ marker: (any MapMarker)?)
    /// The view featuring `marker` — the bubble, or the grown preview — while
    /// there is one. Its frame is where the featured post stands.
    func featuredView(for marker: any MapMarker) -> (any MapFeaturingMarker)?

    // MARK: Overlays

    /// The countries' borders, their discs and their taps.
    var countries: any MapCountryLayer { get }

    // MARK: Lifecycle

    /// The map's screen is back on top and every transition is over: the
    /// engine settles anything a transition left behind.
    func hostDidAppear()
}

extension MapCanvas {
    func setCamera(_ camera: MapCamera, animated: Bool) { setCamera(camera, motion: MapCameraMotion(animated: animated)) }
    func setRegion(_ region: MapRegion, animated: Bool) { setRegion(region, motion: MapCameraMotion(animated: animated)) }
    func setVisibleRect(_ rect: MapRect, animated: Bool) { setVisibleRect(rect, motion: MapCameraMotion(animated: animated)) }

    /// Whether `marker` is still on the map — not merely somewhere a
    /// coordinate says it might be.
    func holds(_ marker: any MapMarker) -> Bool {
        markers.contains { $0 === marker }
    }

    /// Whether `marker` is held and inside the visible rect.
    func shows(_ marker: any MapMarker) -> Bool {
        holds(marker) && visibleRect.contains(MapPoint(marker.coordinate))
    }

    /// The flat world, by default: MapKit's map is flat at every zoom.
    var clusterPositions: MapClusterPositions { .mercator }

    /// Screen points per map point — the projection the clustering grids
    /// in; 0 before the view has a size.
    var zoomScale: Double {
        let width = visibleRect.width
        guard width > 0 else { return 0 }
        return Double(view.bounds.width) / width
    }
}

/// What the canvas tells the map feature.
@MainActor
protocol MapCanvasDelegate: AnyObject {
    /// The map starts moving: a gesture or a camera move began.
    func canvasWillMove(_ canvas: any MapCanvas)
    /// The map moved over one frame, between `canvasWillMove` and
    /// `canvasDidRest`: how fast, whether the zoom changes, the fingers on it
    /// (#2621; every engine measures it the same way, `MapMotionMeter`).
    func canvas(_ canvas: any MapCanvas, didMove motion: MapMotionSample)
    /// The map is at rest: the gesture ended and the camera's animation is
    /// over (calm motion's signal, #2599).
    func canvasDidRest(_ canvas: any MapCanvas)
    /// `markers` are drawn now — arrivals, and markers drawn again (a pan
    /// bringing them into view, a return to the map).
    func canvas(_ canvas: any MapCanvas, didShow markers: [any MapMarker])
    /// A marker was tapped, once per tap; `picture` is the cover it shows.
    func canvas(_ canvas: any MapCanvas, didTap marker: any MapMarker, picture: UIImage?)
    /// A finger landed on a lone pin's marker.
    func canvas(_ canvas: any MapCanvas, touchDownOn marker: any MapMarker)
    /// That finger lifted (`cancelled`: the map took it).
    func canvas(_ canvas: any MapCanvas, touchEndedOn marker: any MapMarker, cancelled: Bool)
    /// What `marker` wears around its face.
    func canvas(_ canvas: any MapCanvas, dressFor marker: any MapMarker) -> MapMarkerDress
}

/// One of the engine's markers: an identity (the object) and where it
/// stands — a lone pin (`MapAnnotation`), a group (`MapComputedCluster`), an
/// empty country's disc.
protocol MapMarker: AnyObject {
    var coordinate: CLLocationCoordinate2D { get }
}

/// The countries on the map (`CountryLayer` on MapKit): every border, the
/// chosen one lifted, a disc on each country no post marker stands for, and
/// what a tap on them means — the host's.
@MainActor
protocol MapCountryLayer: AnyObject {
    /// The map was tapped (not a marker): the country under the finger, or
    /// nil at sea.
    var onMapTapped: ((CountryAtlas.Country?) -> Void)? { get set }
    /// A finger came down on the map (not on a marker).
    var onTouchDown: (() -> Void)? { get set }
    /// The user started moving the map: a pan, a pinch or a rotation.
    var onMapGesture: (() -> Void)? { get set }
    /// A locked country's disc was tapped.
    var onLockedCountryTapped: ((CountryAtlas.Country) -> Void)? { get set }
    /// An open country's disc was tapped.
    var onCountryTapped: ((CountryAtlas.Country) -> Void)? { get set }
    /// Which countries are open, and their standings; nil: all, nothing sold.
    var access: (any CountryAccess)? { get set }
    /// The lifted country, if any.
    var selectedCode: String? { get }
    /// Whether the borders are on the map yet.
    var hasBorders: Bool { get }
    /// Adds the borders, the discs and the taps.
    func install()
    /// The countries a post marker stands for now: no disc for those.
    func setCountriesWithMarkers(_ codes: Set<String>)
    /// Re-asks every country's style — after an unlock.
    func refreshStyles()
    /// Lifts `code`, or lowers the lifted one (nil).
    func select(_ code: String?, animated: Bool)
}

extension MapCountryLayer {
    func select(_ code: String?) { select(code, animated: true) }
}
