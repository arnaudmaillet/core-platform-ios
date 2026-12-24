import Foundation

/// The author's hand on an exact place still held back (#3104): when it
/// shows, now, or never. The server's to keep
/// (core-platform-backend#1014); the mock answers until then, and a build on
/// the real server has none.
@MainActor
public protocol PostPlaceReleasing: AnyObject {
    /// When the post moves to its exact place; nil when nothing is held back.
    func exactPlaceDate(of post: PostID) -> Date?
    /// Shows the exact place now.
    func showExactPlace(of post: PostID)
    /// Leaves the post around its neighbourhood for good.
    func keepAroundNeighbourhood(_ post: PostID)
}
