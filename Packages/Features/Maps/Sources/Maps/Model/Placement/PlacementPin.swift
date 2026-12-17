import CoreGraphics
import Foundation

/// The heard face stays where it stood (#2982, the owner 2026-12-16: faces
/// moving under the finger made chaining targets impossible). A step onto a
/// face drawn now pins it — its offset from its anchor's projection, at the
/// zoom it was taken — and the lens grows it there to its full heard size,
/// the others re-arranged round it (`PlacementLens`): it does not move, they
/// do. The camera's step move carries the whole map. A satellite is pinned
/// at its true point (where the pass laid it), not its seat in the crown: it
/// glides there at the commit, so steps never drift from the map
/// (`MapFacesScene.pinFocus`).
///
/// It holds as long as the face is the focus — the first of the three — at
/// the same zoom: the passes and the held layout's relens alike read it
/// (`PlacementSnapshot.pin`).
struct PlacementPin: Sendable, Equatable {
    let id: String
    /// Where it stands from its anchor's projection, in screen points.
    let offset: CGVector
    /// The zoom it was taken at: past `PlacementFreeze.zoomTolerance`, its
    /// offset no longer stands where it stood on the map.
    let zoom: Double

    /// Whether it holds for the focus `focus` at `zoom`.
    func holds(focus: String?, zoom now: Double) -> Bool {
        focus == id && abs(now - zoom) <= PlacementFreeze.zoomTolerance
    }
}
