import CoreModels
import PostSurfaces
import UIKit

/// What the pager's ceiling asks of its screen (#2514): the pages, their
/// models, and the settled page.
@MainActor
protocol SnapPageReadinessHost: AnyObject {
    var orderedIDs: [PostID] { get }
    var modelsByID: [PostID: FeedItemDisplayModel] { get }
    var settledPageIndex: Int { get }
}

/// How far the full-screen pager may go (#2514): the ceiling the pager, the
/// page drive and the paging footer clamp to.
///
/// ⚠️ A PAGE WHOSE POST HAS ARRIVED IS REACHABLE, WHATEVER ITS PANEL (#2855,
/// the owner 2026-12-11: a swipe never waits on layout). A text page used to
/// read as the feed's end until its panel was built, and that gate stranded
/// the viewer twice — a page mounted as a preview, and a surface with no
/// panel factory, each read as "not ready", the scroll simply stopping with
/// nothing in the trace — before it became "build it now, here", which put
/// a whole panel's layout inside the release of the swipe. A page not built
/// in time shows its stand-in (`RestingCommentsPlaceholderView`), and its
/// panel replaces it on the next quiet turn (`SnapRestingPanelStaging`).
///
/// What stays held is what a viewer can understand: a post that has not
/// arrived. That is the end of the list, and the loader says so.
///
/// ⚠️ IT BUILDS NOTHING: the drive asks it on every frame of a drag.
@MainActor
final class SnapPageReadiness {
    private unowned let host: any SnapPageReadinessHost

    init(host: any SnapPageReadinessHost) {
        self.host = host
    }

    /// The furthest page the viewer may reach now: the run of arrived posts
    /// from the settled page on. Never behind the page they are on: a corpus
    /// that changes under a settled viewer must not push them backwards.
    func reachableCeiling() -> Int {
        let last = max(0, host.orderedIDs.count - 1)
        var ceiling = min(host.settledPageIndex, last)
        while ceiling < last, host.modelsByID[host.orderedIDs[ceiling + 1]] != nil { ceiling += 1 }
        return ceiling
    }
}
