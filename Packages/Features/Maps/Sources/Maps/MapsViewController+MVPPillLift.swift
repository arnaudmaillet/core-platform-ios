import UIKit

// The heard face's menu opens downward out of its pill (#2948, the owner
// 2026-12-15, `MapHeardMenuLift`): the pill attaches the menu under itself,
// and a pill too low for the menu first rises with its face — the map's calm
// pan by the shortfall, the pill riding the face — then the menu opens. From
// the pill's own long press and from the face's (#2928) alike. The map stays
// where it rose once the menu closes.

extension MapsViewController {
    /// The pill's own long press asks first (`MenuSurface.defersMenu`).
    func wireHeardMenuLift(_ pill: MapHeardPillView) {
        pill.surface.defersMenu = { [weak self] in self?.liftsForMenu() ?? false }
    }

    /// Opens the heard face's menu out of the pill: at once, or once the map
    /// has risen under a pill too low for it.
    func openHeardMenu() {
        guard let pill = mvp.heardPill, !liftsForMenu() else { return }
        pill.openMenu()
    }

    /// Whether the map rises first for the menu: if so, the rise starts and
    /// the menu opens once the map rests (`heardMenuLiftRested`). Only from a
    /// pill at rest. The pill rides its face up — or, standing above it (the
    /// row under the face), leaves now and arrives under it at rest: it
    /// changes sides, and never jumps (#2948).
    func liftsForMenu() -> Bool {
        // One rise per menu: at rest the placement may set the face a few
        // points off its anchor, and UIKit slides the menu by that much.
        guard CACurrentMediaTime() - mvp.menuLiftedAt > Self.menuLiftOnce else { return false }
        guard mvp.pillMotion.allowsMenu, let pill = mvp.heardPill, let lift = heardMenuLift(), lift > 0,
              let mapbox = canvas as? MapboxCanvas, let face = mapbox.heardFaceFrame,
              mvp.pillMotion.liftStarted() else { return false }
        #if DEBUG
        print(String(format: "MAPMVP pill menu lift %.1f pt t=%.3f face=%@", lift, CACurrentMediaTime(),
                     NSCoder.string(for: face.frame)))
        #endif
        let leaves = pill.frame.maxY <= mapbox.mapView.convert(face.frame, to: view).minY
        pill.isUserInteractionEnabled = false
        if leaves {
            mvp.pillRider.stop()
            pill.leave(reduceMotion: UIAccessibility.isReduceMotionEnabled) {}
        } else {
            mvp.pillRider.hold(for: MapCalmCamera.panDuration + Self.pillSettle) { [weak self] progress in
                self?.ridePill(progress: progress)
            }
        }
        mvp.menuLift = (mapbox.riseForMenu(by: lift), leaves)
        return true
    }

    /// How far the map rises for the heard menu now (`MapHeardMenuLift`), in
    /// points; nil without a heard face, its menu, or a window.
    func heardMenuLift() -> CGFloat? {
        guard let menu = mvp.heardPill?.menu, let mapbox = canvas as? MapboxCanvas,
              let face = mapbox.heardFaceFrame, let window = view.window else { return nil }
        let bottom = window.bounds.maxY - window.safeAreaInsets.bottom
        return MapHeardMenuLift.lift(
            face: mapbox.mapView.convert(face.frame, to: window),
            menuHeight: MapHeardMenuLift.menuHeight(of: menu, size: traitCollection.preferredContentSizeCategory),
            bottom: bottom,
            freeTop: mapbox.mapView.convert(mapbox.topThreeViewport, to: window).minY,
            margin: MapSnappedNavTuning.standard.faceMargin,
            edgeShift: mapbox.heardEdgeLift
        )
    }

    /// The menu opening right after a rise takes no second one.
    static let menuLiftOnce: CFTimeInterval = 1

    /// The map rested (`canvasDidRest`): after the rise, the pill is at rest
    /// under its face again — arriving there if it left — and the menu opens
    /// out of it; unless a touch stopped the rise (the viewer took the map)
    /// or a step took the pill meanwhile.
    func heardMenuLiftRested() {
        guard let lift = mvp.menuLift else { return }
        mvp.menuLift = nil
        let finished = (canvas as? MapboxCanvas)?.calmMoveToken == lift.token
        guard mvp.pillMotion.liftLanded() else { return }
        landAfterLift(pillLeft: lift.pillLeft, opens: finished, tries: MapSnappedNavTuning.standard.landingTries)
    }

    /// ⚠️ THE FACES' PASS AT REST MAY COME A FRAME AFTER IT: the heard face
    /// has no frame yet at the camera's rest (measured), so the pill waits for
    /// it as a step's landing does (`landingRetry`, `landingTries`), then
    /// lands under it.
    private func landAfterLift(pillLeft: Bool, opens: Bool, tries: Int) {
        guard let pill = mvp.heardPill, mvp.pillMotion.allowsMenu else { return }
        if (canvas as? MapboxCanvas)?.heardFaceFrame == nil, tries > 0 {
            let retry = MapSnappedNavTuning.standard.landingRetry
            DispatchQueue.main.asyncAfter(deadline: .now() + retry) { [weak self] in
                self?.landAfterLift(pillLeft: pillLeft, opens: opens, tries: tries - 1)
            }
            return
        }
        ridePill(progress: 0)
        mvp.menuLiftedAt = CACurrentMediaTime()
        guard pillLeft else {
            pill.isUserInteractionEnabled = true
            if opens { pill.openMenu() }
            return
        }
        pill.arrive(reduceMotion: UIAccessibility.isReduceMotionEnabled) { [weak self] in
            guard opens, self?.mvp.pillMotion.allowsMenu == true else { return }
            pill.openMenu()
        }
    }
}
