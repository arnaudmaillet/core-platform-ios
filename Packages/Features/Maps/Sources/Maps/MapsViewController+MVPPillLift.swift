import UIKit

// The heard face's menu opens out of its pill, away from the face (#2948,
// the owner 2026-12-15, `MapHeardMenuLift`): downward from a pill under its
// face, upward from a pill above it. A pill short of room that way first
// moves with its face — the map's calm pan by the shortfall, up for a pill
// under its face, down for one above it, the pill riding the face — then the
// menu opens. From the pill's own long press and from the face's (#2928)
// alike. The map stays where it moved once the menu closes.

extension MapsViewController {
    /// The pill's own long press asks first (`MenuSurface.defersMenu`).
    func wireHeardMenuLift(_ pill: MapHeardPillView) {
        pill.surface.defersMenu = { [weak self] in self?.liftsForMenu() ?? false }
    }

    /// Opens the heard face's menu out of the pill: at once, or once the map
    /// has moved under a pill short of room for it.
    func openHeardMenu() {
        guard let pill = mvp.heardPill, !liftsForMenu() else { return }
        pill.openMenu()
    }

    /// Whether the map moves first for the menu: if so, the move starts and
    /// the menu opens once the map rests (`heardMenuLiftRested`). Only from a
    /// pill at rest; it rides its face meanwhile, on the same side of it.
    func liftsForMenu() -> Bool {
        // One move per menu: at rest the placement may set the face a few
        // points off its anchor, and UIKit slides the menu by that much.
        guard CACurrentMediaTime() - mvp.menuLiftedAt > Self.menuLiftOnce else { return false }
        guard mvp.pillMotion.allowsMenu, let pill = mvp.heardPill, let lift = heardMenuLift(), lift != 0,
              let mapbox = canvas as? MapboxCanvas, mvp.pillMotion.liftStarted() else { return false }
        #if DEBUG
        print(String(format: "MAPMVP pill menu lift %.1f pt t=%.3f up=%d", lift, CACurrentMediaTime(),
                     pill.surface.opensUpward ? 1 : 0))
        #endif
        pill.isUserInteractionEnabled = false
        mvp.pillRider.hold(for: MapCalmCamera.panDuration + Self.pillSettle) { [weak self] progress in
            self?.ridePill(progress: progress)
        }
        mvp.menuLift = mapbox.riseForMenu(by: lift)
        return true
    }

    /// How far the map moves for the heard menu now (`MapHeardMenuLift`), in
    /// points — up for a pill under its face, down (negative) for one above
    /// it; nil without the pill's face, its menu, or a window.
    func heardMenuLift() -> CGFloat? {
        guard let pill = mvp.heardPill, let menu = pill.menu, let mapbox = canvas as? MapboxCanvas,
              let id = mvp.pillFaceID, let face = mapbox.faceFrame(of: id), let window = view.window else {
            return nil
        }
        let inWindow = mapbox.mapView.convert(face.frame, to: window)
        let free = mapbox.mapView.convert(mapbox.topThreeViewport, to: window)
        let menuHeight = MapHeardMenuLift.menuHeight(of: menu, size: traitCollection.preferredContentSizeCategory)
        let margin = MapSnappedNavTuning.standard.faceMargin
        guard pill.surface.opensUpward else {
            return MapHeardMenuLift.lift(
                face: inWindow, menuHeight: menuHeight, bottom: window.bounds.maxY - window.safeAreaInsets.bottom,
                freeTop: free.minY, margin: margin, edgeShift: mapbox.heardEdgeLift
            )
        }
        return -MapHeardMenuLift.lower(
            face: inWindow, menuHeight: menuHeight, top: window.safeAreaInsets.top, freeBottom: free.maxY,
            margin: margin
        )
    }

    /// The menu opening right after a move takes no second one.
    static let menuLiftOnce: CFTimeInterval = 1

    /// The map rested (`canvasDidRest`): after the move, the pill is at rest
    /// under its face again and the menu opens out of it; unless a touch
    /// stopped the move (the viewer took the map) or a step took the pill
    /// meanwhile.
    func heardMenuLiftRested() {
        guard let token = mvp.menuLift else { return }
        mvp.menuLift = nil
        let finished = (canvas as? MapboxCanvas)?.calmMoveToken == token
        guard mvp.pillMotion.liftLanded() else { return }
        landAfterLift(opens: finished, tries: MapSnappedNavTuning.standard.landingTries)
    }

    /// ⚠️ THE FACES' PASS AT REST MAY COME A FRAME AFTER IT: the face has no
    /// frame yet at the camera's rest (measured), so the pill waits for it as
    /// a step's landing does (`landingRetry`, `landingTries`), then lands
    /// under it.
    private func landAfterLift(opens: Bool, tries: Int) {
        guard let pill = mvp.heardPill, mvp.pillMotion.allowsMenu else { return }
        let drawn = mvp.pillFaceID.flatMap { (canvas as? MapboxCanvas)?.faceFrame(of: $0) } != nil
        if !drawn, tries > 0 {
            let retry = MapSnappedNavTuning.standard.landingRetry
            DispatchQueue.main.asyncAfter(deadline: .now() + retry) { [weak self] in
                self?.landAfterLift(opens: opens, tries: tries - 1)
            }
            return
        }
        ridePill(progress: 0)
        mvp.menuLiftedAt = CACurrentMediaTime()
        pill.isUserInteractionEnabled = true
        if opens { pill.openMenu() }
    }
}
