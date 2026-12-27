import DesignSystem
import MediaCore
import UIKit

/// The map coming in at a launch (#3196): a veil of the map's own ground over
/// it until its first whole frame is drawn.
///
/// The launch screen (`LaunchCurtain`) covers all of it when the map is in
/// time. Past its limit the interface shows, with a loader here; the map then
/// fades in, already where it belongs.
///
/// ⚠️ NEVER COVERED FOR GOOD: with no network and nothing on the device, no
/// whole frame ever comes. After `longest` the map shows as it is.
@MainActor
final class MapLaunchArrival {
    /// The longest the veil waits for a whole frame.
    static let longest: TimeInterval = 4

    /// Whether the map is still under its veil: nobody sees it, so a camera
    /// move is made at once.
    private(set) var isWaiting = false
    private let clock: LoadingClock
    private var isDrawn = false
    private var veil: UIView?
    private var loaderGate: LoaderGate?
    private var limit: LoadingTimer?
    private var waiting: [@MainActor () -> Void] = []

    init(clock: LoadingClock = .system) {
        self.clock = clock
    }

    /// Veils `canvas` until it is drawn.
    func cover(_ canvas: any MapCanvas) {
        guard !isWaiting, !isDrawn else { return }
        isWaiting = true
        let veil = UIView(frame: canvas.view.bounds)
        veil.backgroundColor = canvas.view.backgroundColor
        veil.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        // The map takes the touches it always did.
        veil.isUserInteractionEnabled = false
        let loader = AppLoaderView(size: .medium)
        loader.constrain(in: veil) { parent in
            loader.centerXAnchor.constraint(equalTo: parent.centerXAnchor)
            loader.centerYAnchor.constraint(equalTo: parent.centerYAnchor)
        }
        canvas.view.addSubview(veil)
        self.veil = veil
        // The launch screen's own time: the loader never shows before it.
        let gate = LoaderGate(loader: loader, grace: LaunchCurtain.longestHold, clock: clock)
        gate.begin()
        loaderGate = gate
        limit = clock.schedule(Self.longest) { [weak self] in self?.drawn() }
        canvas.whenDrawn { [weak self] in
            LaunchTimeline.mark("map.drawn")
            self?.drawn()
        }
    }

    /// `ready` runs once the map is drawn, or its screen leaves (`leave`).
    func whenReady(_ ready: @escaping @MainActor () -> Void) {
        guard isWaiting, !isDrawn else { return ready() }
        waiting.append(ready)
    }

    /// The map's screen leaves: nothing waits for it any more.
    func leave() {
        let ready = waiting
        waiting = []
        ready.forEach { $0() }
    }

    private func drawn() {
        guard isWaiting, !isDrawn else { return }
        isDrawn = true
        limit?.cancel()
        // Seen loading, the map fades in; under the launch screen the veil
        // just goes, that screen's fade being the only one.
        let fades = loaderGate?.isShowing == true
        loaderGate?.end { [weak self] in self?.lift(fading: fades) }
        leave()
    }

    private func lift(fading: Bool) {
        isWaiting = false
        loaderGate = nil
        guard let veil else { return }
        self.veil = nil
        guard fading else { return veil.removeFromSuperview() }
        UIView.animate(withDuration: AppearMotion.fadeDuration, delay: 0, options: [.curveEaseOut]) {
            veil.alpha = 0
        } completion: { _ in
            veil.removeFromSuperview()
        }
    }
}
