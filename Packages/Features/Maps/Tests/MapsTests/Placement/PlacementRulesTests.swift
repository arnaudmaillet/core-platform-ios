import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// The placement's rules, on hand-built scenes where map points are screen
/// points (scale 1, origin at 0): priority, tiers and caps, and the
/// hysteresis that keeps a pack still from one pass to the next.
struct PlacementRulesTests {
    private static let region = MapRect(x: -1000, y: -1000, width: 2000, height: 2000)

    private static func candidate(_ id: String, x: Double, y: Double = 0, rank: PlacementClass = .rest,
                                  score: Double = 0) -> PlacementCandidate {
        PlacementCandidate(id: id, anchor: MapPoint(x: x, y: y), priority: PlacementPriority(rank: rank, score: score))
    }

    private static func layout(
        _ candidates: [PlacementCandidate], scale: Double = 1, featuredID: String? = nil,
        previous: PlacementLayout? = nil, config: PlacementConfig = .default
    ) -> PlacementLayout {
        PlacementEngine.layout(PlacementSnapshot(
            index: PlacementIndex(candidates), region: region,
            projection: .mercator(origin: MapPoint(x: 0, y: 0), pointsPerMapPoint: scale),
            featuredID: featuredID, previous: previous, config: config
        ))
    }

    private static func entry(_ id: String, in layout: PlacementLayout) -> PlacementEntry? {
        layout.entries.first { $0.id == id }
    }

    private static func previous(_ entries: [PlacementEntry]) -> PlacementLayout {
        PlacementLayout(entries: entries, region: region, considered: entries.count)
    }

    // MARK: - Priority, tiers, caps

    @Test func aFriendTakesTheSpotFromTheRestWhateverTheirIDs() throws {
        let layout = Self.layout([
            Self.candidate("a-rest", x: 0, rank: .rest, score: 1_000),
            Self.candidate("z-friend", x: 10, rank: .friend),
        ])
        let friend = try #require(Self.entry("z-friend", in: layout))
        #expect(friend.tier == .large && friend.offset == .zero)
        #expect(layout.entries.first?.id == "z-friend")
    }

    @Test func withinAClassTheHigherScoreThenTheSmallerIDPlacesFirst() {
        let ranked = PlacementIndex([
            Self.candidate("b", x: 0, rank: .recent, score: 5),
            Self.candidate("c", x: 0, rank: .recent, score: 9),
            Self.candidate("a", x: 0, rank: .recent, score: 5),
        ])
        #expect(ranked.candidates.map(\.id) == ["c", "a", "b"])
    }

    @Test func aRepeatedIDKeepsItsHighestPriorityEntry() {
        let index = PlacementIndex([
            Self.candidate("p", x: 0, rank: .rest), Self.candidate("p", x: 500, rank: .friend),
        ])
        #expect(index.candidates.count == 1)
        #expect(index.candidates.first?.anchor.x == 500)
    }

    @Test func thePriorityReadsFriendsThenRecentPostsThenLikes() {
        let now: Int64 = 10_000_000_000
        let friend = PlacementPriority.of(isFriend: true, publishedAtMs: 1, likeCount: 0, nowMs: now)
        let recent = PlacementPriority.of(isFriend: false, publishedAtMs: now - 1_000, likeCount: 0, nowMs: now)
        let old = PlacementPriority.of(
            isFriend: false, publishedAtMs: now - PlacementPriority.recentWindowMs - 1, likeCount: 42, nowMs: now
        )
        let unknown = PlacementPriority.of(isFriend: false, publishedAtMs: nil, likeCount: 7, nowMs: now)
        #expect(friend.rank == .friend)
        #expect(recent == PlacementPriority(rank: .recent, score: Double(now - 1_000)))
        #expect(old == PlacementPriority(rank: .rest, score: 42))
        #expect(unknown == PlacementPriority(rank: .rest, score: 7))
        #expect(PlacementPriority(rank: .rest, score: .nan).score == -.infinity)
    }

    @Test func aCrowdedMarkerTriesASpiralSlotAndHidesWhenNothingFitsNearIt() throws {
        // B stands 40 pt from A: no large face fits on its point, one fits on
        // the spiral. D, 5 pt from A, cannot reach a free slot at any tier.
        let layout = Self.layout([
            Self.candidate("A", x: 0, rank: .friend), Self.candidate("B", x: 40), Self.candidate("D", x: 0, y: 5),
        ])
        let second = try #require(Self.entry("B", in: layout))
        #expect(second.tier == .large && second.offset != .zero)
        #expect(Self.entry("D", in: layout) == nil)
    }

