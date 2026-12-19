import UIKit

// The heard focus on the Mapbox map (#2996, #3037): the canvas as the
// navigator's host — the faces the focus may land on, the focus spot, the
// comfort zone, and the focus put first among the three. The gestures that
// free the map and bring the halo back are `MapboxCanvas+FreeNav`'s.

extension MapboxCanvas: MapFocusHost {
    /// Whether the map is free now (the halo out, the sound off).
    var focusIsFree: Bool { focusNav.mode.isFree }

    func focusCandidates() -> [MapFocusPick.Candidate] {
        // Only a face drawn on the screen, never a post that pops up there
        // (#2822, the owner 2026-12-11): the flower shows what a face hides.
        faces.drawnFaces().filter { store.entry($0.id).map { $0.marker is MapAnnotation } ?? false }
    }

    /// Where the pick measures from: the free map's centre — where the
    /// heard face drifts to and the reticle stands.
    var focusSpot: CGPoint {
        let free = topThreeViewport
        return CGPoint(x: free.midX, y: free.midY)
    }

    var defaultFocus: String? { faces.topIDs.first }

    /// The comfort zone (#2923): the free map less `comfortInset` a side.
    var focusComfortZone: CGRect? {
        let free = topThreeViewport
        let inset = focusNav.tuning.comfortInset
        return free.insetBy(dx: free.width * inset, dy: free.height * inset)
    }

    /// The halo out while free; the focus first among the three, at once;
    /// the heard face then.
    func focusChanged() {
        #if DEBUG
        if Self.logsTopThree {
            print("MAPFACES focus \(focusIsFree ? "free" : "heard") focus=\(focusNav.focusedID ?? "-")")
        }
        #endif
        faces.setHaloSuppressed(focusIsFree)
        // The map freed, or a post heard again: the three may change.
        topThreeLatch.inputChanged()
        #if DEBUG
        debugOverlay?.latchReset("the map freed, or a post heard again")
        #endif
        if !focusIsFree {
            let navigator = focusNav
            let drawn = Set(focusCandidates().map(\.id))
            let focus = shownFocus(drawn: drawn)
            if let focus, focus != navigator.focusID { navigator.follow(focus) }
            if faces.setTopThree(MapFocusOrder.three(focus: focus, ranked: faces.topIDs)) {
                accessibility.setNeedsRebuild()
            }
        }
        refreshHeardCover()
        onTopThreeChange?()
    }

    /// The face the focus shows on: the focused face if `drawn`; else the
    /// face a placement gave it to (#2794: the face hiding it stands for
    /// it); else none.
    func shownFocus(drawn: Set<String>) -> String? {
        guard let id = focusNav.focusID else { return nil }
        return MapFocusShown.shown(
            id, drawn: drawn,
            hider: faces.lastLayout?.groups.first { $0.value.contains(id) }?.key, first: faces.topIDs.first
        )
    }
}
