import CoreGraphics
import Foundation
import MediaCore
import Testing
import UIKit
@testable import Maps

// The top three (#2637; the packed faces' default since #2645): the three
// most popular faces in view as bigger discs graded by rank, picked at rest
// with a give, placed first with their neighbours making room, springing
// between tiers, their sprite sheets animated in the shader.

/// A pick candidate at (`x`, `y`) on screen.
private func spot(_ id: String, _ x: CGFloat, _ y: CGFloat, score: Double) -> PlacementTopThree.Candidate {
    PlacementTopThree.Candidate(
        id: id, priority: PlacementPriority(rank: .rest, score: score), centre: CGPoint(x: x, y: y)
    )
}

/// The pick (`PlacementTopThree.pick`): the most popular in view by rank,
/// never past the viewport, and a give at its edges.
struct PlacementTopThreePickTests {
    let viewport = CGRect(x: 0, y: 0, width: 400, height: 800)

    @Test func theThreeMostPopularFacesInViewArePickedByRank() {
        let candidates = [
            spot("low", 200, 400, score: 1), spot("third", 100, 100, score: 30), spot("first", 300, 700, score: 90),
            spot("second", 50, 600, score: 60), spot("off", 500, 400, score: 1_000),
            spot("fourth", 200, 200, score: 20),
        ]
        #expect(PlacementTopThree.pick(candidates, viewport: viewport, current: [], weighting: .flat) == ["first", "second", "third"])
        #expect(PlacementTopThree.tier(rank: 0) == .topFirst)
        #expect(PlacementTopThree.tier(rank: 2) == .topThird)
        #expect(PlacementTopThree.tier(rank: 3) == nil)
    }

    /// #2939: a friend's post no longer leads by its class — it holds the
    /// kept seat, after the most liked.
    @Test func aFriendsPostTakesTheKeptSeatNotTheLead() {
        let candidates = [
            PlacementTopThree.Candidate(
                id: "friend", priority: PlacementPriority(rank: .friend, score: 1), centre: CGPoint(x: 100, y: 100)
            ),
            spot("liked", 200, 200, score: 5_000),
        ]
        #expect(PlacementTopThree.pick(candidates, viewport: viewport, current: [], weighting: .flat) == ["liked", "friend"])
    }

    /// A, B and D picked; a more popular N just past the left edge, C near
    /// the right one. The map pans 12 pt right: N enters the viewport but
    /// not past the join inset, D moves into the band by the right edge —
    /// the three stay. Fresh at that camera, D would not be taken. A pan far
    /// enough takes N in and D out.
    @Test func aSmallPanKeepsTheThreeAndALargerOneChangesThem() {
        func field(panned dx: CGFloat) -> [PlacementTopThree.Candidate] {
            [
                spot("A", 150 + dx, 300, score: 50), spot("B", 200 + dx, 500, score: 40),
                spot("C", 386 + dx, 600, score: 30), spot("N", -10 + dx, 400, score: 100),
                spot("D", 360 + dx, 100, score: 35),
            ]
        }
        let first = PlacementTopThree.pick(field(panned: 0), viewport: viewport, current: [], weighting: .flat)
        #expect(first == ["A", "B", "D"])
        let kept = PlacementTopThree.pick(field(panned: 12), viewport: viewport, current: first, weighting: .flat)
        #expect(kept == first, "a 12 pt pan reshuffled the three: \(kept)")
        #expect(PlacementTopThree.pick(field(panned: 12), viewport: viewport, current: [], weighting: .flat) == ["A", "B"])
        let moved = PlacementTopThree.pick(field(panned: 50), viewport: viewport, current: kept, weighting: .flat)
        #expect(moved == ["N", "A", "B"], "a 50 pt pan should take N in and D out: \(moved)")
    }

    @Test func aMemberLeavesOnlyOnceItsCentreLeavesTheViewport() {
        let members = ["A", "B", "C"]
        func pick(cAt x: CGFloat) -> [String] {
            PlacementTopThree.pick(
                [spot("A", 100, 100, score: 3), spot("B", 200, 200, score: 2), spot("C", x, 300, score: 1),
                 spot("E", 200, 400, score: 0)],
                viewport: viewport, current: members, weighting: .flat
            )
        }
        #expect(pick(cAt: 399) == members)
        #expect(pick(cAt: 401) == ["A", "B", "E"])
    }
}

