import UIKit

/// The pinch that changes how many photos stand per row (#3163), and its two
/// VoiceOver actions.
///
/// The page owns the gesture, because the photo under the fingers is one of its
/// own; what the gesture changes beyond it — the other albums, the swipe
/// between them, the level kept for the next opening — is the picker's, told
/// through `ZoomState`.
extension MediaAlbumPageView {
    /// The page's side of a pinch.
    @MainActor
    struct ZoomState {
        /// Whether a pinch may start: not on a page being swiped away.
        var mayBegin: () -> Bool = { true }
        /// Two fingers have the album, or it has not settled yet.
        var onHold: ((Bool) -> Void)?
        /// The grid stands at a new level.
        var onLevel: ((MediaGridLevel) -> Void)?

        fileprivate(set) var stage: MediaGridZoomStage?
        fileprivate(set) var isHolding = false
        fileprivate var pinch: UIPinchGestureRecognizer?
        /// The scale's speed when both fingers last moved, and when that was.
        fileprivate var lastMove: (speed: CGFloat, at: CFTimeInterval) = (0, 0)
        fileprivate let gate = PinchGate()
    }

    func configureZoom() {
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched))
        zoom.gate.mayBegin = { [weak self] in self?.mayPinch ?? false }
        pinch.delegate = zoom.gate
        zoom.pinch = pinch
        addGestureRecognizer(pinch)
        grid.accessibilityCustomActions = levelActions(from: nil)
    }

    private var mayPinch: Bool {
        !items.isEmpty && !awaitingReveal && bounds.width > 0 && zoom.mayBegin()
    }

    // MARK: - The gesture

    @objc private func pinched(_ pinch: UIPinchGestureRecognizer) {
        let point = pinch.location(in: self)
        switch pinch.state {
        case .began:
            hold()
            zoom.lastMove = (0, CACurrentMediaTime())
            guard !UIAccessibility.isReduceMotionEnabled else { return }
            stage(around: point).grab(at: point)
            // The first few points are spent recognising: the fingers start
            // from here, or the photo would jump to them.
            pinch.scale = 1
        case .changed:
            // ⚠️ One finger lifted, and the middle of the two jumps to the one
            // left: the gesture is over.
            guard pinch.numberOfTouches >= 2 else {
                pinch.isEnabled = false
                pinch.isEnabled = true
                return
            }
            // `velocity` is the scale's, per second.
            let speed = pinch.scale > 0 && pinch.velocity.isFinite ? pinch.velocity / pinch.scale : 0
            zoom.lastMove = (speed, CACurrentMediaTime())
            zoom.stage?.move(to: point, scale: pinch.scale)
        case .ended, .cancelled, .failed:
            let rest = CACurrentMediaTime() - zoom.lastMove.at
            let speed = MediaGridLanding.velocity(zoom.lastMove.speed, afterResting: rest)
            if let stage = zoom.stage {
                stage.release(velocity: speed)
            } else if zoom.isHolding {
                landPlainly(scale: pinch.scale, velocity: speed)
            }
        default:
            break
        }
    }

    /// Reduce Motion: nothing follows the fingers, and the level they were
    /// heading for comes in with a plain cross-fade.
    private func landPlainly(scale: CGFloat, velocity: CGFloat) {
        var widths: [MediaGridLevel: CGFloat] = [:]
        for level in MediaGridLevel.allCases { widths[level] = log(gridLayout.geometry(at: level).side) }
        let reached = (widths[level] ?? 0) + (scale > 0 ? log(scale) : 0)
        let landing = MediaGridLanding.level(logWidth: reached, velocity: velocity, from: level, widths: widths)
        let middle = CGPoint(x: bounds.midX, y: bounds.midY)
        crossFade(to: landing, around: zoom.pinch?.location(in: self) ?? middle)
        letGo()
    }

    // MARK: - Holding still

    /// Scrolling stops where it is, and so does the swipe between albums.
    private func hold() {
        guard !zoom.isHolding else { return }
        zoom.isHolding = true
        grid.isScrollEnabled = false
        grid.setContentOffset(grid.contentOffset, animated: false)
        zoom.onHold?(true)
    }

    private func letGo() {
        guard zoom.isHolding else { return }
        zoom.isHolding = false
        grid.isScrollEnabled = true
        zoom.onHold?(false)
    }

    // MARK: - The two grids

    private func model(around index: Int) -> MediaGridZoomModel {
        var geometries: [MediaGridLevel: MediaGridGeometry] = [:]
        for level in MediaGridLevel.allCases { geometries[level] = gridLayout.geometry(at: level) }
        return MediaGridZoomModel(
            geometries: geometries, anchor: index, viewport: bounds.size,
            top: grid.adjustedContentInset.top, bottom: grid.adjustedContentInset.bottom
        )
    }

    /// The photo at a point of the page, or the nearest one.
    private func index(at point: CGPoint) -> Int {
        let inAlbum = CGPoint(x: point.x, y: point.y + grid.contentOffset.y)
        return gridLayout.geometry.index(nearest: inAlbum) ?? 0
    }

    /// The grids of the gesture under way — one still landing is caught — or
    /// new ones, about the photo under the fingers.
    private func stage(around point: CGPoint) -> MediaGridZoomStage {
        if let stage = zoom.stage { return stage }
        return makeStage(around: index(at: point))
    }

    private func makeStage(around index: Int) -> MediaGridZoomStage {
        // The pictures on screen now, first: the ones a pinch starts from.
        var onScreen: [String: UIImage] = [:]
        for case let cell as MediaPickerGridCell in grid.visibleCells {
            if let id = cell.tile.representedID { onScreen[id] = cell.tile.picture }
        }
        let stage = MediaGridZoomStage(
            model: model(around: index), origin: level, offset: grid.contentOffset.y,
            source: MediaGridZoomStage.Source(
                ids: items.map(\.id),
                tile: { [weak self] in self?.tile?($0) },
                picture: { [weak self] in onScreen[$0] ?? self?.pictures.picture(of: $0) },
                fill: { [weak self] tile, id, level in self?.fill(tile, with: id, at: level) }
            )
        )
        stage.onSettled = { [weak self] in self?.settle(at: $0, photoCenter: $1) }
        stage.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(stage)
        zoom.stage = stage
        return stage
    }

    /// The album's own grid takes over, showing what the pinch's showed.
    private func settle(at level: MediaGridLevel, photoCenter: CGFloat) {
        guard let stage = zoom.stage else { return }
        zoom.stage = nil
        let isNew = level != self.level
        let offset = stage.model.restingOffset(at: level, keepingCenter: photoCenter)
        if isNew {
            apply(level, offset: offset, pictures: stage.pictures(at: level))
        } else {
            grid.setContentOffset(CGPoint(x: 0, y: offset), animated: false)
            grid.layoutIfNeeded()
        }
        stage.removeFromSuperview()
        letGo()
        if isNew { levelChanged() }
    }

    private func levelChanged() {
        grid.accessibilityCustomActions = levelActions(from: nil)
        zoom.onLevel?(level)
    }

    /// Ends a pinch at once, on the nearest level: what it was drawn from is
    /// about to change.
    func endZoom() {
        zoom.stage?.finish()
    }

    /// Another album was pinched, or the picker opens at a kept level: this one
    /// follows, unseen, its first photos on screen still there.
    func setLevel(_ new: MediaGridLevel) {
        endZoom()
        guard new != level else { return }
        guard !items.isEmpty, bounds.width > 0 else { return apply(new, offset: -grid.adjustedContentInset.top) }
        apply(new, offset: offset(at: new, around: CGPoint(x: bounds.midX, y: grid.adjustedContentInset.top)))
        grid.accessibilityCustomActions = levelActions(from: nil)
    }

    /// Where to scroll at `level` for the photo at `point` to stay there. At its
    /// top, an album stays at its top.
    private func offset(at level: MediaGridLevel, around point: CGPoint) -> CGFloat {
        guard grid.contentOffset.y > -grid.adjustedContentInset.top else { return -grid.adjustedContentInset.top }
        let index = index(at: point)
        let model = model(around: index)
        let center = model.pose(at: self.level, offset: grid.contentOffset.y).center.y
        return model.restingOffset(at: level, keepingCenter: center)
    }

    // MARK: - Without a pinch

    private func crossFade(to new: MediaGridLevel, around point: CGPoint) {
        guard new != level else { return }
        let before = snapshotView(afterScreenUpdates: false)
        apply(new, offset: offset(at: new, around: point))
        if let before {
            before.frame = bounds
            addSubview(before)
            UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseInOut]) {
                before.alpha = 0
            } completion: { _ in
                before.removeFromSuperview()
            }
        }
        levelChanged()
    }

    /// "Larger photos" and "Smaller photos", the ones there are at this level.
    /// `cell` is the photo VoiceOver stands on, kept in place and read again.
    func levelActions(from cell: MediaPickerGridCell?) -> [UIAccessibilityCustomAction] {
        var actions: [UIAccessibilityCustomAction] = []
        for (name, target) in [("Larger photos", level.larger), ("Smaller photos", level.smaller)] {
            guard let target else { continue }
            actions.append(UIAccessibilityCustomAction(name: name) { [weak self, weak cell] _ in
                self?.changeLevel(to: target, from: cell) ?? false
            })
        }
        return actions
    }

    @discardableResult
    func changeLevel(to new: MediaGridLevel, from cell: MediaPickerGridCell? = nil) -> Bool {
        guard mayPinch, !zoom.isHolding, new != level else { return false }
        let id = cell?.tile.representedID
        let middle = CGPoint(x: bounds.midX, y: bounds.midY)
        let point = cell.map { $0.convert(CGPoint(x: $0.bounds.midX, y: $0.bounds.midY), to: self) } ?? middle
        guard !UIAccessibility.isReduceMotionEnabled else {
            crossFade(to: new, around: point)
            readAgain(id)
            return true
        }
        hold()
        let stage = makeStage(around: index(at: point))
        let settled = stage.onSettled
        stage.onSettled = { [weak self] in
            settled?($0, $1)
            self?.readAgain(id)
        }
        stage.land(on: new)
        return true
    }

    /// VoiceOver goes back to the photo it was on, in its new place.
    private func readAgain(_ id: String?) {
        guard UIAccessibility.isVoiceOverRunning, let id, let path = dataSource.indexPath(for: id) else { return }
        UIAccessibility.post(notification: .layoutChanged, argument: grid.cellForItem(at: path))
    }

    #if DEBUG
    /// Internal for tests: what a pinch does, without fingers.
    func debugPinch(at point: CGPoint) -> MediaGridZoomStage {
        hold()
        let stage = stage(around: point)
        stage.grab(at: point)
        return stage
    }
    /// Internal for tests: Reduce Motion's landing.
    func debugPinchPlainly(scale: CGFloat, velocity: CGFloat) {
        hold()
        landPlainly(scale: scale, velocity: velocity)
    }
    /// Internal for tests: a photo's frame on the page, whatever its level.
    func debugFrame(of index: Int) -> CGRect {
        gridLayout.geometry.frame(at: index).offsetBy(dx: 0, dy: -grid.contentOffset.y)
    }
    #endif
}

/// A pinch starts over a scroll or a swipe between albums under way — both are
/// stopped as it does — and beside nothing else: a sheet's own drag, dismissing
/// it, would take the album away from under the fingers.
final class PinchGate: NSObject, UIGestureRecognizerDelegate {
    var mayBegin: () -> Bool = { false }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool { mayBegin() }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        other.view is UIScrollView
    }
}
