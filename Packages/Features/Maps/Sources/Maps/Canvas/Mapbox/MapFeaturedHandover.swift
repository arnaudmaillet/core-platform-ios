#if DEBUG
/// What the handover asks of the engine (`MapboxCanvas`), one step at a time.
@MainActor
protocol MapFeaturedHandoverSteps: AnyObject {
    /// Puts the featured view on `id`'s marker, its unfold held.
    func placeView(_ id: String)
    /// Whether that view is drawn on screen yet.
    func isViewOnScreen(_ id: String) -> Bool
    /// Hides (`true`) or shows the layer marker by feature state; `applied`
    /// once the map has taken the state.
    func setMarkerFeatured(_ featured: Bool, _ id: String, applied: @escaping @MainActor () -> Void)
    /// Lets the view's unfold run.
    func releaseView(_ id: String)
    /// Takes the view away.
    func removeView(_ id: String)
    /// Runs `body` once the map has drawn its next frame.
    func afterNextFrame(_ body: @escaping @MainActor () -> Void)
    /// Runs `body` once the view's fold animation is over.
    func afterFold(_ id: String, _ body: @escaping @MainActor () -> Void)
}

/// The featured post's handover between the layer marker and its view
/// (#2612), in the order the spike measured on the owner's phone (#2609: one
/// rendered frame per step, no double and no gap, filmed at 0.1×).
///
/// - **Unfold:** the view goes on top of the marker first (an identical
///   twin, its unfold held), then the marker is hidden by feature state, and
///   only once a frame has drawn it hidden does the view unfold.
/// - **Fold:** the view folds back to the marker's look, the marker comes
///   back, and the view leaves on the frame after the marker is drawn.
///
/// ⚠️ A LAYER CHANGE IS NOT IN THE VIEW'S TRANSACTION. Feature state shows on
/// Mapbox's next Metal frame, not with the UIKit change beside it: hidden in
/// the same turn the view appears, a frame could show neither; removed with
/// the marker's return, a frame could show both. Each step waits for the map.
///
/// Featuring a post again while its view folds keeps the view and hides the
/// marker again; a step a later call superseded does nothing.
///
/// The symbol layer's only (`-map-packed-markers` off): the packed faces
/// hand over by instance flag (`MapFacesHandover`, #2629). It goes with the
/// symbol layer once the faces are the map.
@MainActor
final class MapFeaturedHandover {
    enum Phase: Equatable {
        /// The view is placed, waiting to be drawn.
        case placing
        /// The marker is being hidden under the view.
        case hiding
        /// The view stands in for the marker, unfolded.
        case shown
        /// The view folds back.
        case folding
        /// The marker is coming back; the view leaves next.
        case returning
    }

    private unowned let steps: any MapFeaturedHandoverSteps
    /// Each view's phase, by marker.
    private(set) var phases: [String: Phase] = [:]
    /// Each marker's current call, so a superseded step does nothing: one
    /// counter for all, never reused, so a finished marker's entry can go.
    private var generations: [String: Int] = [:]
    private var lastGeneration = 0
    /// How many frames a placed view may take to show before the marker is
    /// hidden anyway (a map off-window draws none).
    static let placementFrames = 4

    init(steps: any MapFeaturedHandoverSteps) {
        self.steps = steps
    }

    /// Whether `id` has a view, featured or folding.
    func hasView(_ id: String) -> Bool { phases[id] != nil }

    /// `id`'s marker is featured: its view goes on top, then the marker hides,
    /// then the view unfolds.
    func unfold(_ id: String) {
        let generation = bump(id)
        if let phase = phases[id] {
            // Its view is still there (folding, or back to the marker): kept.
            guard phase == .folding || phase == .returning else { return }
            phases[id] = .hiding
            hideMarker(id, generation: generation)
            return
        }
        phases[id] = .placing
        steps.placeView(id)
        waitForView(id, generation: generation, frames: 0)
    }

    /// `id`'s marker is no longer featured: the view folds, the marker comes
    /// back, then the view leaves.
    func fold(_ id: String) {
        guard phases[id] != nil else { return }
        let generation = bump(id)
        phases[id] = .folding
        // Held still if the marker was never hidden: the fold runs regardless.
        steps.releaseView(id)
        steps.afterFold(id) { [weak self] in
            guard let self, self.isCurrent(id, generation) else { return }
            self.phases[id] = .returning
            self.steps.setMarkerFeatured(false, id) { [weak self] in
                guard let self, self.isCurrent(id, generation) else { return }
                self.steps.afterNextFrame { [weak self] in
                    guard let self, self.isCurrent(id, generation) else { return }
                    self.phases[id] = nil
                    self.generations[id] = nil
                    self.steps.removeView(id)
                }
            }
        }
    }

    /// `id`'s marker left the map: its view goes at once, no handover.
    func drop(_ id: String) {
        guard phases[id] != nil else { return }
        phases[id] = nil
        generations[id] = nil
        steps.removeView(id)
    }

    private func waitForView(_ id: String, generation: Int, frames: Int) {
        steps.afterNextFrame { [weak self] in
            guard let self, self.isCurrent(id, generation) else { return }
            if !self.steps.isViewOnScreen(id), frames + 1 < Self.placementFrames {
                return self.waitForView(id, generation: generation, frames: frames + 1)
            }
            self.phases[id] = .hiding
            self.hideMarker(id, generation: generation)
        }
    }

    private func hideMarker(_ id: String, generation: Int) {
        steps.setMarkerFeatured(true, id) { [weak self] in
            guard let self, self.isCurrent(id, generation) else { return }
            // The frame after the state is taken is the first drawn without it.
            self.steps.afterNextFrame { [weak self] in
                guard let self, self.isCurrent(id, generation) else { return }
                self.phases[id] = .shown
                self.steps.releaseView(id)
            }
        }
    }

    private func bump(_ id: String) -> Int {
        lastGeneration += 1
        generations[id] = lastGeneration
        return lastGeneration
    }

    private func isCurrent(_ id: String, _ generation: Int) -> Bool {
        generations[id] == generation
    }
}
#endif