/// The pick leans to the centre (#2766, the owner 2026-12-06): inside the
/// free map, popularity times a centre factor, members holding their place
/// and rank unless beaten by the margin.
struct PlacementTopThreeCentreTests {
    /// The free map of a 400 × 800 screen less a 60 pt top bar and a
    /// 140 pt bottom row: its centre (200, 360).
    let free = CGRect(x: 0, y: 60, width: 400, height: 600)
    let weighting = PlacementTopThree.Weighting.shipped

    @Test func aFaceUnderTheRowIsNeverPicked() {
        let candidates = [spot("under", 200, 720, score: 10_000), spot("in", 200, 360, score: 1)]
        #expect(PlacementTopThree.pick(candidates, viewport: free, current: []) == ["in"])
    }

    @Test func ofTwoEquallyLikedTheNearerTheCentreRanksFirst() {
        let candidates = [spot("edge", 360, 600, score: 10), spot("centre", 210, 370, score: 10)]
        #expect(PlacementTopThree.pick(candidates, viewport: free, current: []) == ["centre", "edge"])
    }

    /// At the floor, an edge face with 1/floor the likes ties and its
    /// greater popularity wins; with less, the central one wins.
    @Test func anEdgeFaceWithEnoughLikesStillWins() {
        let corner = CGPoint(x: 40, y: 100)
        #expect(abs(PlacementTopThree.centreFactor(at: corner, in: free) - weighting.edgeFloor) < 1e-12)
        let needed = 10 / weighting.edgeFloor
        let wins = [spot("centre", 200, 360, score: 10), spot("edge", corner.x, corner.y, score: needed)]
        #expect(PlacementTopThree.pick(wins, viewport: free, current: []).first == "edge")
        let loses = [spot("centre", 200, 360, score: 10), spot("edge", corner.x, corner.y, score: needed - 1)]
        #expect(PlacementTopThree.pick(loses, viewport: free, current: []).first == "centre")
    }

    /// 1 inside the central ellipse, the floor at the edge, and no step on
    /// the way: a line of 400 points from the centre past the edge.
    @Test func theFactorIsSmooth() {
        var previous = PlacementTopThree.centreFactor(at: CGPoint(x: free.midX, y: free.midY), in: free)
        #expect(previous == 1)
        var steepest = 0.0
        for step in 1...400 {
            let x = free.midX + free.width / 2 * 1.2 * CGFloat(step) / 400
            let factor = PlacementTopThree.centreFactor(at: CGPoint(x: x, y: free.midY), in: free)
            steepest = max(steepest, abs(factor - previous))
            #expect(factor <= previous + 1e-12, "the factor rose away from the centre at x \(x)")
            previous = factor
        }
        #expect(steepest < 0.01, "a step of \(steepest) along the line")
        let insideTheEllipse = CGPoint(x: free.midX + free.width / 4 - 1, y: free.midY)
        #expect(PlacementTopThree.centreFactor(at: insideTheEllipse, in: free) == 1)
        #expect(abs(previous - weighting.edgeFloor) < 1e-12)
    }

    /// #2939: the class no longer comes first — a friend's post at the edge
    /// stands after the liked one, in the kept seat.
    @Test func aFriendsPostAtTheEdgeStandsAfterTheLiked() {
        let candidates = [
            PlacementTopThree.Candidate(
                id: "friend", priority: PlacementPriority(rank: .friend, score: 1), centre: CGPoint(x: 40, y: 100)
            ),
            spot("liked", 200, 360, score: 5_000),
        ]
        #expect(PlacementTopThree.pick(candidates, viewport: free, current: []) == ["liked", "friend"])
    }

    @Test func theRanksFollowTheScore() {
        let candidates = [spot("popular-edge", 40, 100, score: 100), spot("central", 200, 360, score: 60)]
        #expect(PlacementTopThree.pick(candidates, viewport: free, current: []) == ["central", "popular-edge"])
    }

    /// A member keeps its place against a newcomer that beats it by less
    /// than the margin; one beating it by more takes it.
    @Test func aMemberHoldsItsPlaceUnlessBeatenByTheMargin() {
        let current = ["A", "B", "C"]
        func field(newcomer: Double) -> [PlacementTopThree.Candidate] {
            [spot("A", 200, 360, score: 100), spot("B", 120, 250, score: 80), spot("C", 280, 470, score: 60),
             spot("N", 220, 250, score: newcomer)]
        }
        #expect(PlacementTopThree.pick(field(newcomer: 65), viewport: free, current: current) == current)
        #expect(PlacementTopThree.pick(field(newcomer: 80), viewport: free, current: current) == ["A", "B", "N"])
    }

