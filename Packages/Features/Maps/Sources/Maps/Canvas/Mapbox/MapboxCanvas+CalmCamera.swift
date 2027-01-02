import CoreLocation
@preconcurrency import MapboxMaps
import UIKit

// The camera moves only for you (#2923, the MVP, the owner's
// motion sickness #2582, #2599): every automatic move lasts at most a second,
// in one of three shapes by distance, keeps north and the tilt as they are,
// and stops at the first touch. The trips the viewer asked for, to where they
// are and to the post they have just published, travel (#3278).

/// How an automatic camera move goes (#2923). Pure.
enum MapCalmCamera {
    enum Shape: Equatable {
        /// A step (`screens` ≤ `stepScreens`): a straight ease, no overshoot.
        case pan(duration: TimeInterval)
        /// The same city: out, across and in — at most `maxOutZoom` levels out.
        case arc(duration: TimeInterval, outZoom: Double)
        /// Farther: no flight. The map dips, the destination appears and
        /// settles.
        case dip
        /// To where the viewer is (#3278): Mapbox's own flight, one curve out,
        /// across and in — straight in when the place is on the screen.
        case travel(duration: TimeInterval)
    }

    /// A step's farthest, in screen widths at the zoom now.
    static let stepScreens = 1.5
    /// The same city's farthest.
    static let cityScreens = 6.0
    /// A step's ease: 250–350 ms.
    static let panDurations: ClosedRange<TimeInterval> = 0.25...0.35
    static let panDuration: TimeInterval = 0.3
    /// The arc's whole length, and how far out it goes at most.
    static let arcDuration: TimeInterval = 0.9
    static let maxOutZoom = 2.0
    /// A step's zoom change at most, and the arc's: past it, the dip.
    static let panZoomChange = 1.5
    static let arcZoomChange = 3.0
    /// The dip: the map layer fades out, the destination appears a little
    /// wide and settles in.
    static let dipOut: TimeInterval = 0.15
    static let dipSettle: TimeInterval = 0.25
    static let dipWiden = 0.3
    /// The longest any automatic move lasts.
    static let longest: TimeInterval = 1
    /// A travel's, from another continent. Left to itself Mapbox's flight
    /// takes 2 to 7 s: too long for a tap.
    static let longestTravel: TimeInterval = 2
    /// Its length for no level crossed, and for each one.
    static let travelBase: TimeInterval = 0.95
    static let travelPerLevel: TimeInterval = 0.05

    /// The shape of a move `screens` screen widths away (at the zoom now)
    /// from `fromZoom` to `toZoom`; `asked`, the ease the caller wanted
    /// (kept within `panDurations`); `travels`, `MapCameraMotion.travel`.
    /// Under Reduce Motion, the dip instead of the arc and of the travel.
    static func shape(
        screens: Double, fromZoom: Double, toZoom: Double, asked: TimeInterval?, reducesMotion: Bool,
        travels: Bool = false
    ) -> Shape {
        let zoomChange = abs(toZoom - fromZoom)
        if screens <= stepScreens, zoomChange <= panZoomChange {
            let duration = asked.map { min(max($0, panDurations.lowerBound), panDurations.upperBound) } ?? panDuration
            return .pan(duration: duration)
        }
        guard !reducesMotion else { return .dip }
        if travels { return .travel(duration: travelDuration(screens: screens, fromZoom: fromZoom, toZoom: toZoom)) }
        guard screens <= cityScreens, zoomChange <= arcZoomChange else { return .dip }
        return .arc(duration: arcDuration, outZoom: outZoom(screens: screens, fromZoom: fromZoom, toZoom: toZoom))
    }

    /// The arc's top: wide enough to see both ends — the zoom out a
    /// distance of `screens` needs (log₂ of it) — never past `maxOutZoom`
    /// below the lower end.
    static func outZoom(screens: Double, fromZoom: Double, toZoom: Double) -> Double {
        let low = min(fromZoom, toZoom)
        let out = min(maxOutZoom, max(0, log2(max(screens, 1))))
        return low - out
    }

    /// How long a travel lasts: by the zoom levels it crosses, out to where
    /// both ends show (log₂ of the distance, in screens) and back in.
    static func travelDuration(screens: Double, fromZoom: Double, toZoom: Double) -> TimeInterval {
        let top = min(fromZoom - log2(max(screens, 1)), toZoom)
        let levels = (fromZoom - top) + (toZoom - top)
        return min(travelBase + travelPerLevel * levels, longestTravel)
    }

    /// How long `shape` lasts.
    static func duration(of shape: Shape) -> TimeInterval {
        switch shape {
        case .pan(let duration), .arc(let duration, _), .travel(let duration): duration
        case .dip: dipOut + dipSettle
        }
    }

    /// The cause the usage measure gives a move of `shape` (#2935): the dip
    /// is a cut, whoever asked for it (a far automatic move); the others
    /// keep their caller's.
    static func usageCause(of shape: Shape) -> MapUsageEvent.CameraCause? {
        shape == .dip ? .cut : nil
    }
}

