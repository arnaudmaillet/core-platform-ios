import LaunchArguments
@preconcurrency import MapboxMaps
import UIKit

// The lasting free mode on the Mapbox map (#2809): the double tap on the
// map's ground that toggles it, and its look — the ripple in the faces'
// layer, the edge light (or the pill) above the map and under the chrome.

extension MapboxCanvas {
    /// Adds the double tap (`installSnappedNav`). It begins only on the
    /// map's ground: a tap on a face opens its post at once, as ever — the
    /// faces' tap never waits for this one.
    func installFreeToggle() {
        let doubleTap = MapGroundDoubleTapRecognizer(target: self, action: #selector(groundDoubleTapped(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.delegate = freeToggleDelegate
        freeToggleDelegate.canvas = self
        mapView.addGestureRecognizer(doubleTap)
        // The edge light made ahead (`makeFreeIndicator`): its shader is
        // compiled before the first tap, not on its frame. None with the MVP
        // (#2924): no lasting free mode.
        if !style.isCalm, MapFreeIndicatorStyle.launch() == .edge { freeGlow = MapFreeGlowMetalView() }
        #if DEBUG
        // `-map-free-demo`: on at a third across, two thirds down, 6 s in;
        // off 5 s later — the ripple and the edge light, filmed with no hand.
        if LaunchArgument.mapFreeDemo.isPassed() {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(6))
                guard let self else { return }
                let point = CGPoint(x: container.bounds.width / 3, y: container.bounds.height * 2 / 3)
                snappedNav?.toggleFreeLock(at: point)
                try? await Task.sleep(for: .seconds(5))
                snappedNav?.toggleFreeLock(at: point)
            }
        }
        #endif
    }

    /// The second tap lifted on the ground, quickly and in place: the quick
    /// zoom's double tap (its second touch held or moved) is left alone.
    @objc func groundDoubleTapped(_ recognizer: MapGroundDoubleTapRecognizer) {
        guard recognizer.state == .ended, recognizer.secondPressWasQuick,
              !MapEdgeZoomArbitration.isUnderWay(mapView.gestures.quickZoomGestureRecognizer.state) else { return }
        // The MVP (#2924): the double tap zooms in, as every map does.
        guard !style.isCalm else { return zoomIn(at: recognizer.location(in: mapView)) }
        snappedNav?.toggleFreeLock(at: recognizer.location(in: container))
    }

    /// VoiceOver's "Free navigation" action and the pill's tap: the toggle
    /// from the map's centre.
    func toggleFreeLockFromCentre() {
        snappedNav?.toggleFreeLock(at: nil)
    }

    /// The look of the toggle (`MapSnappedNavHost`): on, a ripple out from
    /// `point`; off, a ripple in from the screen's edges onto `landing`, the
    /// face the halo goes back to (the owner 2026-12-09) — the edge light
    /// lit or let go, and VoiceOver told.
    func snappedFreeLockChanged(_ isOn: Bool, at point: CGPoint?, landing: MapSnappedPick.Candidate?) {
        let origin = point ?? CGPoint(x: container.bounds.midX, y: container.bounds.midY)
        let wave = MapFreeWave(origin: origin, in: container.bounds.size, start: CACurrentMediaTime())
        if !UIAccessibility.isReduceMotionEnabled {
            // Off with no face to land on: the ripple closes in on the tap.
            let target = landing?.centre ?? mapView.convert(origin, from: container)
            faces.startWave(MapFreeWave(
                origin: target, in: mapView.bounds.size, start: wave.start, inward: !isOn
            ))
        }
        if isOn {
            freeIndicator?.removeFromSuperview()
            let indicator = makeFreeIndicator()
            freeIndicator = indicator
            indicator.show(from: origin, wave: wave)
        } else if let indicator = freeIndicator {
            freeIndicator = nil
            // A quick second toggle may have put it back: then it stays.
            indicator.hide(into: origin, wave: wave) { [weak self, weak indicator] in
                guard let indicator, self?.freeIndicator !== indicator else { return }
                indicator.removeFromSuperview()
            }
        }
        UIAccessibility.post(notification: .announcement, argument: isOn ? "Free navigation on" : "Free navigation off")
        refreshFreeAction()
    }

    /// The edge light over the whole map, or the pill under the top bar —
    /// above the map and the edge zoom's ruler, beneath the screen's chrome.
    private func makeFreeIndicator() -> any MapFreeIndicator {
        switch MapFreeIndicatorStyle.launch() {
        case .edge:
            let glow = freeGlow ?? MapFreeGlowMetalView()
            freeGlow = glow
            glow.frame = container.bounds
            glow.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            container.addSubview(glow)
            glow.layoutIfNeeded()
            return glow
        case .pill:
            let pill = MapFreePillView()
            pill.onTap = { [weak self] in self?.toggleFreeLockFromCentre() }
            pill.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(pill)
            NSLayoutConstraint.activate([
                pill.centerXAnchor.constraint(equalTo: container.centerXAnchor),
                pill.topAnchor.constraint(equalTo: container.safeAreaLayoutGuide.topAnchor, constant: 8),
            ])
            container.layoutIfNeeded()
            return pill
        }
    }

    /// The map's "Free navigation" action for VoiceOver, which takes the
    /// double tap for itself (#2809): on every post the map reads out, and
    /// on the map itself (`MapboxAccessibility`).
    var freeAction: UIAccessibilityCustomAction? {
        guard let navigator = snappedNav, !style.isCalm else { return nil }
        let name = navigator.isFreeLocked ? "Leave free navigation" : "Free navigation"
        return UIAccessibilityCustomAction(name: name) { [weak self] _ in
            self?.toggleFreeLockFromCentre()
            return true
        }
    }

    /// One zoom level in about `point` (#2924, the MVP's double tap): no
    /// mode, no wave, no frame — Apple's and Google's maps' gesture.
    func zoomIn(at point: CGPoint) {
        let zoom = MapboxCameraMath.clamp(Double(map.cameraState.zoom) + Self.doubleTapZoom)
        onUsage?(.doubleTapped(zoom: Double(map.cameraState.zoom)))
        usageCause = .finger
        move(
            to: CameraOptions(anchor: point, zoom: CGFloat(zoom)),
            motion: .ease(duration: Self.doubleTapZoomDuration, curve: .easeOut), automatic: false
        )
    }

    /// The double tap's zoom: one level, in 0.3 s.
    static let doubleTapZoom = 1.0
    static let doubleTapZoomDuration: TimeInterval = 0.3

    func refreshFreeAction() {
        mapView.accessibilityCustomActions = freeAction.map { [$0] }
        accessibility.setNeedsRebuild()
    }
}

/// The ground's double tap (#2809): it keeps how long the second touch was
/// down, so the quick zoom's double tap — whose second touch holds, then
/// drags — never toggles anything.
final class MapGroundDoubleTapRecognizer: UITapGestureRecognizer {
    /// The longest a quick second tap stays down, in seconds.
    static let quickPress: TimeInterval = 0.3
    private var pressedAt: TimeInterval = 0
    private(set) var secondPressWasQuick = false

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        pressedAt = touches.first?.timestamp ?? 0
        super.touchesBegan(touches, with: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        let liftedAt = touches.first?.timestamp ?? pressedAt
        secondPressWasQuick = liftedAt - pressedAt <= Self.quickPress
        super.touchesEnded(touches, with: event)
    }

    override func reset() {
        super.reset()
        secondPressWasQuick = false
    }
}

/// Lets the double tap begin only on the map's ground, never on a face, and
/// recognise alongside the map's own gestures.
@MainActor
final class MapFreeToggleDelegate: NSObject, UIGestureRecognizerDelegate {
    weak var canvas: MapboxCanvas?

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let canvas, canvas.snappedNav != nil else { return false }
        return canvas.faceHit(at: gestureRecognizer.location(in: canvas.mapView)) == nil
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}