    /// A pan that takes the biggest a little off-centre and brings the
    /// second to the middle, its score now 17% over the first's, changes
    /// nothing; with no margin the two would swap.
    @Test func aPanOffCentreChangesNothingWithinTheMargin() {
        func field(panned dx: CGFloat) -> [PlacementTopThree.Candidate] {
            [spot("A", 200 + dx, 360, score: 100), spot("B", 100 + dx, 250, score: 92)]
        }
        let first = PlacementTopThree.pick(field(panned: 0), viewport: free, current: [])
        #expect(first == ["A", "B"])
        #expect(PlacementTopThree.pick(field(panned: 140), viewport: free, current: first) == first)
        var noHold = weighting
        noHold.holdMargin = 0
        #expect(PlacementTopThree.pick(field(panned: 140), viewport: free, current: first, weighting: noHold)
            == ["B", "A"])
    }

    /// Two members swap ranks (88 ↔ 72) only past the margin.
    @Test func twoMembersSwapRanksOnlyPastTheMargin() {
        let current = ["A", "B"]
        func field(b score: Double) -> [PlacementTopThree.Candidate] {
            [spot("A", 200, 360, score: 100), spot("B", 210, 470, score: score)]
        }
        #expect(PlacementTopThree.pick(field(b: 110), viewport: free, current: current) == ["A", "B"])
        #expect(PlacementTopThree.pick(field(b: 130), viewport: free, current: current) == ["B", "A"])
    }
}

/// The three in the placement (`PlacementPass`): placed first at their
/// ranks' sizes, the neighbours making room with no centre covered, back to
/// their slots once a face leaves the three.
struct PlacementTopThreeLayoutTests {
    let camera = PlacementTestCamera(centre: PlacementFixtures.paris, zoom: 14)
    var screen: CGRect { CGRect(origin: .zero, size: PlacementTestCamera.screen) }

    var field: [PlacementCandidate] {
        PlacementFixtures.field(count: 600, centre: camera.centre, spread: camera.visible.width * 0.5, seed: 2637)
    }

    /// The pick over `layout`'s faces on `camera`'s screen.
    func pick(
        _ layout: PlacementLayout, index: PlacementIndex, camera: PlacementTestCamera, current: [String] = []
    ) -> [String] {
        let faces = Dictionary(uniqueKeysWithValues: layout.entries.filter(\.tier.isFace).map { ($0.id, $0) })
        let candidates = PlacementFixtures.circles(layout, index: index, projection: camera.projection)
            .compactMap { circle -> PlacementTopThree.Candidate? in
                guard let face = faces[circle.id], let slot = index.slot(of: circle.id) else { return nil }
                // Scored by its place in the placement's order, as on the
                // map, where both follow the likes (#2939: the pick ranks by
                // likes, not by the fixture's classes).
                let score = Double(index.candidates.count - slot)
                var candidate = PlacementTopThree.Candidate(
                    id: circle.id, priority: PlacementPriority(rank: .rest, score: score),
                    centre: CGPoint(x: circle.x, y: circle.y)
                )
                candidate.tier = face.tier
                return candidate
            }
        return PlacementTopThree.pick(candidates, viewport: screen, current: current, weighting: .flat)
    }

    @Test func theThreeArePlacedFirstAtTheirRanksSizes() throws {
        let index = PlacementIndex(field)
        let first = PlacementEngine.layout(camera.snapshot(index))
        let tops = pick(first, index: index, camera: camera)
        #expect(tops.count == 3)
        let layouts = PlacementEngine.layouts(camera.snapshot(index, previous: first).with(
            topIDs: tops, previous: first
        ))
        #expect(layouts.shown.entries.prefix(3).map(\.id) == tops)
        #expect(layouts.shown.entries.prefix(3).map(\.tier) == PlacementTier.tops)
        let config = PlacementConfig.default
        #expect(PlacementTier.tops.map { config.radius(of: $0) * 2 } == [88, 72, 60])
        // The resting layout is the pass without the three: what the pick reads.
        #expect(layouts.resting == PlacementEngine.layout(camera.snapshot(index, previous: first)))
        #expect(layouts.resting.entries.allSatisfy { !$0.tier.isTop })
    }