extension MapboxCanvas {
    /// An automatic move (#2923): its shape by distance, north
    /// and the tilt kept, logged (`MAPMVP camera`).
    func calmMove(to target: CameraOptions, asked: TimeInterval?, holdsFaces: Bool, travels: Bool = false) {
        var target = target
        // North stays up and the tilt as it is: no automatic move turns or
        // tilts the map.
        target.bearing = nil
        target.pitch = nil
        let state = map.cameraState
        let toZoom = Double(target.zoom ?? state.zoom)
        let shape = MapCalmCamera.shape(
            screens: screensAway(target), fromZoom: Double(state.zoom), toZoom: toZoom, asked: asked,
            reducesMotion: UIAccessibility.isReduceMotionEnabled, travels: travels
        )
        print(String(
            format: "MAPMVP camera %@ screens=%.2f zoom=%.2f→%.2f duration=%.2fs", "\(shape)",
            screensAway(target), Double(state.zoom), toZoom, MapCalmCamera.duration(of: shape)
        ))
        calmMoveToken += 1
        endTravel()
        freeNavGlideGivesWay()
        if let cause = MapCalmCamera.usageCause(of: shape) { usageCause = cause }
        switch shape {
        case .pan(let duration):
            animateCalm { mapView.camera.ease(to: target, duration: duration, curve: .easeOut, completion: $0) }
        case .arc(let duration, let outZoom):
            arc(to: target, outZoom: outZoom, duration: duration)
        case .dip:
            dip(to: target)
        case .travel(let duration):
            travel(to: target, duration: duration)
        }
    }

    /// Mapbox's own flight (#3278, the owner 2027-01-02), soft at both ends;
    /// the faces stand aside on the way, and come back where it rests. A
    /// touch stops it where it is (`stopCalmMove`).
    private func travel(to target: CameraOptions, duration: TimeInterval) {
        isTravelling = true
        faces.standAside(true)
        animateCalm { mapView.camera.fly(to: target, duration: duration, curve: .easeInOut, completion: $0) }
    }

    /// The travel is over: at rest (`endMoving`), or stopped by a touch or
    /// another move.
    func endTravel() {
        guard isTravelling else { return }
        isTravelling = false
        faces.standAside(false)
    }

    /// How far `target`'s centre is from the camera's, in screen widths at
    /// the zoom now — through the flat map's metres, so a target past the
    /// screen (or the globe's limb) measures as well.
    func screensAway(_ target: CameraOptions) -> Double {
        guard let centre = target.center else { return 0 }
        let state = map.cameraState
        let from = MapPoint(state.center), to = MapPoint(centre)
        var dx = abs(to.x - from.x)
        dx = min(dx, MapRect.world.width - dx)
        let distance = hypot(dx, to.y - from.y)
        let width = MapboxCameraMath.visibleRect(
            center: state.center, zoom: Double(state.zoom), size: container.bounds.size
        ).width
        return width > 0 ? distance / width : 0
    }

    /// One camera animation of the calm camera's: moving from its start, at
    /// rest when it ends or is stopped.
    private func animateCalm(_ start: (@escaping AnimationCompletion) -> Cancelable) {
        beginMoving()
        _ = start { [weak self] _ in
            MainActor.assumeIsolated { self?.endMoving() }
        }
    }

    /// Out, across, in: two eases, the first to the midpoint at `outZoom`,
    /// the second to `target`. A touch between them stops the second.
    private func arc(to target: CameraOptions, outZoom: Double, duration: TimeInterval) {
        let state = map.cameraState
        let end = target.center ?? state.center
        let longitude = MapboxCameraMath.shortWay(
            to: end.longitude, from: state.center.longitude, eastOnTie: end.longitude >= state.center.longitude
        )
        let middle = CLLocationCoordinate2D(
            latitude: (state.center.latitude + end.latitude) / 2, longitude: (state.center.longitude + longitude) / 2
        )
        let token = calmMoveToken
        beginMoving()
        mapView.camera.ease(
            to: CameraOptions(center: middle, zoom: CGFloat(outZoom)), duration: duration / 2, curve: .easeIn
        ) { [weak self] position in
            MainActor.assumeIsolated {
                guard let self else { return }
                defer { self.endMoving() }
                guard position == .end, token == self.calmMoveToken else { return }
                self.animateCalm {
                    self.mapView.camera.ease(to: target, duration: duration / 2, curve: .easeOut, completion: $0)
                }
            }
        }
    }

    /// The map layer dips for `dipOut` (the chrome never does), the
    /// destination appears a little wide and settles in `dipSettle`: a far
    /// automatic move (#2923, revision 2).
    func dip(to target: CameraOptions) {
        let token = calmMoveToken
        mapView.camera.cancelAnimations()
        beginMoving()
        UIView.animate(withDuration: MapCalmCamera.dipOut, delay: 0, options: [.curveEaseIn]) { [mapView] in
            mapView.alpha = 0
        } completion: { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                defer { self.endMoving() }
                guard token == self.calmMoveToken else {
                    self.mapView.alpha = 1
                    return
                }
                var wide = target
                wide.zoom = (target.zoom ?? self.map.cameraState.zoom) - CGFloat(MapCalmCamera.dipWiden)
                self.map.setCamera(to: wide)
                UIView.animate(withDuration: MapCalmCamera.dipSettle, delay: 0, options: [.curveEaseOut]) {
                    self.mapView.alpha = 1
                }
                self.animateCalm {
                    self.mapView.camera.ease(
                        to: target, duration: MapCalmCamera.dipSettle, curve: .easeOut, completion: $0
                    )
                }
            }
        }
    }

    /// A touch stops the calm camera at once: the ease where it is, a dip
    /// back to the map as it was.
    func stopCalmMove() {
        calmMoveToken += 1
        endTravel()
        mapView.camera.cancelAnimations()
        if mapView.alpha < 1 {
            mapView.layer.removeAllAnimations()
            mapView.alpha = 1
        }
    }
}
