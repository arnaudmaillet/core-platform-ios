import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// **THE THREE NEVER SWING ON A STILL MAP** (the owner's device 2026-12-15,
/// at launch over northern France, untouched: the heard face shrank, its
/// halo went, its neighbours moved, then it grew back with its halo — every
/// half second, for ever).
///
/// Zoomed out, every place's posts stand in a flower (#2822, #2863). The
/// pick read the resting layout, which was the pass's flowers with no three
/// but the bare pass without them once three were picked: with no three it
/// found the petals and took three, with three it found none and took none.
/// The pick now reads `PlacementRoomLayouts.pickable`, the same pass
/// whatever the three; and the latch (`PlacementTopThree.Latch`) never lets
/// a pick go back to a three it left before something real changes.
@MainActor
struct PlacementTopThreeLoopTests {
    private static let region = MapRect(x: -2000, y: -2000, width: 4000, height: 4000)
    /// The free map: the phone's screen less its chrome.
    private static let freeArea = CGRect(x: 0, y: 110, width: 440, height: 720)

    /// A place: its top post and `count` more within 3 points of it, each
    /// less liked than the last — collapsed into one face, its posts open
    /// into a flower round it.
    private static func place(_ name: String, x: Double, y: Double, count: Int, top: Double) -> [PlacementCandidate] {
        (0...count).map { index in
            let dx = index == 0 ? 0 : Double(index % 3) - 1
            let dy = index == 0 ? 0 : Double(index / 3 % 3) - 1
            return PlacementCandidate(
                id: index == 0 ? "\(name)-top" : "\(name)-\(index - 1)", anchor: MapPoint(x: x + dx, y: y + dy),
                priority: PlacementPriority(rank: .rest, score: top - Double(index))
            )
        }
    }

    /// Northern France zoomed out: a few cities, every one a flower.
    private static let index = PlacementIndex(
        place("paris", x: 220, y: 470, count: 12, top: 900)
            + place("lille", x: 250, y: 200, count: 8, top: 700)
            + place("rouen", x: 90, y: 400, count: 6, top: 650)
            + place("reims", x: 360, y: 380, count: 7, top: 600)
            + place("orleans", x: 160, y: 680, count: 5, top: 550)
    )

    /// One pass, as the faces' scene asks for it at rest.
    private static func layouts(
        three: [String], memory: PlacementSpread.Memory, previous: PlacementLayout?
    ) -> PlacementRoomLayouts {
        PlacementEngine.layouts(PlacementSnapshot(
            index: index, region: region,
            projection: .mercator(origin: MapPoint(x: 0, y: 0), pointsPerMapPoint: 1),
            topIDs: three, previous: previous, config: .default,
            spread: PlacementSpread(allowance: 1, memory: memory, freeArea: freeArea)
        ))
    }

    /// The faces the pick may take in `layout`, where they stand on screen
    /// (`MapFacesScene.topThreeCandidates`).
    private static func candidates(_ layout: PlacementLayout?) -> [PlacementTopThree.Candidate] {
        (layout?.entries ?? []).compactMap { entry in
            guard entry.tier.isFace, let slot = index.slot(of: entry.id) else { return nil }
            let candidate = index.candidates[slot]
            return PlacementTopThree.Candidate(
                id: entry.id, priority: candidate.priority,
                centre: CGPoint(x: candidate.anchor.x + entry.offset.dx, y: candidate.anchor.y + entry.offset.dy)
            )
        }
    }

    /// The map at rest with no three yet, its flowers laid and remembered:
    /// the launch's first rest.
    private static func firstRest() -> PlacementRoomLayouts {
        let first = layouts(three: [], memory: .empty, previous: nil)
        return layouts(three: [], memory: first.shown.spreadMemory, previous: first.resting)
    }

