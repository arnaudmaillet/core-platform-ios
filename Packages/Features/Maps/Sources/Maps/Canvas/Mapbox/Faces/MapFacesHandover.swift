#if DEBUG
import CoreGraphics

/// What the faces' handover asks of the canvas (`MapboxCanvas+FacesFeatured`),
/// one step at a time.
@MainActor
protocol MapFacesHandoverSteps: AnyObject {
    /// Puts the featured view over `id`'s face, at the face's frame and in
    /// its shape — a twin — its unfold held.
    func placeTwin(_ id: String)
    /// Whether that view is drawn on screen yet.
    func isTwinOnScreen(_ id: String) -> Bool
    /// Hides or shows `id`'s face by its instance flag: the next frame the
    /// faces' layer draws shows it.
    func setFaceHidden(_ hidden: Bool, _ id: String)
    /// The view is about to fold: its rest becomes the face's frame as the
    /// face will stand when it comes back.
    func prepareFold(_ id: String)
    /// Lets the view's unfold run.
    func releaseView(_ id: String)
    /// Takes the view away.
    func dismissView(_ id: String)
    /// Runs `body` once the map has drawn its next frame.
    func afterNextFrame(_ body: @escaping @MainActor () -> Void)
    /// Runs `body` once the view's fold animation is over.
    func afterFold(_ id: String, _ body: @escaping @MainActor () -> Void)
    /// The featured view's room changed hands (`roomID`): the placement makes
    /// room, or gives it back.
    func roomChanged()
}

/// The featured post's handover with its Metal face (#2629, epic #2607 step
/// 10), in the order #2626 filmed on the owner's phone: one face in every
/// frame, panning or not.
///
/// - **Unfold:** the view goes over the face, at the face's frame and in its
///   shape, held (frame 1: the twin over the face). Once it is drawn, the
///   face is hidden by its instance flag (frame 2: the twin alone); once a
///   frame has drawn that, the view grows.
/// - **Fold:** the view shrinks back to the face's frame; the face comes back
///   (a frame with the twin over it); the view leaves on the next frame.
///
/// The flag is in our own layer's model, drawn in Mapbox's frame like the
/// view annotation (`.sync`): each step needs the frame before it drawn, no
/// round trip through the style. `MapFeaturedHandover` is the symbol layer's
/// (flag off), by feature state.
///
/// **The room** (`roomID`): the view that stands grown — unfolded, or folding
/// — makes room among the faces (`PlacementPass`). It is taken once the face
/// is hidden, so the face never moves under its twin, and given back once
/// the face is back at the frame the view folded to; the newest view wins.
@MainActor
final class MapFacesHandover {
    enum Phase: Equatable {
        /// The twin is placed, waiting to be drawn.
        case placing
        /// The face is hidden; the view unfolds once a frame drew that.
        case hiding
        /// The view stands for the face, unfolded.
        case shown
        /// The view folds back to the face's frame.
        case folding
        /// The face is back; the view leaves on the next frame.
        case returning
    }

    private unowned let steps: any MapFacesHandoverSteps
    private(set) var phases: [String: Phase] = [:]
    /// Each face's current call, so a superseded step does nothing.
    private var generations: [String: Int] = [:]
    private var lastGeneration = 0
    /// The order the views were shown in, newest last: the room's owner.
    private var shownOrder: [String] = []
    /// How many frames a placed twin may take to show before the face is
    /// hidden anyway (a map off-window draws none).
    static let placementFrames = 4

    init(steps: any MapFacesHandoverSteps) {
        self.steps = steps
    }

    func hasView(_ id: String) -> Bool { phases[id] != nil }

    /// The face whose view makes room: the newest one unfolded, else the
    /// newest one folding.
    var roomID: String? {
        shownOrder.last { phases[$0] == .shown } ?? shownOrder.last { phases[$0] == .folding }
    }

    /// `id`'s face is featured: its twin goes over it, the face hides, the
    /// view unfolds.
    func unfold(_ id: String) {
        let generation = bump(id)
        if let phase = phases[id] {
            // Its view is still there, folding or leaving: kept, unfolded again.
            guard phase == .folding || phase == .returning else { return }
            steps.setFaceHidden(true, id)
            phases[id] = .hiding
            afterHidden(id, generation: generation)
            return
        }
        phases[id] = .placing
        steps.placeTwin(id)
        waitForTwin(id, generation: generation, frames: 0)
    }

    /// `id`'s face is no longer featured: the view folds to the face's frame,
    /// the face comes back, the view leaves.
    func fold(_ id: String) {
        guard phases[id] != nil else { return }
        let generation = bump(id)
        phases[id] = .folding
        steps.prepareFold(id)
        // Held still if the face was never hidden: the fold runs regardless.
        steps.releaseView(id)
        steps.roomChanged()
        steps.afterFold(id) { [weak self] in
            guard let self, self.isCurrent(id, generation) else { return }
            self.phases[id] = .returning
            self.steps.setFaceHidden(false, id)
            self.steps.roomChanged()
            self.steps.afterNextFrame { [weak self] in
                guard let self, self.isCurrent(id, generation) else { return }
                self.forget(id)
                self.steps.dismissView(id)
            }
        }
    }

    /// `id`'s face left the map: its view goes at once, no handover.
    func drop(_ id: String) {
        guard phases[id] != nil else { return }
        let hadRoom = roomID == id
        forget(id)
        steps.dismissView(id)
        if hadRoom { steps.roomChanged() }
    }

    private func waitForTwin(_ id: String, generation: Int, frames: Int) {
        steps.afterNextFrame { [weak self] in
            guard let self, self.isCurrent(id, generation) else { return }
            if !self.steps.isTwinOnScreen(id), frames + 1 < Self.placementFrames {
                return self.waitForTwin(id, generation: generation, frames: frames + 1)
            }
            self.steps.setFaceHidden(true, id)
            self.phases[id] = .hiding
            self.afterHidden(id, generation: generation)
        }
    }

    /// The frame after the flag is set is the first drawn without the face:
    /// the view unfolds, and takes its room.
    private func afterHidden(_ id: String, generation: Int) {
        steps.afterNextFrame { [weak self] in
            guard let self, self.isCurrent(id, generation) else { return }
            self.phases[id] = .shown
            self.shownOrder.removeAll { $0 == id }
            self.shownOrder.append(id)
            self.steps.releaseView(id)
            self.steps.roomChanged()
        }
    }

    private func forget(_ id: String) {
        phases[id] = nil
        generations[id] = nil
        shownOrder.removeAll { $0 == id }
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
