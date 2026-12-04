import Foundation

/// The camera the row's selection keeps to return to (#2712 §4, the owner
/// 2026-12-04: "a la deselection … remettre le viewport aux
/// coordonnées/zoom d'origine d'avant la selection").
///
/// - **Restore:** deselecting flies back to the camera from before the
///   selection — centre, zoom, pitch and heading.
/// - **Switch:** going straight from one item to another keeps that first
///   camera.
/// - **A map the viewer moved** (the owner's choice on the question card):
///   once the viewer pans, zooms, tilts or rotates the map themselves during
///   a selection, the camera kept is dropped and deselecting leaves the map
///   where they took it. A switch after that keeps the camera they left.
///
/// A value, beside the follower that flies (`MapSelectionFollower`), the
/// shape of the unlock offer's (`MapCountryOfferState`, #760), so the rules
/// are pinned without a map (`MapSelectionCameraTests`).
struct MapSelectionCamera {
    /// The camera to fly back to; nil when deselecting leaves the map.
    private(set) var kept: MapCamera?
    /// Whether a selection is held.
    private(set) var isHolding = false

    /// A selection is made (or switched). Only the FIRST camera is kept until
    /// the selection ends; `current` is read only when none is.
    mutating func selecting(from current: () -> MapCamera) {
        if !isHolding {
            isHolding = true
            kept = current()
        } else if kept == nil {
            // The viewer moved the map during the selection: a switch keeps
            // the camera they left, for the deselection after it.
            kept = current()
        }
    }

    /// The viewer moved the map themselves (a gesture, never a flight).
    mutating func viewerMoved() {
        guard isHolding else { return }
        kept = nil
    }

    /// The selection ends: the camera to fly back to, or nil to stay.
    mutating func deselecting() -> MapCamera? {
        defer { forget() }
        return isHolding ? kept : nil
    }

    /// The selection never took (a person with no post, refused before any
    /// flight): nothing to return to.
    mutating func forget() {
        isHolding = false
        kept = nil
    }
}
