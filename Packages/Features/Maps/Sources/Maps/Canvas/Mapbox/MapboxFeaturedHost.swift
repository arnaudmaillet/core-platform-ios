#if DEBUG
import UIKit

/// The ONE view on the Mapbox map (#2612, epic #2607's model): the featured
/// post, held by a view annotation on its marker.
///
/// It holds the marker's own model view (`MapboxMarkerStore`) — the same
/// `PinCardView` and `MapFeaturedHalo` MapKit's featured marker uses — so the
/// featured post is exactly #2610's: a text post's bubble (`MapTextBubbleView`),
/// a media post's marker grown to its media's shape with its anticipation
/// springs, its clip playing live (`MapFeaturedPlayback`). The bubble and the
/// grown card overflow the host, unclipped, and take its taps.
///
/// - **Mapbox owns this view's `isHidden`** (it places and hides annotations):
///   the canvas hides the featured post through `content` instead.
/// - **The unfold is held** (`hold`/`release`) until the layer marker under it
///   is hidden: its anticipation and springs run on its own layer's clock,
///   paused meanwhile, so the twin the handover places on the marker stays an
///   exact twin until then (`MapFeaturedHandover`).
@MainActor
final class MapboxFeaturedHost: UIView {
    /// The featured marker's model view.
    let marker: any MapMotionMarker
    /// What the canvas hides — never `isHidden`, which is Mapbox's.
    let content = UIView()
    private(set) var isHeld = false
    /// VoiceOver's activation (`MapboxAccessibility`): the featured post's
    /// tap.
    var onAccessibilityActivate: (() -> Bool)?
    /// How far the marker stands from the annotation's point, in points: a
    /// packed face's offset from its anchor (#2629), which the view follows
    /// frame by frame. Zero for a layer marker, drawn on its point.
    var markerOffset: CGVector = .zero {
        didSet { if markerOffset != oldValue { centreMarker() } }
    }

    init(marker: any MapMotionMarker) {
        self.marker = marker
        let size = marker.bounds.size
        super.init(frame: CGRect(origin: .zero, size: size))
        clipsToBounds = false
        content.frame = bounds
        content.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        content.clipsToBounds = false
        addSubview(content)
        content.addSubview(marker)
        centreMarker()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// ⚠️ MAPBOX SIZES A VIEW ANNOTATION WITH `systemLayoutSizeFitting(<the
    /// map's size>)`, and a frame-based view answers the target: the spike's
    /// host came out the whole map, its marker off in a corner. The host
    /// states its marker's size — the grown card and the bubble overflow it.
    override func systemLayoutSizeFitting(_ targetSize: CGSize) -> CGSize { marker.bounds.size }
    override func sizeThatFits(_ size: CGSize) -> CGSize { marker.bounds.size }
    override var intrinsicContentSize: CGSize { marker.bounds.size }

    override func layoutSubviews() {
        super.layoutSubviews()
        centreMarker()
    }

    private func centreMarker() {
        marker.center = CGPoint(x: bounds.midX + markerOffset.dx, y: bounds.midY + markerOffset.dy)
    }

    /// The bubble and the grown card overflow the host: their taps are its.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard !content.isHidden else { return false }
        return marker.point(inside: convert(point, to: marker), with: event)
    }

    /// Hit-tests into the marker even where it overflows the host's bounds.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard self.point(inside: point, with: event), isUserInteractionEnabled, !content.isHidden else { return nil }
        return marker.hitTest(convert(point, to: marker), with: event) ?? marker
    }

    override func accessibilityActivate() -> Bool {
        onAccessibilityActivate?() ?? false
    }

    // MARK: - The held unfold

    /// Holds every animation in the host where it stands.
    func hold() {
        guard !isHeld else { return }
        isHeld = true
        let paused = layer.convertTime(CACurrentMediaTime(), from: nil)
        layer.speed = 0
        layer.timeOffset = paused
    }

    /// Lets them run on from where they stood.
    func release() {
        guard isHeld else { return }
        isHeld = false
        let paused = layer.timeOffset
        layer.speed = 1
        layer.timeOffset = 0
        layer.beginTime = 0
        layer.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) - paused
    }
}
#endif
