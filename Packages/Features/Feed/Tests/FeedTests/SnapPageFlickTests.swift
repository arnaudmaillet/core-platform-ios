import CoreGraphics
import Testing
@testable import Feed

/// A flick on the native pager always moves one page (#2855, the owner's
/// device check: a swipe whose touches all landed in one late turn was a pan
/// with a speed and no travel, and UIKit's paging kept the page).
struct SnapPageFlickTests {
    let page = CGFloat(874)

    @Test func aFlickThatUIKitKeptMovesOnePageInItsDirection() {
        #expect(SnapPageFlick.target(proposed: 0, velocity: 4.54, settled: 0, page: page) == page)
        #expect(SnapPageFlick.target(proposed: page, velocity: -3, settled: 1, page: page) == 0)
        #expect(SnapPageFlick.target(proposed: page, velocity: 2, settled: 1, page: page) == 2 * page)
    }

    @Test func whatUIKitAlreadyPagedOrASlowReleaseIsLeftAlone() {
        #expect(SnapPageFlick.target(proposed: 2 * page, velocity: 3, settled: 1, page: page) == 2 * page)
        #expect(SnapPageFlick.target(proposed: page, velocity: 0.2, settled: 1, page: page) == page, "a slow release paged")
        #expect(SnapPageFlick.target(proposed: 0, velocity: -3, settled: 0, page: page) == 0, "the first post paged back")
    }

    /// The origin is the page a seized spring was going to: a swipe during a
    /// text page's drive moves on from there, never re-chooses it.
    @Test func aSwipeMidSpringMovesOnFromThePageTheSpringWentTo() {
        #expect(SnapPageFlick.target(proposed: 3 * page, velocity: 3.7, settled: 3, page: page) == 4 * page)
    }
}
