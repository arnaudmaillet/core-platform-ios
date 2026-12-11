import CoreGraphics
import Testing
@testable import Feed

/// **A drag that starts at the stream's end turns the page; one that reaches
/// it does not (#2844).** The text page is a page of the feed first: a list
/// that fits pages on any vertical drag, and once the reader has loaded more,
/// iOS's rule for a list inside a pager. Pure (`TextPageDragRule`).
struct TextPageDragRuleTests {
    private let up = CGPoint(x: 0, y: -600)
    private let down = CGPoint(x: 0, y: 600)

    private func turn(
        fits: Bool = false, atTop: Bool = false, atBottom: Bool = false, isMoving: Bool = false,
        velocity: CGPoint, translation: CGPoint = .zero, pagesBack: Bool = true
    ) -> TextPageTurn? {
        TextPageDragRule.turn(
            fits: fits, atTop: atTop, atBottom: atBottom, isMoving: isMoving,
            velocity: velocity, translation: translation, pagesBack: pagesBack
        )
    }

    /// A stream its room holds whole: any vertical drag is the feed's — up to
    /// the next post, down to the previous where the feed has one.
    @Test func aStreamThatFitsTurnsOnAnyVerticalDrag() {
        #expect(turn(fits: true, atTop: true, atBottom: true, velocity: up) == .next)
        #expect(turn(fits: true, atTop: true, atBottom: true, velocity: down) == .previous)
        #expect(turn(fits: true, atTop: true, atBottom: true, velocity: down, pagesBack: false) == nil,
                "the first post went back instead of keeping its close")
    }

    /// ⚠️ ONCE IT SCROLLS, A DRAG THAT STARTS AT AN END TURNS THE PAGE: at the
    /// bottom heading up, the next post; at the top heading down, the previous.
    @Test func aDragStartingAtAnEndTurns() {
        #expect(turn(atBottom: true, velocity: up) == .next)
        #expect(turn(atTop: true, velocity: down) == .previous)
        #expect(turn(atTop: true, velocity: down, pagesBack: false) == nil, "the first post keeps its close")
    }

    /// ⚠️ A DRAG THAT REACHES AN END WHILE READING STAYS ON THE POST: mid-list,
    /// or a fling caught as it reaches the end, the list keeps the drag and
    /// rubber-bands — no post is changed by accident.
    @Test func aDragThatReachesAnEndStaysOnThePost() {
        #expect(turn(velocity: up) == nil, "a drag mid-list turned the page")
        #expect(turn(velocity: down) == nil, "a drag mid-list turned the page")
        #expect(turn(atBottom: true, isMoving: true, velocity: up) == nil, "a fling reaching the end turned the page")
        #expect(turn(atTop: true, isMoving: true, velocity: down) == nil, "a fling reaching the top turned the page")
    }

    /// At an end, the other way is the list's: down from the bottom scrolls
    /// back up the list, up from the top scrolls down it.
    @Test func theOtherWayFromAnEndIsTheLists() {
        #expect(turn(atBottom: true, velocity: down) == nil)
        #expect(turn(atTop: true, velocity: up) == nil)
    }

    /// A sideways drag is the tabs', and a still one is nobody's; the
    /// translation stands in for a velocity the pan has not measured yet.
    @Test func onlyAVerticalDragTurns() {
        #expect(turn(fits: true, velocity: CGPoint(x: 600, y: -100)) == nil)
        #expect(turn(fits: true, velocity: .zero) == nil)
        #expect(turn(fits: true, velocity: .zero, translation: CGPoint(x: 0, y: -12)) == .next)
    }

    /// The feed is asked whether it pages back only for a drag that would go
    /// back: its router is not consulted on the way forward.
    @Test func theFeedIsAskedOnlyForADragThatGoesBack() {
        var asked = 0
        func pagesBack() -> Bool {
            asked += 1
            return true
        }
        _ = TextPageDragRule.turn(
            fits: true, atTop: true, atBottom: true, isMoving: false, velocity: up, translation: .zero,
            pagesBack: pagesBack()
        )
        #expect(asked == 0)
        _ = TextPageDragRule.turn(
            fits: false, atTop: false, atBottom: false, isMoving: false, velocity: down, translation: .zero,
            pagesBack: pagesBack()
        )
        #expect(asked == 0, "a drag mid-list asked the feed")
        _ = TextPageDragRule.turn(
            fits: true, atTop: true, atBottom: true, isMoving: false, velocity: down, translation: .zero,
            pagesBack: pagesBack()
        )
        #expect(asked == 1)
    }
}