    @Test func aMarkerThatFitsNoLargeFaceTakesTheTierBelow() {
        // Without a spiral, 45 pt from A: a large face needs 50, a medium one 42.
        var config = PlacementConfig.default
        config.displacedSlots = 0
        let layout = Self.layout([Self.candidate("A", x: 0, rank: .friend), Self.candidate("E", x: 45)],
                                 config: config)
        #expect(Self.entry("E", in: layout) == PlacementEntry(id: "E", tier: .medium, offset: .zero))
    }

    @Test func theCapsTurnFacesIntoDotsThenHideTheRest() {
        var config = PlacementConfig.default
        config.maxFaces = 2
        config.maxDots = 1
        let layout = Self.layout(
            (0..<4).map { Self.candidate("m\($0)", x: Double($0) * 200, score: Double(10 - $0)) }, config: config
        )
        #expect(layout.entries.map(\.tier) == [.large, .large, .dot])
        #expect(layout.entries.map(\.id) == ["m0", "m1", "m2"])
    }

    @Test func aClassCeilingCapsItsSize() {
        var config = PlacementConfig.default
        config.restCeiling = .small
        let layout = Self.layout([Self.candidate("rest", x: 0), Self.candidate("friend", x: 300, rank: .friend)],
                                 config: config)
        #expect(Self.entry("rest", in: layout)?.tier == .small)
        #expect(Self.entry("friend", in: layout)?.tier == .large)
    }

    // MARK: - Hysteresis

    @Test func aMarkerKeepsItsDisplacedSlotWhileNothingOverlapsIt() throws {
        let scene = [Self.candidate("A", x: 0, rank: .friend), Self.candidate("B", x: 40)]
        let first = Self.layout(scene)
        let displaced = try #require(Self.entry("B", in: first))
        #expect(displaced.offset != .zero)
        // Zoomed in by 0.2: B's point moves away from A; from scratch it
        // would take another slot.
        let kept = Self.layout(scene, scale: 1.15, previous: first)
        let fresh = Self.layout(scene, scale: 1.15)
        #expect(Self.entry("B", in: kept) == displaced)
        #expect(Self.entry("B", in: fresh) != displaced)
    }

    @Test func aTouchKeepsAFaceAndARealOverlapMovesIt() throws {
        // Two large faces 48 pt apart touch: kept, B stays; from scratch the
        // 2 pt spacing keeps B off its true point. At 47 pt they overlap.
        let kept = Self.previous([
            PlacementEntry(id: "A", tier: .large, offset: .zero), PlacementEntry(id: "B", tier: .large, offset: .zero),
        ])
        let touching = [Self.candidate("A", x: 0, rank: .friend), Self.candidate("B", x: 48)]
        #expect(Self.entry("B", in: Self.layout(touching, previous: kept))
            == PlacementEntry(id: "B", tier: .large, offset: .zero))
        #expect(Self.entry("B", in: Self.layout(touching)) != PlacementEntry(id: "B", tier: .large, offset: .zero))

        let overlapping = [Self.candidate("A", x: 0, rank: .friend), Self.candidate("B", x: 47)]
        #expect(Self.entry("B", in: Self.layout(overlapping, previous: kept))
            != PlacementEntry(id: "B", tier: .large, offset: .zero))
    }

    @Test func aMarkerGrowsOnlyWithRoomToSpare() {
        let medium = Self.previous([
            PlacementEntry(id: "A", tier: .large, offset: .zero), PlacementEntry(id: "B", tier: .medium, offset: .zero),
        ])
        // 52 pt from A: a large B fits from scratch (50 needed) but not with
        // the promotion's 20 % of a radius (54.8 needed): it stays medium.
        let tight = [Self.candidate("A", x: 0, rank: .friend), Self.candidate("B", x: 52)]
        #expect(Self.entry("B", in: Self.layout(tight))?.tier == .large)
        #expect(Self.entry("B", in: Self.layout(tight, previous: medium))
            == PlacementEntry(id: "B", tier: .medium, offset: .zero))
        // 56 pt: room to spare, it grows in place.
        let roomy = [Self.candidate("A", x: 0, rank: .friend), Self.candidate("B", x: 56)]
        #expect(Self.entry("B", in: Self.layout(roomy, previous: medium))
            == PlacementEntry(id: "B", tier: .large, offset: .zero))
    }
}
