import CoreModels

/// The map's screen, brought to one post (#3108): the "View" of a
/// post its author has just published, through `AppRoute.postOnMap`. Adopted
/// by the view controller `MapsFeatureBuilding.makeMapViewController()`
/// returns; the shell calls it once the map is the Home tab's top screen
/// again, as it does `MapPersonFocusing`.
@MainActor
public protocol MapPostShowing: AnyObject {
    /// Makes `post`'s face the one being looked at: on the reticle, heard, in
    /// its preview. The camera goes to `point`, at the scale the post is shown
    /// at, unless the face is in view from there or nearer; a finger on the map
    /// calls it off. `unshown` when the map never showed the face.
    func showPost(_ post: PostID, at point: PostPlacePoint, unshown: @escaping @MainActor () -> Void)
}
