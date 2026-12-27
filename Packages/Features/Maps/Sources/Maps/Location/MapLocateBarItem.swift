import CoreLocation
import DesignSystem
import UIKit

/// The map's location button in the top bar (#3162): `[bell] [locate] …`, a
/// guest's alone at the leading edge. It takes the map to where the person is
/// (`MapLocateFlight`).
///
/// One native item in a bubble of its own, the same instance for as long as
/// the map lives (#1679, #2331). Its glyph is always the outline, allowed or
/// not (the owner, 2026-12-27, #2958): only its words follow the permission.
/// The kit's loader takes the glyph's place while the first position is on its
/// way. A tap plays the arrow's own animation (#3179); the loader ends it.
@MainActor
final class MapLocateBarItem {
    static let identifier = "map.locate"
    static let waitingLabel = "Finding where you are"

    let item: UIBarButtonItem
    private(set) var permission: LocationPermission?
    private(set) var isShowingLoader = false

    /// The wait's clock: the loader's grace and the give-up both read it, so
    /// a test steps them. Set before the first wait.
    var clock: LoadingClock = .system
    private lazy var gate = LoaderGate(clock: clock) { [weak self] showing in self?.show(loader: showing) }
    /// Bumped by every wait, so an old wait's give-up cannot end a newer one.
    private var waitGeneration = 0
    private var onTap: () -> Void
    private lazy var animated = AnimatedBarIcon(.location, on: item, traits: traits) { [weak self] in self?.showArrow() }
    /// Where the bar's appearance and the screen's scale are read.
    private let traits: () -> UITraitCollection

    init(traits: @escaping () -> UITraitCollection = { .current }, onTap: @escaping () -> Void) {
        self.traits = traits
        self.onTap = onTap
        let relay = Relay()
        item = BarItems.icon(id: Self.identifier, image: AppSymbol.location.image(role: .control), label: "") { relay.fire?() }
        item.accessibilityIdentifier = Self.identifier
        // Two circles beside the bell, never one pill (#3093).
        item.sharesBackground = false
        relay.fire = { [weak self] in self?.tapped() }
    }

    /// Dressed for `permission`, in place; what is already right is not
    /// written again.
    func apply(_ permission: LocationPermission) {
        guard permission != self.permission else { return }
        self.permission = permission
        if !isShowingLoader { applyWords() }
    }

    private func applyWords() {
        item.accessibilityLabel = permission == .allowed ? "Go to where you are" : "Use your location"
        item.accessibilityHint = permission == .denied ? "Opens Settings" : nil
    }

    // MARK: - The wait (#1775)

    var isWaiting: Bool { gate.isArmed || gate.isShowing }

    /// Waiting for the first position: past the loader's grace, the loader in
    /// the glyph's place. Past `LoadingTiming.takingLonger` the wait ends and
    /// `onGiveUp` says so.
    func setWaiting(_ waiting: Bool, onGiveUp: (@MainActor () -> Void)? = nil) {
        waitGeneration += 1
        guard waiting else { return gate.end() }
        gate.begin()
        let generation = waitGeneration
        clock.after(LoadingTiming.takingLonger) { [weak self] in
            guard let self, waitGeneration == generation, isWaiting else { return }
            gate.end()
            onGiveUp?()
        }
    }

    private func show(loader: Bool) {
        isShowingLoader = loader
        if loader { animated.stop() }
        BarItems.setBusy(loader, on: item, label: Self.waitingLabel)
        // The permission may have changed meanwhile.
        if !loader { applyWords() }
    }

    private func tapped() {
        guard !isWaiting else { return }
        animated.tapped()
        onTap()
    }

    /// The arrow at rest.
    private func showArrow() { item.image = BarItems.glyph(AppSymbol.location.image(role: .control)) }

    /// The item is made before `self` may be captured.
    @MainActor private final class Relay { var fire: (() -> Void)? }

    #if DEBUG
    /// Internal for tests: runs the loader's grace out.
    func debugElapseGrace() { gate.debugElapseGrace() }
    /// Internal for tests: a tap.
    func debugTap() { tapped() }
    /// Internal for tests: whether the arrow is moving.
    var debugArrowMoves: Bool { animated.isMoving }
    #endif
}
