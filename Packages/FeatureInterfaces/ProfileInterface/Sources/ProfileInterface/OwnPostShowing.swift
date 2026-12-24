import CoreModels

/// The viewer's own profile, opening one of their posts from its tile (#3108):
/// the "View" of a post that is on no map, through `AppRoute.ownPost`. Adopted
/// by the screen `ProfileFeatureBuilding.makeCurrentUserProfileViewController`
/// returns; the shell calls it once the profile is the tab's top screen again.
@MainActor
public protocol OwnPostShowing: AnyObject {
    /// Opens `post` as a tap on its tile does. `unshown` when the profile never
    /// held the tile; nothing was opened then.
    func showOwnPost(_ post: PostID, unshown: @escaping @MainActor () -> Void)
}
