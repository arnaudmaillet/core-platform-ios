// ⚠️ THE WHOLE FILE: DEBUG only — the map's debug overlay (#2981).
#if DEBUG
import CoreGraphics
@preconcurrency import MapboxMaps
import QuartzCore
import UIKit

/// The faces scene, as the debug overlay sees it (#2981): each layout as it
/// lands, each frame drawn, and the freeze.
@MainActor
protocol MapFacesDebugTap: AnyObject {
    /// The freeze (#2981): no placement pass runs while it holds.
    var holdsPasses: Bool { get }
    /// `layout` is about to be drawn; the scene still holds the last one.
    func layoutWillApply(_ layout: PlacementLayout)
    /// A frame of the faces was drawn.
    func frameDrawn()
}

/// The map's debug overlay (#2981, epic #2920): which post is heard and
/// why, and what each placement pass does to the faces, drawn over them.
///
/// ⚠️ IT CHANGES NO BEHAVIOUR. It reads: the focus spot and the comfort
/// zone, the layouts as they land, the top three's own scores, the camera.
/// It is told, never asked: the focus, the scene and the canvas call it
/// when it is on —
/// off, none of them holds it — and it answers nothing back but the freeze,
/// which is its purpose. It draws when the map's state changes and on the
/// faces' own frames while the map or a face moves; at rest it asks for no
/// frame (`MapDebugOverlayView`).
@MainActor
final class MapDebugOverlay: MapFacesDebugTap {
    let hub: MapDebugOverlayHub
    weak var canvas: MapboxCanvas?
    let view = MapDebugOverlayView()

    // The frame: the camera, the freeze.
    var frozenSince: CFTimeInterval?
    var cameraLine = "—"
    private var moveStarted: CFTimeInterval?
    /// The marks follow the moving map at most this often: 30 Hz.
    static let frameInterval: CFTimeInterval = 1.0 / 30
    var drawnAt: CFTimeInterval = 0
    var trailing = false
    // The face changes and the groups (`MapDebugOverlay+Faces`).
    var changes: [MapDebugFaceChanges.Change] = []
    var departures: [Departure] = []
    var churn = MapDebugFaceChanges.Churn()
    var passes = 0
    // The top three (`MapDebugOverlay+TopThree`).
    var topThree: TopThree?
    var latch = "—"
    var latchWasReset = false
    var lastData: Int?
    /// The last glide's decision (`MapDebugOverlay+Glide`).
    var lastGlide: MapGlideDecision?

    init(canvas: MapboxCanvas, hub: MapDebugOverlayHub) {
        self.canvas = canvas
        self.hub = hub
        view.base.build = { [weak self] in self?.buildBase() ?? MapDebugDrawing() }
        view.changes.build = { [weak self] in self?.buildChanges() ?? MapDebugDrawing() }
        view.changes.layer.opacity = 0
        hub.follow(self) { [weak self] in self?.switchesChanged() }
        switchesChanged()
    }

    var isOn: Bool { hub.switches.isOn }

    /// The switches changed: the overlay joins the map or leaves it, and
    /// the focus and the scene hold it only while it is on.
    func switchesChanged() {
        guard let canvas else { return }
        let on = isOn
        canvas.focusNav.debugObserver = on ? self : nil
        canvas.faces.debugTap = on ? self : nil
        canvas.glideSteering.onDecision = on ? { [weak self] in self?.glideDecided($0) } : nil
        if on, view.superview == nil {
            view.frame = canvas.container.bounds
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            canvas.container.addSubview(view)
        } else if !on {
            view.removeFromSuperview()
        }
        let wasFrozen = frozenSince != nil
        frozenSince = hub.switches.freeze ? frozenSince ?? CACurrentMediaTime() : nil
        // The freeze lifted: the pass it held runs at the next frame.
        if wasFrozen, !hub.switches.freeze { canvas.faces.setNeedsFrame() }
        view.redraw()
    }

    // MARK: - The scene

    var holdsPasses: Bool { hub.switches.freeze }

    /// A faces' frame: while the map or a face moves, the marks follow, at
    /// most `frameInterval` apart; at rest, nothing.
    func frameDrawn() {
        guard let canvas, canvas.movers > 0 || canvas.faces.isAnimating else { return }
        let now = CACurrentMediaTime()
        guard now - drawnAt >= Self.frameInterval else {
            // The last frame of a move is drawn too, once: one trailing
            // redraw, no clock.
            guard !trailing else { return }
            trailing = true
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.frameInterval) { [weak self] in
                MainActor.assumeIsolated {
                    self?.trailing = false
                    self?.view.redraw()
                }
            }
            return
        }
        drawnAt = now
        view.redraw()
    }

    // MARK: - The camera

    /// A camera move began (`usageMoveBegan`): `cause` as the site named
    /// it, nil for the app's own; `fresh` when the map was at rest.
    func cameraMoveBegan(cause: MapUsageEvent.CameraCause?, fresh: Bool) {
        guard isOn, fresh || cause != nil else { return }
        let named = cause?.rawValue ?? "app"
        cameraLine = named
        if fresh { moveStarted = CACurrentMediaTime() }
        hub.record(.camera, "begins: \(named)")
        view.redraw()
    }

    /// The map is at rest.
    func cameraRested() {
        guard isOn, let canvas else { return }
        let seconds = moveStarted.map { CACurrentMediaTime() - $0 } ?? 0
        moveStarted = nil
        hub.record(.camera, String(format: "rests after %.2f s at zoom %.2f", seconds, Double(canvas.map.cameraState.zoom)))
        view.redraw()
    }

    static func list(_ ids: [String]) -> String { ids.isEmpty ? "none" : ids.joined(separator: ",") }
}
#endif