    @Test func noFaceCentreIsCoveredAndTheNeighboursMakeRoom() throws {
        let index = PlacementIndex(field)
        let first = PlacementEngine.layout(camera.snapshot(index))
        let tops = pick(first, index: index, camera: camera)
        let layouts = PlacementEngine.layouts(camera.snapshot(index, previous: first).with(
            topIDs: tops, previous: first
        ))
        let circles = PlacementFixtures.circles(layouts.shown, index: index, projection: camera.projection)
        #expect(PlacementFixtures.worstOverlap(circles).depth < 1e-6)
        for top in circles where tops.contains(top.id) {
            let under = circles.filter { $0.id != top.id && hypot($0.x - top.x, $0.y - top.y) < top.radius }
            #expect(under.isEmpty, "\(under.count) centres under \(top.id)'s disc")
        }
        // Neighbours of the discs moved off their resting slots (or shrank),
        // and most of them stay on the map: they make room, not way.
        let resting = Dictionary(uniqueKeysWithValues: layouts.resting.entries.map { ($0.id, $0) })
        let shown = Dictionary(uniqueKeysWithValues: layouts.shown.entries.map { ($0.id, $0) })
        let moved = resting.keys.filter { !tops.contains($0) && shown[$0] != nil && shown[$0] != resting[$0] }
        let gone = resting.keys.filter { shown[$0] == nil }
        #expect(!moved.isEmpty, "no neighbour made room")
        #expect(gone.count <= moved.count, "\(gone.count) hidden for \(moved.count) moved")
    }

    @Test func theNeighboursGoBackToTheirSlotsOnceTheThreeGo() throws {
        let index = PlacementIndex(field)
        let first = PlacementEngine.layout(camera.snapshot(index))
        let tops = pick(first, index: index, camera: camera)
        let made = PlacementEngine.layouts(camera.snapshot(index, previous: first).with(
            topIDs: tops, previous: first
        ))
        let changed = made.resting.entries.filter { !made.shown.entries.contains($0) }.map(\.id)
        #expect(!changed.isEmpty)
        let back = PlacementEngine.layouts(camera.snapshot(index, previous: made.resting)).shown
        let resting = Dictionary(uniqueKeysWithValues: made.resting.entries.map { ($0.id, $0) })
        let now = Dictionary(uniqueKeysWithValues: back.entries.map { ($0.id, $0) })
        for id in changed {
            #expect(now[id] == resting[id], "\(id) did not go back to its slot")
        }
    }

    /// Over the field, a 12 pt pan in any direction keeps the three; the
    /// layouts chain as the scene chains them (from the resting layout).
    @Test(arguments: [CGVector(dx: 12, dy: 0), CGVector(dx: -12, dy: 0), CGVector(dx: 0, dy: 12),
                      CGVector(dx: 0, dy: -12)])
    func aSmallPanKeepsTheThreeOnTheLayoutModel(_ pan: CGVector) {
        let index = PlacementIndex(field)
        let first = PlacementEngine.layout(camera.snapshot(index))
        let tops = pick(first, index: index, camera: camera)
        let made = PlacementEngine.layouts(camera.snapshot(index, previous: first).with(
            topIDs: tops, previous: first
        ))
        let panned = camera.moved(by: pan)
        let after = PlacementEngine.layouts(panned.snapshot(index, previous: made.resting).with(
            topIDs: tops, previous: made.resting
        ))
        #expect(pick(after.resting, index: index, camera: panned, current: tops) == tops)
        #expect(after.shown.entries.prefix(3).map(\.tier) == PlacementTier.tops)
    }

