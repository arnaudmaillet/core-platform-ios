import CoreLocation
import CoreModels
import DesignSystem
import MediaCore
import UIKit

/// Where the preview gets its map and what stands on it.
@MainActor
struct PostPlacePreviewSource {
    /// The map's own engine: the preview is the real map.
    var makeCanvas: @MainActor () -> any MapCanvas
    /// Whether the build can load the map's tiles; without them the engine
    /// draws the faces on a plain ground (`MapboxTokenlessStyle`).
    var hasTiles: Bool
    /// The posts already in a region, dressed as the map dresses them.
    var pins: @MainActor (MapViewport) async -> [MapPin]
    var imagePipeline: ImagePipeline
}

/// The "On the map" sheet's preview (#3102): the real map, at the scale the
/// post will be seen at, with the post's own face among the posts around it.
///
/// ⚠️ **THE POST'S FACE IS A PIN LIKE ANY OTHER**, at the point that will be
/// sent, so the preview cannot show a place the map would not. The canvas
/// takes no touch: the sheet scrolls and closes under a finger here, and a
/// tap sets the place.
final class PostPlacePreviewView: UIView {
    /// The author touched the map there.
    var onPick: ((_ latitude: Double, _ longitude: Double) -> Void)?
    /// Whether a touch sets the place: at a point's levels alone.
    var takesTouches = false

    private let source: PostPlacePreviewSource
    private let canvas: any MapCanvas
    private let subject: PostPlacePreviewSubject
    private let caption = UILabel()
    private let captionPlate = UIView()
    private var shown: PostPlaceScene?
    private var loading: Task<Void, Never>?
    /// The markers on the canvas, by post.
    private var markers: [PostID: MapAnnotation] = [:]

    init(source: PostPlacePreviewSource, picture: @escaping @MainActor () async -> UIImage?) {
        self.source = source
        canvas = source.makeCanvas()
        subject = PostPlacePreviewSubject(source: source, picture: picture)
        super.init(frame: .zero)
        clipsToBounds = true
        canvas.view.isUserInteractionEnabled = false
        canvas.view.accessibilityElementsHidden = true
        canvas.showsCompass = false
        canvas.view.pin(to: self)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
        installCaption()
        isAccessibilityElement = true
        accessibilityTraits = .image
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Without the map's tiles, the place in words over the plain ground.
    private func installCaption() {
        guard !source.hasTiles else { return }
        caption.font = .appFont(forTextStyle: .footnote)
        caption.adjustsFontForContentSizeCategory = true
        caption.textColor = .label
        caption.textAlignment = .center
        caption.numberOfLines = 2
        captionPlate.backgroundColor = Surface.card
        captionPlate.layer.cornerRadius = Spacing.md
        captionPlate.layer.cornerCurve = .continuous
        captionPlate.isUserInteractionEnabled = false
        captionPlate.translatesAutoresizingMaskIntoConstraints = false
        caption.translatesAutoresizingMaskIntoConstraints = false
        addSubview(captionPlate)
        captionPlate.addSubview(caption)
        NSLayoutConstraint.activate([
            // At the top: the provider's marks stand at the foot.
            captionPlate.topAnchor.constraint(equalTo: topAnchor, constant: Spacing.sm),
            captionPlate.centerXAnchor.constraint(equalTo: centerXAnchor),
            captionPlate.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -2 * Spacing.lg),
            caption.topAnchor.constraint(equalTo: captionPlate.topAnchor, constant: Spacing.xs),
            caption.bottomAnchor.constraint(equalTo: captionPlate.bottomAnchor, constant: -Spacing.xs),
            caption.leadingAnchor.constraint(equalTo: captionPlate.leadingAnchor, constant: Spacing.md),
            caption.trailingAnchor.constraint(equalTo: captionPlate.trailingAnchor, constant: -Spacing.md)
        ])
    }

