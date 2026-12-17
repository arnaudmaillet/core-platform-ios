import CoreModels
import MediaCore
import PostGrid
import UIKit

/// The close steps a row's origins share with the shared flight
/// (`presentSnapFeedHero`). A shelf's CARD is `PostShelfOrigins`'. Written for
/// For You's two rows, whose friend's FACE was described here too (until
/// #2453).
///
/// Built here rather than inline in a host so the one decision the rows kept
/// getting wrong — what a close has to work with — is something a test can
/// hold without a navigation stack.
///
/// ## Every card flies through the hero
///
/// A picture flies, and a text card flies its own twin (#2988); a reader
/// paged onto the other kind closes through the same hero (#2987). There is
/// no second way back to describe.
///
/// ## ⚠️ A close stages the page before it measures the row
///
/// The rows are the LIST's leading header, so they move with it — and the pop
/// animates the safe area this list adds to its inset, so an unpinned list
/// drifts under a close that has already measured where it lands. Every other
/// close on this screen pins the inset first (`beginHeroFreeze`); the rows did
/// not, and their cards landed beside the item they left from. The flight's
/// staging pins it, brings the item back into its row's view, and hands the
/// inset back when the close is over.
@MainActor
enum RowOrigins {
    /// What every close from a row does before it reads a rect: pin the list's
    /// inset, then bring the item back into its row's view. `then` runs once
    /// both are done — the moment the close is about to measure.
    static func stageClose(
        page: PostGridPageView?, then staged: () -> Void, bringIntoView: () -> Void
    ) {
        page?.beginHeroFreeze()
        bringIntoView()
        staged()
    }
}
