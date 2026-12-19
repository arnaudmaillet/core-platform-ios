import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import Maps

// A stable, fair top three (#2939): likes faded by age, one post per author,
// a seat for a fresh or a friend's post, and no change while a finger is
// down.

private let day: TimeInterval = 24 * 3600

/// A pick candidate at (`x`, `y`): `likes`, posted `age` ago by `author`.
private func post(
    _ id: String, _ x: CGFloat, _ y: CGFloat, likes: Double, author: String? = nil, age: TimeInterval? = nil,
    friend: Bool = false, tier: PlacementTier = .large
) -> PlacementTopThree.Candidate {
    var candidate = PlacementTopThree.Candidate(
        id: id, priority: PlacementPriority(rank: .rest, score: likes), centre: CGPoint(x: x, y: y)
    )
    candidate.facts = PlacementTopThree.Facts(author: author, age: age, isFriend: friend)
    candidate.tier = tier
    return candidate
}

struct PlacementTopThreeFairTests {
    let viewport = CGRect(x: 0, y: 0, width: 400, height: 800)

    private func pick(_ candidates: [PlacementTopThree.Candidate], current: [String] = []) -> [String] {
        PlacementTopThree.pick(candidates, viewport: viewport, current: current, weighting: .flat)
    }

    // MARK: - The fade

    @Test func likesHalveEveryTwoDays() {
        #expect(PlacementTopThree.fade(age: 0) == 1)
        #expect(PlacementTopThree.fade(age: nil) == 1)
        #expect(abs(PlacementTopThree.fade(age: 2 * day) - 0.5) < 1e-12)
        #expect(abs(PlacementTopThree.fade(age: 4 * day) - 0.25) < 1e-12)
        #expect(abs(PlacementTopThree.fade(age: day) - 0.5.squareRoot()) < 1e-12)
        // A date ahead of the clock counts in full, never more.
        #expect(PlacementTopThree.fade(age: -day) == 1)
    }

    /// Last week's hit with two and a half times the likes loses to today's
    /// post past the fade; a day old, it still wins.
    @Test func anOlderPostWithMoreLikesLosesToARecentOnePastTheFade() {
        let today = post("today", 100, 100, likes: 40, author: "a", age: 3600)
        let old = post("old", 300, 600, likes: 100, author: "b", age: 3 * day)
        #expect(pick([today, old]).first == "today")
        let yesterday = post("yesterday", 300, 600, likes: 100, author: "b", age: day)
        #expect(pick([today, yesterday]).first == "yesterday")
    }

    // MARK: - One post per author

    @Test func neverTwoPostsOfOneAuthorAmongTheThree() {
        let candidates = [
            post("ada-1", 100, 100, likes: 100, author: "ada", age: 3 * day),
            post("ada-2", 300, 300, likes: 90, author: "ada", age: 3 * day),
            post("ada-3", 100, 500, likes: 85, author: "ada", age: 3 * day),
            post("ben", 300, 700, likes: 60, author: "ben", age: 3 * day),
            post("cy", 200, 400, likes: 50, author: "cy", age: 3 * day),
        ]
        #expect(pick(candidates) == ["ada-1", "ben", "cy"])
    }

    /// The sound's lead (`led(by:)`) first: the next of its author's posts
    /// gives way too.
    @Test func theLeadsAuthorTakesNoOtherSeat() {
        let candidates = [
            post("ada-1", 100, 100, likes: 100, author: "ada"), post("ada-2", 300, 300, likes: 90, author: "ada"),
            post("ben", 300, 700, likes: 60, author: "ben"), post("cy", 200, 400, likes: 50, author: "cy"),
        ]
        let led = PlacementTopThree.led(by: "ada-2", ["ada-1", "ben", "cy"], candidates: candidates)
        #expect(led == ["ada-2", "ben", "cy"])
    }

    /// A focus put first (`settled`) keeps its seat whatever its author; the
    /// author's other post leaves, the next admitted takes its place.
    @Test func aFocusFirstDropsItsAuthorsOtherPost() {
        let candidates = [
            post("ada-1", 100, 100, likes: 100, author: "ada", age: 3 * day),
            post("ben", 300, 700, likes: 60, author: "ben", age: 3 * day),
            post("ada-2", 300, 300, likes: 10, author: "ada", age: 3 * day),
            post("cy", 200, 400, likes: 50, author: "cy", age: 3 * day),
        ]
        let settled = PlacementTopThree.settled(
            ["ada-2", "ada-1", "ben"], candidates: candidates, viewport: viewport, current: [], weighting: .flat
        )
        #expect(settled == ["ada-2", "ben", "cy"])
        // A focus the candidates do not hold (drawn thanks to its boost)
        // stays first.
        let boosted = PlacementTopThree.settled(
            ["boosted", "ada-1", "ben"], candidates: candidates, viewport: viewport, current: [], weighting: .flat
        )
        #expect(boosted == ["boosted", "ada-1", "ben"])
    }

