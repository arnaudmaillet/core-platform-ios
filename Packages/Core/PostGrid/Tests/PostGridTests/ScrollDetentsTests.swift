import CoreGraphics
import Testing
@testable import PostGrid

/// Where a release rests under a floating header (#3214): the detent nearest
/// to where it was heading, whatever it crosses on its way, both ways.
struct ScrollDetentsTests {
    /// A profile's: the top, the avatar under the bar, the first posts.
    private let profile: [CGFloat] = [0, 125, 410]

    @Test(arguments: [
        (0, 0), (40, 0), (62, 0),
        (63, 125), (125, 125), (200, 125), (267, 125),
        (268, 410), (326, 410), (410, 410), (510, 410),
    ] as [(CGFloat, CGFloat)])
    func aReleaseRestsOnTheNearestDetent(heading: CGFloat, rests: CGFloat) {
        #expect(ScrollDetents.snapped(target: heading, detents: profile) == rests)
    }

    /// Well past the first posts, or above the top: the list's own.
    @Test func pastTheDetentsTheReleaseIsTheLists() {
        #expect(ScrollDetents.snapped(target: 511, detents: profile) == nil)
        #expect(ScrollDetents.snapped(target: 4_000, detents: profile) == nil)
        #expect(ScrollDetents.snapped(target: -30, detents: profile) == nil)
        #expect(ScrollDetents.snapped(target: 30, detents: []) == nil)
    }
}
