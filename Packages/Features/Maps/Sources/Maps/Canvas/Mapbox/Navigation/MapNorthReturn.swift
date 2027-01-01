import CoreGraphics
@preconcurrency import MapboxMaps
import QuartzCore
import UIKit

/// The way back to north (#3275): the map turned under two fingers comes back
/// north up once the last one lifts, the short way round. Pure.
struct MapNorthTurn: Equatable {
    static let duration: TimeInterval = 0.3

    /// Degrees from north at the start, in −180…180.
    let from: Double
    let start: TimeInterval

    /// Nil: north is already up.
    init?(bearing: Double, at time: TimeInterval) {
        var turned = bearing.truncatingRemainder(dividingBy: 360)
        if turned > 180 { turned -= 360 }
        if turned < -180 { turned += 360 }
        guard abs(turned) > 0.001 else { return nil }
        from = turned
        start = time
    }

    func isOver(at time: TimeInterval) -> Bool { time - start >= Self.duration }

    /// The bearing at `time`: fast first, settling (a cubic ease-out).
    func bearing(at time: TimeInterval) -> Double {
        guard !isOver(at: time) else { return 0 }
        let left = 1 - max(0, time - start) / Self.duration
        return from * left * left * left
    }
}

/// What the way back asks of the map: `MapboxCanvas`, a fake in tests.
@MainActor
protocol MapNorthReturnHost: AnyObject {
    var northBearing: Double { get }
    var northIsInstant: Bool { get }
    /// One move from `northWillTurn` to `northDidTurn`, whatever glides
    /// beside it: the map rests once, after both.
    func northWillTurn()
    func northTurns(to bearing: Double)
    func northDidTurn()
}

/// Runs `MapNorthTurn` on the display's frames.
///
/// ⚠️ IT SETS ONLY THE BEARING, turning about the host's own point, so the
/// centre moves a little when that point is not the camera's. Never the zoom:
/// it runs beside Mapbox's inertia, which sets only the centre.
@MainActor
final class MapNorthReturn: NSObject {
    weak var host: (any MapNorthReturnHost)?
    private var turn: MapNorthTurn?
    private var link: CADisplayLink?
    private let runsOnDisplay: Bool

    var isRunning: Bool { turn != nil }

    /// `runsOnDisplay` false: a test calls `tick` itself.
    init(runsOnDisplay: Bool = true) {
        self.runsOnDisplay = runsOnDisplay
        super.init()
    }

    /// The last finger lifted.
    func fingersLifted(at time: TimeInterval = CACurrentMediaTime()) {
        guard turn == nil, let host, let turn = MapNorthTurn(bearing: host.northBearing, at: time) else { return }
        host.northWillTurn()
        guard !host.northIsInstant else {
            host.northTurns(to: 0)
            host.northDidTurn()
            return
        }
        self.turn = turn
        guard runsOnDisplay else { return }
        let link = CADisplayLink(target: self, selector: #selector(step(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// A finger landed: the map stays as it is turned, in this very event. Its
    /// lift starts again. The move's end is told on the next turn, once every
    /// recogniser knows the finger is down.
    func touched() {
        guard isRunning else { return }
        halt()
        Task { @MainActor [weak host] in host?.northDidTurn() }
    }

    /// North at once: the map leaves the screen.
    func finish() {
        guard isRunning else { return }
        halt()
        host?.northTurns(to: 0)
        host?.northDidTurn()
    }

    @objc private func step(_ link: CADisplayLink) { tick(at: link.targetTimestamp) }

    func tick(at time: TimeInterval) {
        guard let turn else { return }
        guard let host else { return halt() }
        host.northTurns(to: turn.bearing(at: time))
        guard self.turn != nil, turn.isOver(at: time) else { return }
        halt()
        host.northDidTurn()
    }

    private func halt() {
        link?.invalidate()
        link = nil
        turn = nil
    }
}

extension MapboxCanvas: MapNorthReturnHost {
    var northBearing: Double { map.cameraState.bearing }
    var northIsInstant: Bool { UIAccessibility.isReduceMotionEnabled }

    func northWillTurn() {
        beginMoving()
        map.beginAnimation()
    }

    /// About the free map's centre, where the reticle stands.
    func northTurns(to bearing: Double) {
        map.setCamera(to: CameraOptions(anchor: focusSpot, bearing: bearing))
    }

    func northDidTurn() {
        map.endAnimation()
        guard movers > 0 else { return }
        endMoving()
        // A glide that came to look still meanwhile was left to run.
        if freeNavGlide.isGliding, freeNavGlide.stillNoted, movers == 1 { mapView.camera.cancelAnimations() }
    }
}