    /// Two of the three side by side, touching as large faces: the second
    /// is nudged off the first or moved along its spiral, else drawn as a
    /// large face — never over it, never bigger than the first.
    @Test func aTopFaceBesideABiggerOneStaysGradedAndClear() throws {
        let region = MapRect(x: -1_000, y: -1_000, width: 2_000, height: 2_000)
        let candidates = [
            PlacementCandidate(
                id: "a", anchor: MapPoint(x: 0, y: 0), priority: PlacementPriority(rank: .rest, score: 2)
            ),
            PlacementCandidate(
                id: "b", anchor: MapPoint(x: 62, y: 0), priority: PlacementPriority(rank: .rest, score: 1)
            ),
        ]
        let snapshot = PlacementSnapshot(
            index: PlacementIndex(candidates), region: region,
            projection: .mercator(origin: MapPoint(x: 0, y: 0), pointsPerMapPoint: 1)
        )
        let resting = PlacementEngine.layout(snapshot)
        #expect(resting.entries.map(\.tier) == [.large, .large])
        let layout = PlacementEngine.layouts(snapshot.with(topIDs: ["a", "b"], previous: resting)).shown
        let first = try #require(layout.entries.first { $0.id == "a" })
        let second = try #require(layout.entries.first { $0.id == "b" })
        #expect(first.tier == .topFirst && first.offset == .zero)
        #expect(second.tier == .topSecond)
        let config = PlacementConfig.default
        let distance = hypot(62 + second.offset.dx - first.offset.dx, second.offset.dy - first.offset.dy)
        #expect(distance >= config.radius(of: first.tier) + config.radius(of: second.tier) - 1e-6)
    }

    /// The pick keeps the three apart: a face on a more popular one's spot
    /// leaves its place to the next.
    @Test func aFaceOnABiggerOnesSpotLeavesItsPlaceToTheNext() {
        let viewport = CGRect(x: 0, y: 0, width: 400, height: 800)
        let candidates = [
            spot("A", 100, 100, score: 3), spot("B", 130, 100, score: 2), spot("C", 300, 300, score: 1),
            spot("D", 200, 600, score: 0),
        ]
        #expect(PlacementTopThree.pick(candidates, viewport: viewport, current: [], weighting: .flat) == ["A", "C", "D"])
        #expect(PlacementTopThree.minimumGap(above: 0, below: 1) == 62)
        #expect(PlacementTopThree.minimumGap(above: 1, below: 2) == 51)
    }

    @Test func aNewThreeRerunsThePassAndTheSameThreeDoesNot() {
        let state = PlacementCamera(zoom: 14, visible: camera.visible, isGlobe: false, isMoving: false, time: 10)
        let last = PlacementRun(camera: state, region: camera.region(), dataVersion: 1, topIDs: ["a", "b", "c"])
        func decide(_ ids: [String]) -> PlacementDecision {
            PlacementSchedule.decide(last: last, camera: state, dataVersion: 1, topIDs: ids)
        }
        #expect(decide(["a", "b", "c"]) == .reuse)
        #expect(decide(["b", "a", "c"]) == .run(.topThreeChanged))
        #expect(decide([]) == .run(.topThreeChanged))
    }

    @Test func withoutTheThreeTheLayoutsAreTheResting() {
        let index = PlacementIndex(field)
        let layouts = PlacementEngine.layouts(camera.snapshot(index))
        #expect(layouts.shown == layouts.resting)
        #expect(layouts.shown == PlacementEngine.layout(camera.snapshot(index)))
    }
}

/// The three on the model's springs (#2637): a face joining or leaving
/// springs between tiers, one face starting per frame, each drawn once;
/// only a top face animates its sheet.
struct MapFacesTopThreeSpringTests {
    let camera = PlacementTestCamera(centre: PlacementFixtures.paris, zoom: 14)

    /// Three posts far apart, A the most popular: their index, their model
    /// resting, and the resting layout.
    struct Scene {
        let index: PlacementIndex
        var model: MapFacesModel
        let resting: PlacementLayout
    }

    func scene() -> Scene {
        let visible = camera.visible
        let candidates = [("A", 3.0, 100.0), ("B", 2.0, 300.0), ("C", 1.0, 500.0)].map { id, score, y in
            PlacementCandidate(
                id: id, anchor: MapPoint(x: visible.minX + 196 / camera.scale, y: visible.minY + y / camera.scale),
                priority: PlacementPriority(rank: .rest, score: score)
            )
        }
        var model = MapFacesModel()
        for (number, candidate) in candidates.enumerated() {
            model.upsert(
                id: candidate.id, coordinate: candidate.anchor.coordinate, priority: candidate.priority, isLocked: false
            )
            model.setPicture(cell: UInt32(number), for: candidate.id, at: 0)
        }
        let index = PlacementIndex(candidates)
        let resting = PlacementEngine.layout(camera.snapshot(index))
        model.apply(resting, at: 0)
        model.step(at: 4)
        return Scene(index: index, model: model, resting: resting)
    }

