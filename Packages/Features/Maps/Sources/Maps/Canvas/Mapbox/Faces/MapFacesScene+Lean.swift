import QuartzCore

// A swipe toward an empty way on the faces (#2989, `MapEmptyWayLean`): the
// heard face leans toward the finger — a visual offset over its springs,
// its halo following its outline — and springs back at the lift. Nothing
// else moves; under Reduce Motion nothing leans (the navigator's haptic
// alone says "nothing that way").

extension MapFacesScene {
    /// The finger points at an empty way: the heard face leans toward
    /// `direction`, by the slide (`slide`, the finger's distance), or, a
    /// flick that never slid (nil), out and straight back.
    func lean(toward direction: CGVector, slide: CGFloat?) {
        guard let heard = haloID ?? topIDs.first else { return }
        let now = CACurrentMediaTime()
        emptyWayLean.reducesMotion = model.reduceMotion
        if let slide {
            let offset = MapEmptyWayLean.offset(toward: direction, slide: Double(slide))
            emptyWayLean.follow(offset, of: heard, at: now)
        } else {
            emptyWayLean.kick(toward: direction, of: heard, at: now)
        }
        setNeedsFrame()
    }

    /// The finger lifted, or turned toward a face: the lean springs back.
    func endLean() {
        guard emptyWayLean.id != nil else { return }
        emptyWayLean.release(at: CACurrentMediaTime())
        setNeedsFrame()
    }

    /// One frame: the leaning face drawn where the lean puts it; over, its
    /// own place again.
    func stepLean(at now: CFTimeInterval) {
        guard let id = emptyWayLean.id else { return }
        guard !emptyWayLean.isDone(at: now) else {
            model.setVisualOffset(.zero, of: id)
            emptyWayLean = MapEmptyWayLean()
            return
        }
        model.setVisualOffset(emptyWayLean.offset(at: now), of: id)
    }
}