    /// What the pick reads is the same pass whatever the three are: the
    /// faces it may take with the three it picked are the ones it took them
    /// from. (Before: none of the petals once three were picked.)
    @Test func thePickReadsTheSameFacesWhateverTheThree() {
        let rest = Self.firstRest()
        let before = Self.candidates(rest.pickable)
        #expect(before.count >= PlacementTopThree.count, "faces to pick from at rest: \(before.map(\.id))")
        let three = PlacementTopThree.pick(before, viewport: Self.freeArea, current: [])
        #expect(three.count == PlacementTopThree.count, "three: \(three)")
        let boosted = Self.layouts(three: three, memory: rest.shown.spreadMemory, previous: rest.resting)
        let after = Self.candidates(boosted.pickable)
        #expect(
            after.map(\.id) == before.map(\.id), "with \(three): \(after.map(\.id)), with none: \(before.map(\.id))"
        )
        #expect(Set(three).isSubset(of: after.map(\.id)), "the three among the faces the pick reads")
    }

    /// The app's loop on a still map: a pass, the pick over it, the three
    /// it picked laid in the next pass, again — twenty times. The three are
    /// decided once and never change.
    @Test func theThreeAreDecidedOnceOnAStillMap() {
        var three: [String] = []
        var rest = Self.firstRest()
        var picks: [[String]] = []
        for _ in 0..<20 {
            let next = PlacementTopThree.pick(Self.candidates(rest.pickable), viewport: Self.freeArea, current: three)
            picks.append(next)
            three = next
            rest = Self.layouts(three: three, memory: rest.shown.spreadMemory, previous: rest.resting)
        }
        #expect(picks.first?.count == PlacementTopThree.count, "picked: \(picks.first ?? [])")
        #expect(Set(picks).count == 1, "the three swung: \(picks.map { $0.joined(separator: ",") })")
    }

    /// No pick for a pass on the move: the pick runs at rest only.
    @Test func aPassOnTheMoveLaysNoLayoutForThePick() {
        let moving = PlacementEngine.layouts(PlacementSnapshot(
            index: Self.index, region: Self.region,
            projection: .mercator(origin: MapPoint(x: 0, y: 0), pointsPerMapPoint: 1),
            spread: PlacementSpread(allowance: 1, memory: .empty, freeArea: Self.freeArea)
        ), picks: false)
        #expect(moving.pickable == nil)
    }
}

/// **ONCE DECIDED, THE THREE STAND** (`PlacementTopThree.Latch`, the owner's
/// device 2026-12-15: "if the app hesitates between two, always decide and
/// select one").
struct PlacementTopThreeLatchTests {
    /// A pick hesitating between two threes over a hundred passes, nothing
    /// changing: the first change is shown, never the way back.
    @Test func aPickHesitatingBetweenTwoThreesDecidesOnce() {
        var latch = PlacementTopThree.Latch()
        var shown: [String] = []
        var changes = 0
        for pass in 0..<100 {
            let pick = pass.isMultiple(of: 2) ? ["a", "b", "c"] : []
            let next = latch.settle(pick, current: shown, data: 1)
            if next != shown { changes += 1 }
            shown = next
        }
        #expect(shown == ["a", "b", "c"])
        #expect(changes == 1)
    }

    /// Two near-equal faces swapping the lead at every pass: one leads, and
    /// keeps the lead.
    @Test func twoNearEqualFacesNeverSwapTheLeadWithoutInput() {
        var latch = PlacementTopThree.Latch()
        var shown = ["a", "b", "c"]
        for pass in 0..<100 {
            let pick = pass.isMultiple(of: 2) ? ["b", "a", "c"] : ["a", "b", "c"]
            shown = latch.settle(pick, current: shown, data: 1)
        }
        #expect(shown == ["b", "a", "c"], "decided on the first change, never back")
    }

    /// A pick may move on to a three it has not shown (a picture landing, a
    /// sound known), never back.
    @Test func aPickMovesOnButNeverBack() {
        var latch = PlacementTopThree.Latch()
        var shown = latch.settle(["a"], current: [], data: 1)
        shown = latch.settle(["a", "b"], current: shown, data: 1)
        #expect(shown == ["a", "b"])
        shown = latch.settle(["a"], current: shown, data: 1)
        #expect(shown == ["a", "b"])
        shown = latch.settle([], current: shown, data: 1)
        #expect(shown == ["a", "b"])
    }

    /// A real change — the camera moved, the viewer acted, the posts
    /// changed — and any three may come again.
    @Test func aRealChangeLetsAnyThreeComeAgain() {
        var latch = PlacementTopThree.Latch()
        var shown = latch.settle(["a", "b", "c"], current: [], data: 1)
        #expect(latch.settle([], current: shown, data: 1) == shown)
        latch.inputChanged()
        shown = latch.settle([], current: shown, data: 1)
        #expect(shown.isEmpty)
        shown = latch.settle(["a", "b", "c"], current: shown, data: 1)
        #expect(shown.isEmpty, "back to a three left, nothing changed")
        shown = latch.settle(["a", "b", "c"], current: shown, data: 2)
        #expect(shown == ["a", "b", "c"], "the posts changed")
    }
}
