import CoreGraphics

/// A short, brisk swipe goes to the first post in its direction (#3235, the
/// owner 2026-12-31): one whose free glide would stop IN this ring round the
/// focus spot. Before it (a finger that held the map and let go still) and
/// past it (a big swipe), the glide is #3213's (`MapGlideSnap`), as it is with
/// no post that way.
///
/// ⚠️ MEASURED FROM THE LIFT: what the glide still has to run, never the way
/// the finger went. A long drag let go still stops before the ring, and one
/// ending on a flick is a flick. Lengths are points on the screen. Pure.
enum MapGlideRing {
    /// Where the free glide must stop, from the focus spot: the middle of the
    /// three sizes the owner tried (up to 120, 180 and 260 pt).
    static let reach: ClosedRange<CGFloat> = 40...180
    /// How far off the swipe a post may stand, in degrees.
    static let turn = 35.0
    /// A post this near the focus spot is the one the viewer is on: the next
    /// swipe goes past it.
    static let onIt: CGFloat = 28
    /// What a point aside counts, for a point ahead: between two posts about as
    /// far, the straighter one.
    static let aside: CGFloat = 1.5

    /// The first post toward `heading`, for a glide that would freely slide by
    /// `free`, among those drawn in `visible`, the free map as seen from the
    /// focus spot. Nil: the ring decides nothing.
    static func pick(
        free: CGVector, heading: CGVector, visible: CGRect, among faces: [MapGlideSnap.Face]
    ) -> MapGlideSnap.Face? {
        guard reach.contains(hypot(free.dx, free.dy)) else { return nil }
        var first: (face: MapGlideSnap.Face, cost: CGFloat)?
        for face in faces {
            let way = hypot(face.travel.dx, face.travel.dy)
            // Where its face stands now: the map slides the other way.
            let centre = CGPoint(x: face.offset.dx - face.travel.dx, y: face.offset.dy - face.travel.dy)
            guard way > onIt, visible.contains(centre),
                  let off = MapGlideSnap.turn(from: heading, to: face.travel), off <= turn else { continue }
            let angle = CGFloat(off) * .pi / 180
            let cost: CGFloat = way * (cos(angle) + aside * sin(angle))
            if first.map({ cost < $0.cost }) ?? true { first = (face, cost) }
        }
        return first?.face
    }
}