    func scale(_ id: String, in model: MapFacesModel) -> Double {
        model.records[id]?.current.scale ?? -1
    }

    @Test func theFacesSpringToTheirRanksSizesOneStartingPerFrame() throws {
        let fixture = scene()
        let index = fixture.index
        let resting = fixture.resting
        var model = fixture.model
        let boosted = PlacementEngine.layouts(camera.snapshot(index, previous: resting).with(
            topIDs: ["A", "B", "C"], previous: resting
        )).shown
        let start = 4.0
        model.apply(boosted, at: start)
        let step = MapFacesModel.topStagger
        model.step(at: start + step * 0.5)
        #expect(scale("A", in: model) != 1, "the first did not start")
        #expect(scale("B", in: model) == 1 && scale("C", in: model) == 1, "two started in one frame")
        model.step(at: start + step * 1.5)
        #expect(scale("B", in: model) != 1 && scale("C", in: model) == 1)
        // Each post is drawn once in every frame: one face, never two.
        #expect(model.instances().count == 3)
        model.step(at: start + 4)
        #expect(model.active.isEmpty)
        for (id, diameter) in zip(["A", "B", "C"], [88.0, 72, 60]) {
            #expect(abs(scale(id, in: model) * model.largestDiameter - diameter) < 0.01, "\(id)")
        }
        let slots = model.slots { anchor in
            camera.projection.screenPoint(MapPoint(
                x: anchor.mercator.x * WebMercator.worldSide, y: anchor.mercator.y * WebMercator.worldSide
            ))
        }
        #expect(slots.first { $0.id == "A" }.map { abs($0.radius - 44) < 0.01 } == true)
        #expect(slots.first { $0.id == "A" }?.tier == .topFirst)

        // They leave the three: each springs back to the large face.
        model.apply(resting, at: start + 4)
        model.step(at: start + 4 + step * 0.5)
        #expect(scale("A", in: model) < 88 / 48 && scale("B", in: model) == 72 / 48)
        model.step(at: start + 8)
        for id in ["A", "B", "C"] { #expect(abs(scale(id, in: model) - 1) < 0.01, "\(id)") }
    }

    @Test func theLeaversStartBeforeTheNewcomersEachByRank() {
        let before: [String: PlacementTier?] = ["x": .topFirst, "y": .large, "z": .topSecond, "w": .large]
        let after: [String: PlacementTier?] = ["x": .large, "y": .topFirst, "z": .topSecond, "w": .topThird]
        #expect(MapFacesModel.topChanges(before: before, after: after) == ["x", "y", "w"])
    }

    @Test func onlyATopFaceAnimatesItsSheet() throws {
        let fixture = scene()
        let index = fixture.index
        let resting = fixture.resting
        var model = fixture.model
        let code = MapFaceSheetCode.pack(slot: 1, frames: 24, phase: 3)
        model.setSheet(code, rate: 12, for: "A")
        #expect(model.instances().allSatisfy { $0.sheet == MapFaceInstance.noCell }, "a large face animated")
        let boosted = PlacementEngine.layouts(camera.snapshot(index, previous: resting).with(
            topIDs: ["A", "B", "C"], previous: resting
        )).shown
        model.apply(boosted, at: 4)
        let animated = model.instances().filter { $0.sheet != MapFaceInstance.noCell }
        #expect(animated.count == 1)
        #expect(animated.first?.sheet == code && animated.first?.sheetRate == 12)
        model.apply(resting, at: 8)
        #expect(model.instances().allSatisfy { $0.sheet == MapFaceInstance.noCell }, "a leaver still animates")
    }
}

/// The sheets in the shader (#2637): the frame by time, the grid a slot
/// holds, and a baked sheet drawn into it.
struct MapFacesSheetTests {
    @Test func theFrameIsPickedByTimeFromItsPhaseAndWraps() {
        let code = MapFaceSheetCode.pack(slot: 2, frames: 24, phase: 5)
        #expect(MapFaceSheetCode.slot(code) == 2 && MapFaceSheetCode.frames(code) == 24)
        #expect(MapFaceSheetCode.phase(code) == 5)
        let rate: Float = 1 / 0.083
        #expect(MapFaceSheetCode.frame(code, clock: 0, rate: rate) == 5)
        #expect(MapFaceSheetCode.frame(code, clock: 0.084, rate: rate) == 6)
        #expect(MapFaceSheetCode.frame(code, clock: 0.083 * 19.5, rate: rate) == 0)
        let wrapped = MapFaceSheetCode.pack(slot: 0, frames: 24, phase: 29)
        #expect(wrapped == MapFaceSheetCode.pack(slot: 0, frames: 24, phase: 5))
        #expect(code != MapFaceInstance.noCell)
    }

