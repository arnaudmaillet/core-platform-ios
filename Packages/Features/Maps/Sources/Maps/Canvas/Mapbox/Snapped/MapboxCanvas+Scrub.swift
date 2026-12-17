import UIKit

// The swipe scrubs the step on the Mapbox map (#2931): the target grows with
// the finger (`MapFacesScene.setScrub`), nothing else moving while it aims
// (#2982), and a target off the screen is stood in for by its own thumbnail
// at the stage's edge, growing with the slide. The aim's cue (#2982, r24,
// `MapFacesScene.setAim`): the heard face's halo flowing out to the
// target — or its thumbnail — as it locks (r26, r28), the target's pre-halo
// (up to full once a release now steps), the other satellites dimmed.

extension MapboxCanvas {
    /// What the swipe scrubs now; nil: nothing (the faces rewind).
    func snappedScrub(_ scrub: MapSnappedScrub?) {
        guard let scrub else {
            faces.clearScrub()
            faces.setAim(target: nil, onScreen: false, edge: nil, armed: false)
            aimThumb?.hide()
            return
        }
        faces.setScrub(target: scrub.target.id, onScreen: scrub.onScreen, progress: scrub.progress)
        guard !scrub.onScreen else {
            faces.setAim(target: scrub.target.id, onScreen: true, edge: nil, armed: scrub.armed)
            aimThumb?.hide()
            return
        }
        let thumb = showAimThumb(for: scrub)
        faces.setAim(
            target: scrub.target.id, onScreen: false, edge: thumb.map { container.convert($0, to: mapView) },
            armed: scrub.armed
        )
    }

    /// A swipe toward an empty way (#2989): the heard face leans toward
    /// `direction` by the finger's `slide` (nil: a flick, out and back).
    func snappedResist(toward direction: CGVector, slide: CGFloat?) {
        faces.lean(toward: direction, slide: slide)
    }

    /// The finger lifted or turned toward a face: the lean springs back.
    func snappedResistEnded() {
        faces.endLean()
    }

    /// A finger aims (#2982): the faces hold still — no pass, no push — till
    /// it lifts.
    func snappedAimHold(_ holds: Bool) {
        faces.setAimHold(holds)
    }

    /// The finger lifted: the step goes on from where it was (`commits`),
    /// else the faces rewind.
    func snappedScrubEnded(commits: Bool) {
        onUsage?(.scrubReleased(short: !commits))
        faces.endAim(commits: commits)
        faces.endScrub(commits: commits)
        aimThumb?.hide()
    }

    /// The ghost thumb lifted (#2940): the faces rewind as after a release
    /// short of the reach; the usage measure counts no scrub of the viewer's.
    func snappedGhostScrubEnded() {
        faces.endAim(commits: false)
        faces.endScrub(commits: false)
        aimThumb?.hide()
    }

    /// The off-screen target's thumbnail where the line from the heard face
    /// toward it meets the stage's edge, inset, its side growing with the
    /// slide (`MapStepScrub.edgeThumbSide`): where it stands in the
    /// container, nil when none shows.
    @discardableResult
    private func showAimThumb(for scrub: MapSnappedScrub) -> CGPoint? {
        let thumb = aimThumb ?? makeAimThumb()
        let side = MapStepScrub.edgeThumbSide(progress: scrub.progress)
        let inset = MapAimEdgeThumb.edgeInset + MapStepScrub.edgeThumbSides.upperBound / 2
        let stage = container.bounds.insetBy(dx: inset, dy: inset)
        let corner = max(0, MapAimEdgeThumb.displayCorner(of: container) - inset)
        let towards = CGVector(dx: scrub.target.centre.x - scrub.origin.x, dy: scrub.target.centre.y - scrub.origin.y)
        guard let point = MapSnappedAim.edgePoint(
            from: mapView.convert(scrub.origin, to: container), direction: towards, in: stage, corner: corner
        ) else {
            thumb.hide()
            return nil
        }
        thumb.show(store.entry(scrub.target.id)?.view.card.imageView.image, side: side, at: point)
        return point
    }

    private func makeAimThumb() -> MapAimEdgeThumb {
        let thumb = MapAimEdgeThumb(frame: .zero)
        container.addSubview(thumb)
        aimThumb = thumb
        return thumb
    }
}

/// The off-screen target's stand-in (#2931): its own picture, round, small,
/// at the stage's edge — the face it will land on, not a light.
@MainActor
final class MapAimEdgeThumb: UIImageView {
    /// Its gap from the stage's edge, in points.
    static let edgeInset: CGFloat = 12
    static let fade = 0.12

    /// The display's corner radius as `view` sees it (concentric with its
    /// container, iOS 26's `effectiveRadius`); `fallback` before it is laid
    /// out in a window.
    static func displayCorner(of view: UIView, fallback: CGFloat = 55) -> CGFloat {
        let radius = view.effectiveRadius(corner: .topLeft)
        return radius > 0 ? radius : fallback
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentMode = .scaleAspectFill
        clipsToBounds = true
        backgroundColor = .secondarySystemFill
        layer.borderColor = UIColor.white.cgColor
        layer.borderWidth = 1.5
        alpha = 0
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show(_ picture: UIImage?, side: CGFloat, at centre: CGPoint) {
        if let picture, image !== picture { image = picture }
        bounds = CGRect(x: 0, y: 0, width: side, height: side)
        self.center = centre
        layer.cornerRadius = side / 2
        guard alpha < 1 else { return }
        UIView.animate(withDuration: Self.fade, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.alpha = 1
        }
    }

    func hide() {
        guard alpha > 0 else { return }
        UIView.animate(withDuration: Self.fade, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.alpha = 0
        }
    }
}
