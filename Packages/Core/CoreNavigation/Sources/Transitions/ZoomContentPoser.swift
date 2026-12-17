import UIKit

/// The flight's hand on its content (#2984): it holds the relation the
/// content declared at staging (`ZoomContentRelation`, read ONCE, in
/// `ZoomFlight.build`) and poses the content from every pose of the flight.
///
/// - Every relation gets the content blend (`setZoomContentBlend`), in the
///   order and with the values the poses always gave it. A picture's flight
///   (`.differentKind`) gets nothing else, so media flies exactly as it did.
/// - A same or different layout also gets its parts' pose
///   (`applyZoomContentPose`). Outside an animation, directly. Inside one —
///   the present, the tap-back, a released grab — as keyframes sampled along
///   `ZoomContentPose.path(to:)`: a plain alpha change would ride the
///   flight's curve from one end to the other, which for two runs of words is
///   the cross-fade the law forbids. Keyframes stay inside the enclosing
///   animation, so a flight that is scrubbed or reversed carries them with it
///   (the arrival's rise in `PostGridFlightCard` does the same).
/// - A content that places itself (`placesItself`) gets the parts' pose too,
///   whatever its relation: a close whose ends differ (#2987).
///
/// ⚠️ A CONTENT NEVER FADES A VIEW IT RESIZES IN THE SAME POSE (#2987): the
/// keyframes come after `setZoomContentBlend` in one animation block, and a
/// view given both lost its frame's animation — it jumped to the landing's
/// size at take-off. Fade through a view of a fixed size
/// (`ZoomMixedEndsCard`), as the words' cut covers are.
@MainActor
final class ZoomContentPoser {
    let relation: ZoomContentRelation
    /// Whether the content places itself (`ZoomFlightContent
    /// .zoomContentPlacesItself`, #2987): its parts are posed, and the flight
    /// never writes its frame. As its relation says unless it said otherwise.
    let placesItself: Bool
    /// The last pose given, as the model holds it: where the next animated
    /// pose starts from.
    private(set) var lastPose: ZoomContentPose?

    init(relation: ZoomContentRelation, placesItself: Bool? = nil) {
        self.relation = relation
        self.placesItself = placesItself ?? !relation.flightPlacesContent
    }

    /// Poses `content` at `tileShare` (1 the tile end, 0 the page end) in a
    /// window of `windowSize`.
    func pose(_ content: any ZoomFlightContent, tileShare: CGFloat, windowSize: CGSize) {
        content.setZoomContentBlend(tileShare)
        guard placesItself else { return }
        let target = ZoomContentPose(relation: relation, tileShare: tileShare, windowSize: windowSize)
        let start = lastPose
        lastPose = target
        guard let start, start != target, UIView.inheritedAnimationDuration > 0 else {
            content.applyZoomContentPose(target)
            return
        }
        let path = start.path(to: target)
        let share = 1 / Double(path.count)
        UIView.animateKeyframes(withDuration: 0, delay: 0, options: [.calculationModeLinear]) {
            for (index, pose) in path.enumerated() {
                UIView.addKeyframe(withRelativeStartTime: Double(index) * share, relativeDuration: share) {
                    content.applyZoomContentPose(pose)
                }
            }
        }
    }
}