    @Test func aSheetWithMoreFramesThanASlotIsSampledEvenly() {
        #expect(MapFacesSheets.sampledFrames(count: 24, capacity: 24).stride == 1)
        let sampled = MapFacesSheets.sampledFrames(count: 48, capacity: 24)
        #expect(sampled.stride == 2 && sampled.steps.count == 24 && sampled.steps.last == 46)
        #expect(MapFacesSheets.framesPerSlot == 24)
    }

    /// A 4-column sheet of 8 portrait frames, each a flat colour inside a
    /// transparent 2 px gutter: each lands, square, in its own cell of the
    /// slot's 6-column grid, row-major from the top, the gutter left out.
    @Test func aBakedSheetIsDrawnFrameByFrameIntoTheSlotsGrid() throws {
        let cellWidth = 20
        let cellHeight = 30
        let gutter = 2
        let image = try #require(Self.sheet(columns: 4, rows: 2, cellWidth: cellWidth, cellHeight: cellHeight,
                                            gutter: gutter))
        let sheet = AnimatedIconSheet(
            sheet: UIImage(cgImage: image), frameCount: 8, columns: 4, frameDuration: 0.083, gutterPX: gutter
        )
        let drawn = try #require(MapFacesSheets.pixels(of: sheet))
        #expect(drawn.frames == 8)
        #expect(abs(drawn.rate - 1 / 0.083) < 0.001)
        #expect(drawn.sourceSide == cellWidth - 2 * gutter)
        let cell = MapFacesSheets.cell
        let width = MapFacesSheets.width
        let bytes = [UInt8](drawn.pixels)
        for frame in 0..<8 {
            let column = frame % MapFacesSheets.columns
            let row = frame / MapFacesSheets.columns
            for (dx, dy) in [(cell / 2, cell / 2), (4, 4), (cell - 5, cell - 5)] {
                let offset = ((row * cell + dy) * width + column * cell + dx) * 4
                #expect(Int(bytes[offset]) == Self.red(of: frame), "frame \(frame) at \(dx),\(dy)")
                #expect(bytes[offset + 3] == 255, "frame \(frame): the gutter came through")
            }
        }
    }

    static func red(of frame: Int) -> Int { 20 + frame * 25 }

    /// The test sheet: `columns` × `rows` cells, frame k filled with red
    /// `red(of: k)` inside a transparent gutter.
    static func sheet(columns: Int, rows: Int, cellWidth: Int, cellHeight: Int, gutter: Int) -> CGImage? {
        let width = columns * cellWidth
        let height = rows * cellHeight
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        for frame in 0..<(columns * rows) {
            let column = frame % columns
            let row = frame / columns
            context.setFillColor(CGColor(srgbRed: CGFloat(red(of: frame)) / 255, green: 0, blue: 0, alpha: 1))
            // Row-major from the top: CG's origin is the bottom-left.
            context.fill(CGRect(
                x: column * cellWidth + gutter, y: height - (row + 1) * cellHeight + gutter,
                width: cellWidth - 2 * gutter, height: cellHeight - 2 * gutter
            ))
        }
        return context.makeImage()
    }
}

/// A tap on a big disc (#2637). The top three have no flag of their own
/// since #2645: the packed faces draw them.
struct MapFacesTopThreeTapTests {
    @Test func aTapAnywhereOnABigDiscOpensIt() {
        let slots = [
            MapFaceSlot(id: "big", centre: CGPoint(x: 100, y: 100), radius: 44, isDot: false, tier: .topFirst),
            MapFaceSlot(id: "near", centre: CGPoint(x: 170, y: 100), radius: 24, isDot: false, tier: .large),
        ]
        #expect(MapFacesModel.hitTest(CGPoint(x: 140, y: 100), in: slots) == "big")
        #expect(MapFacesModel.hitTest(CGPoint(x: 100, y: 142), in: slots) == "big")
    }
}
