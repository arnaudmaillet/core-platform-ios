import Foundation

/// The heard face's satellites as the placement reads them (#2982, the owner
/// 2026-12-16: a magnifier round the heard face): the faces a step reaches
/// from it, at most one per direction over eight (`MapSatellites`), frozen
/// when the face became heard and held till the next focus.
///
/// While they are the heard face's, every pass and the held layout's relens
/// lay them through the lens (`PlacementLens`), in priority:
///
/// 1. **The heard face**, pinned where it stood (`PlacementPin`), pushes
///    everything.
/// 2. **Its satellites** grow to `PlacementConfig.satelliteDiameter` where
///    they stand, as far as they can, and push the others.
/// 3. **Every other face** is pushed aside; out of room, it drops to a dot —
///    never gone.
///
/// The ids only: never worked out again from the layout they change (they
/// grow, push, and would change who is one).
struct PlacementSatellites: Sendable, Equatable {
    /// The heard face they are round.
    let heard: String
    let ids: Set<String>
}