    // MARK: - The kept seat

    private var popularOld: [PlacementTopThree.Candidate] {
        [
            post("a", 100, 100, likes: 900, author: "a", age: 5 * day),
            post("b", 300, 300, likes: 800, author: "b", age: 5 * day),
            post("c", 100, 500, likes: 700, author: "c", age: 5 * day),
        ]
    }

    @Test func aFreshPostInViewHoldsTheThirdSeat() {
        let fresh = post("fresh", 300, 700, likes: 2, author: "d", age: 3600)
        #expect(pick(popularOld + [fresh]) == ["a", "b", "fresh"])
    }

    @Test func aFriendsPostInViewHoldsTheThirdSeat() {
        let friend = post("friend", 300, 700, likes: 2, author: "d", age: 9 * day, friend: true)
        #expect(pick(popularOld + [friend]) == ["a", "b", "friend"])
    }

    /// The seat is the third, never the first: with one other post, the
    /// fresh one comes after it; with a fresh one already among the three,
    /// nothing moves; a fresh post that wins by its score leads.
    @Test func theKeptSeatIsNeverTheFirst() {
        let fresh = post("fresh", 300, 700, likes: 2, author: "d", age: 3600)
        #expect(pick([popularOld[0], fresh]) == ["a", "fresh"])
        let freshHit = post("fresh", 300, 700, likes: 850, author: "d", age: 3600)
        #expect(pick(popularOld + [freshHit]) == ["fresh", "a", "b"])
    }

    @Test func aSmallFaceDoesNotTakeTheSeat() {
        let crowded = post("crowded", 300, 700, likes: 2, author: "d", age: 3600, tier: .small)
        #expect(pick(popularOld + [crowded]) == ["a", "b", "c"])
        let medium = post("medium", 300, 700, likes: 2, author: "d", age: 3600, tier: .medium)
        #expect(pick(popularOld + [medium]) == ["a", "b", "medium"])
    }

    /// A post a day old or more is not fresh; a fresh one by an author
    /// already among the first two does not take the seat.
    @Test func theSeatIsForAFreshPostOfAnotherAuthor() {
        let dayOld = post("day-old", 300, 700, likes: 2, author: "d", age: day + 1)
        #expect(pick(popularOld + [dayOld]) == ["a", "b", "c"])
        let byA = post("by-a", 300, 700, likes: 2, author: "a", age: 3600)
        #expect(pick(popularOld + [byA]) == ["a", "b", "c"])
    }

    /// The seat holds as a member: the next pick keeps it — a fresh post
    /// with no like yet too, against another as fresh (a score of 0 holds
    /// nothing by the margin: the member wins the tie).
    @Test func theKeptSeatHoldsAtTheNextPick() {
        let fresh = post("fresh", 300, 700, likes: 2, author: "d", age: 3600)
        let first = pick(popularOld + [fresh])
        #expect(pick(popularOld + [fresh], current: first) == first)
        let unliked = post("z-unliked", 300, 700, likes: 0, author: "d", age: 3600)
        let other = post("a-unliked", 200, 650, likes: 0, author: "e", age: 3600)
        let held = pick(popularOld + [unliked, other], current: ["a", "b", "z-unliked"])
        #expect(held == ["a", "b", "z-unliked"])
    }
}

// MARK: - A finger down

/// The three never change by themselves while a finger is on the map
/// (#2939): the pick waits, and the last finger's lift asks for one.
@MainActor
struct MapFingerWatchTests {
    @MainActor final class Lifts {
        var count = 0
    }

    @Test func noPickWhileAFingerIsDownAndTheLiftAsksForOne() {
        let lifts = Lifts()
        let watch = MapFingerWatch { lifts.count += 1 }
        #expect(MapFingerWatch.mayPick(movers: 0, fingers: watch.fingers))
        watch.fingersLanded(1)
        #expect(!MapFingerWatch.mayPick(movers: 0, fingers: watch.fingers), "a finger held still let the three change")
        watch.fingersLanded(1)
        watch.fingersLifted(1)
        #expect(watch.isDown && lifts.count == 0, "one of two fingers lifted")
        watch.fingersLifted(1)
        #expect(!watch.isDown && lifts.count == 1)
        #expect(MapFingerWatch.mayPick(movers: 0, fingers: watch.fingers))
        #expect(!MapFingerWatch.mayPick(movers: 1, fingers: 0), "a moving camera")
    }

    /// A watch reset with fingers counted (a cancelled sequence) reports
    /// the lift, so no count is left holding the three.
    @Test func aResetIsALift() {
        let lifts = Lifts()
        let watch = MapFingerWatch { lifts.count += 1 }
        watch.fingersLanded(2)
        watch.reset()
        #expect(!watch.isDown && lifts.count == 1)
    }
}
