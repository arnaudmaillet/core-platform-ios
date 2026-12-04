import CoreModels
import UIKit

/// The map, turned onto one person's posts from outside it (#2713): the main
/// search's "View on map", through `AppRoute.personOnMap`. Adopted by the
/// view controller `MapsFeatureBuilding.makeMapViewController()` returns; the
/// shell calls it once the map is the Home tab's top screen again.
///
/// The map does what a tap on that person in its row does: their posts only,
/// the camera on their most active group, and the row shows them selected
/// when they are in it. A person outside the row is followed all the same,
/// with nothing in the row lit; its "everyone" brings the map back.
@MainActor
public protocol MapPersonFocusing: AnyObject {
    func focusOnMap(_ person: ProfileID)
}

/// Whether a person has posts on the map, for a screen outside Maps that
/// offers to show them there (#2713): the search asks before it leaves, so
/// a person with none gets the map row's message where the viewer is.
///
/// The same answer the map's own selection reads (its author locator, wired
/// by the composition root), so the search and the row never disagree about
/// who has posts on the map.
public protocol MapPresenceChecking: Sendable {
    func hasPostsOnMap(_ person: ProfileID) async -> Bool
}

/// The words the map row and the search both say for a person with no post
/// on the map (#2703 §3, #2713).
public enum MapPresenceMessage {
    public static let noPosts = "No posts on the map yet"
}