    func show(_ scene: PostPlaceScene, saying words: String) {
        accessibilityLabel = words
        caption.text = words
        guard scene != shown else { return }
        let isFirst = shown == nil
        shown = scene
        canvas.setRegion(scene.region, animated: !isFirst && !UIAccessibility.isReduceMotionEnabled)
        loading?.cancel()
        loading = Task { [weak self] in
            guard let self else { return }
            var own: [MapPin] = []
            if let point = scene.point { own = [await subject.pin(at: point)] }
            guard !Task.isCancelled, shown == scene else { return }
            place(own, keepingOthers: true)
            let around = await source.pins(MapViewport.make(
                centerLat: scene.region.center.latitude, centerLng: scene.region.center.longitude,
                latitudeSpan: scene.region.span.latitudeDelta, longitudeSpan: scene.region.span.longitudeDelta
            ))
            guard !Task.isCancelled, shown == scene else { return }
            place(own + around, keepingOthers: false)
        }
    }

    /// Reconciles the canvas with `pins`; `keepingOthers` leaves the posts
    /// around as they are while the new ones are asked for.
    private func place(_ pins: [MapPin], keepingOthers: Bool) {
        let wanted = Dictionary(pins.map { ($0.postID, $0) }, uniquingKeysWith: { first, _ in first })
        let leaving = markers.filter { id, _ in
            wanted[id] == nil && (!keepingOthers || id == PostPlacePreviewSubject.postID)
        }
        for id in leaving.keys { markers[id] = nil }
        var departures: [(id: String, marker: any MapMarker)] = []
        for (id, marker) in leaving { departures.append((id: id.rawValue, marker: marker)) }
        canvas.removeMarkers(departures)
        var arriving: [any MapMarker] = []
        for (id, pin) in wanted {
            if let marker = markers[id], marker.pin == pin { continue }
            if let moved = markers.removeValue(forKey: id) {
                canvas.removeMarkers([(id: id.rawValue, marker: moved)])
            }
            let marker = MapAnnotation(pin: pin)
            markers[id] = marker
            arriving.append(marker)
        }
        canvas.addMarkers(arriving)
    }

    @objc private func tapped(_ tap: UITapGestureRecognizer) {
        guard takesTouches, shown?.point != nil else { return }
        let coordinate = canvas.coordinate(for: tap.location(in: canvas.view))
        guard CLLocationCoordinate2DIsValid(coordinate) else { return }
        onPick?(coordinate.latitude, coordinate.longitude)
    }

    #if DEBUG
    /// Tests: the posts standing on the preview, and a touch at its centre.
    var debugPins: [MapPin] { markers.values.map(\.pin) }
    func debugPick(_ coordinate: CLLocationCoordinate2D) { onPick?(coordinate.latitude, coordinate.longitude) }
    var debugScene: PostPlaceScene? { shown }
    #endif
}

/// The post being made, as a pin: its picture, or a text post's, which the map
/// draws with the words' glyph (#2925).
@MainActor
final class PostPlacePreviewSubject {
    static let postID = PostID("post-being-placed")
    /// More than any post round it holds.
    private static let likes: Int64 = 100_000_000
    /// Under this address in the image pipeline, on this device alone.
    private static let address = "post-preview://"

    private let source: PostPlacePreviewSource
    private let picture: @MainActor () async -> UIImage?
    /// The pictures are read once per sheet.
    private var cover: URL??

    init(source: PostPlacePreviewSource, picture: @escaping @MainActor () async -> UIImage?) {
        self.source = source
        self.picture = picture
    }

    func pin(at point: PostPlacePoint) async -> MapPin {
        let picture = await loadedCover()
        return MapPin(
            postID: Self.postID, latitude: point.latitude, longitude: point.longitude,
            thumbnailURL: picture, kind: picture == nil ? .text : .photo,
            // The post the preview is about: it wins its spot over the others.
            likeCount: Self.likes
        )
    }

    private func loadedCover() async -> URL? {
        if let cover { return cover }
        var loaded: URL?
        if let image = await picture(), let url = URL(string: Self.address + UUID().uuidString) {
            for bucket in ImageBucket.allCases { source.imagePipeline.store(image, for: url, size: bucket) }
            loaded = url
        }
        cover = .some(loaded)
        return loaded
    }
}
