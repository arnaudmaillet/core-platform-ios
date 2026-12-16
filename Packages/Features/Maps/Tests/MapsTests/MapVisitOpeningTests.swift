import CoreGraphics
import CoreLocation
import CoreModels
import CoreStorage
import Foundation
import Testing
@testable import Maps

// A new window every visit (#2938): the opening never repeats the last two
// visits, faces seen last time step down a tier, and a long absence opens on
// the viewer's own area — all decided once, at the opening. A post's age
// never sizes its face (the owner, 2026-12-16).

private let hour: TimeInterval = 3600

/// The visits on the device (`MapVisits`): what a visit keeps, and what the
/// next openings read from it.
struct MapVisitsTests {
    let defaults = UserDefaults(suiteName: "MapVisitsTests-\(UUID().uuidString)")!
    let start = Date(timeIntervalSince1970: 1_000_000)

    private func store() -> MapVisits { MapVisits(defaults: defaults, scope: StorageScope()) }

    /// Each visit's heard posts stay out of the next two openings, then
    /// come back; the latest time a post was heard is the one kept.
    @Test func theOpeningRemembersThePostsHeardInTheLastTwoVisits() {
        let visits = store()
        #expect(visits.begin(at: start).recentlyHeard.isEmpty)
        visits.heard(PostID("a"), at: start.addingTimeInterval(10))
        visits.left(region: nil, at: start.addingTimeInterval(60))
        let second = visits.begin(at: start.addingTimeInterval(hour))
        #expect(Set(second.recentlyHeard.keys) == [PostID("a")])
        visits.heard(PostID("b"), at: start.addingTimeInterval(hour + 10))
        visits.heard(PostID("a"), at: start.addingTimeInterval(hour + 20))
        visits.left(region: nil, at: start.addingTimeInterval(hour + 60))
        let third = visits.begin(at: start.addingTimeInterval(2 * hour))
        #expect(Set(third.recentlyHeard.keys) == [PostID("a"), PostID("b")])
        #expect(third.recentlyHeard[PostID("a")] == start.addingTimeInterval(hour + 20))
        // A visit that hears nothing: the second's posts are still among
        // the last two visits', the first's are not.
        visits.left(region: nil, at: start.addingTimeInterval(2 * hour + 60))
        let fourth = visits.begin(at: start.addingTimeInterval(3 * hour))
        #expect(Set(fourth.recentlyHeard.keys) == [PostID("a"), PostID("b")])
        visits.left(region: nil, at: start.addingTimeInterval(3 * hour + 60))
        #expect(visits.begin(at: start.addingTimeInterval(4 * hour)).recentlyHeard.isEmpty)
    }

    /// The faces seen at the previous visit, with their likes then, and
    /// only that visit's.
    @Test func theOpeningKnowsTheFacesSeenAtThePreviousVisit() {
        let visits = store()
        _ = visits.begin(at: start)
        visits.saw([PostID("a"): 10, PostID("b"): 3])
        visits.saw([PostID("a"): 12])
        let second = visits.begin(at: start.addingTimeInterval(hour))
        #expect(second.seenLastVisit == [PostID("a"): 12, PostID("b"): 3])
        visits.saw([PostID("c"): 1])
        #expect(visits.begin(at: start.addingTimeInterval(2 * hour)).seenLastVisit == [PostID("c"): 1])
    }

    /// Away is measured from the map's last moment with the viewer; the
    /// region left is read back.
    @Test func awayRunsFromTheMapsLastMomentAndTheRegionLeftIsKept() {
        let visits = store()
        #expect(visits.away(at: start) == nil)
        #expect(visits.begin(at: start).away == nil)
        let paris = MapRegion(
            center: CLLocationCoordinate2D(latitude: 48.85, longitude: 2.35),
            span: MapSpan(latitudeDelta: 0.2, longitudeDelta: 0.3)
        )
        visits.left(region: paris, at: start.addingTimeInterval(600))
        let away = visits.away(at: start.addingTimeInterval(600 + 40 * 60)) ?? 0
        #expect(abs(away - 40 * 60) < 1e-3)
        let next = visits.begin(at: start.addingTimeInterval(600 + 7 * hour))
        #expect(abs((next.away ?? 0) - 7 * hour) < 1e-3)
        #expect(next.leftRegion == paris)
        // Read again from the defaults: kept across launches.
        let relaunched = store()
        #expect(abs(relaunched.away(at: start.addingTimeInterval(600 + 7 * hour)) ?? 1) < 1e-3)
    }

    /// The viewer known only after the map opened: the visit begun under
    /// the earlier key moves to theirs, its opening read from their visits,
    /// and what it hears is theirs.
    @Test func aVisitBegunBeforeTheViewerIsKnownIsReopenedUnderTheirs() {
        let scope = StorageScope(owner: .member(account: "acc", profile: "pro"))
        let member = MapVisits(defaults: defaults, scope: scope)
        _ = member.begin(at: start)
        member.heard(PostID("theirs"), at: start.addingTimeInterval(10))
        member.left(region: nil, at: start.addingTimeInterval(60))
        scope.owner = .unscoped
        let visits = MapVisits(defaults: defaults, scope: scope)
        #expect(visits.begin(at: start.addingTimeInterval(hour)).recentlyHeard.isEmpty)
        #expect(visits.reopen() == nil, "the key has not changed")
        scope.owner = .member(account: "acc", profile: "pro")
        let reopened = visits.reopen()
        #expect(reopened.map { Set($0.recentlyHeard.keys) } == [PostID("theirs")])
        visits.heard(PostID("now"))
        visits.left(region: nil, at: start.addingTimeInterval(2 * hour))
        let next = visits.begin(at: start.addingTimeInterval(3 * hour))
        #expect(Set(next.recentlyHeard.keys) == [PostID("theirs"), PostID("now")])
        // The earlier key keeps no trace of the visit.
        scope.owner = .unscoped
        #expect(MapVisits(defaults: defaults, scope: scope).away(at: start) == nil)
    }
}

/// The opening's rules (`MapVisitOpening`), pure.
struct MapVisitOpeningRulesTests {
    private func opening(
        seen: [PostID: Int64] = [:], away: TimeInterval? = hour, left: MapRegion? = nil
    ) -> MapVisitOpening {
        MapVisitOpening(recentlyHeard: [:], seenLastVisit: seen, away: away, leftRegion: left)
    }

    // MARK: - Size tiers

    /// A face seen at the previous visit is one tier smaller, the medium;
    /// one not seen is the large face.
    @Test func aFaceSeenLastVisitStepsDownOneTier() {
        let visit = opening(seen: [PostID("seen"): 40])
        #expect(visit.ceiling(for: PostID("seen"), likes: 40) == .medium)
        #expect(visit.ceiling(for: PostID("other"), likes: 40) == .large)
    }

    /// A new like wave since the last visit gives the face its size back.
    @Test func aLikeWaveRestoresTheSize() {
        let visit = opening(seen: [PostID("seen"): 40])
        #expect(visit.ceiling(for: PostID("seen"), likes: 49) == .medium)
        #expect(visit.ceiling(for: PostID("seen"), likes: 50) == .large)
        // A small count needs the minimum; a large one its share.
        #expect(!MapVisitOpening.isLikeWave(from: 2, to: 11))
        #expect(MapVisitOpening.isLikeWave(from: 2, to: 12))
        #expect(!MapVisitOpening.isLikeWave(from: 1_000, to: 1_199))
        #expect(MapVisitOpening.isLikeWave(from: 1_000, to: 1_200))
    }

    // MARK: - Where the map opens

    private let left = MapRegion(
        center: CLLocationCoordinate2D(latitude: 45.76, longitude: 4.83),
        span: MapSpan(latitudeDelta: 0.5, longitudeDelta: 0.5)
    )
    private let neighbourhood = MapSpan(latitudeDelta: 0.09, longitudeDelta: 0.09)
    private let here = CLLocationCoordinate2D(latitude: 48.85, longitude: 2.35)

    @Test func underSixHoursTheMapOpensWhereItWasLeft() {
        let visit = opening(away: 6 * hour - 1, left: left)
        #expect(!visit.opensOnOwnArea)
        #expect(visit.region(here: here, neighbourhood: neighbourhood) == left)
    }

    @Test func afterSixHoursTheMapOpensOnTheViewersAreaAtNeighbourhoodZoom() {
        let visit = opening(away: 6 * hour, left: left)
        #expect(visit.opensOnOwnArea)
        #expect(visit.region(here: here, neighbourhood: neighbourhood) == MapRegion(center: here, span: neighbourhood))
        // No place known (location not allowed): where they last were.
        #expect(visit.region(here: nil, neighbourhood: neighbourhood)
            == MapRegion(center: left.center, span: neighbourhood))
    }

    /// Back within half an hour: the same visit; later, a new one.
    @Test func aReturnAfterHalfAnHourIsANewVisit() {
        #expect(!MapVisitOpening.startsNewVisit(away: 29 * 60))
        #expect(MapVisitOpening.startsNewVisit(away: 30 * 60))
        #expect(MapVisitOpening.startsNewVisit(away: nil))
    }

    /// A viewer known late moves the map only to somewhere else.
    @Test func aRegionMovesOnlyWhenItIsElsewhere() {
        let near = MapRegion(
            center: CLLocationCoordinate2D(latitude: left.center.latitude + 0.01, longitude: left.center.longitude),
            span: left.span
        )
        #expect(!MapVisitOpening.moves(from: left, to: near))
        #expect(!MapVisitOpening.moves(from: left, to: left))
        #expect(MapVisitOpening.moves(from: left, to: MapRegion(center: here, span: left.span)))
        #expect(MapVisitOpening.moves(from: left, to: MapRegion(center: left.center, span: neighbourhood)))
        // The map's own region is the screen's shape: a taller one, as wide.
        let tall = MapRegion(center: left.center, span: MapSpan(latitudeDelta: 1.1, longitudeDelta: 0.5))
        #expect(!MapVisitOpening.moves(from: tall, to: left))
    }

    @Test func theFirstVisitOpensOnTheDefault() {
        #expect(opening(away: nil).region(here: here, neighbourhood: neighbourhood) == nil)
    }
}

/// The opening's heard post and top three (#2938 with #2939's pick): the
/// posts heard in the last two visits stay out while others are in view.
struct MapVisitOpeningPickTests {
    let viewport = CGRect(x: 0, y: 0, width: 400, height: 800)
    let now = Date(timeIntervalSince1970: 2_000_000)

    private func spot(_ id: String, _ x: CGFloat, _ y: CGFloat, likes: Double) -> PlacementTopThree.Candidate {
        PlacementTopThree.Candidate(
            id: id, priority: PlacementPriority(rank: .rest, score: likes), centre: CGPoint(x: x, y: y)
        )
    }

    private var field: [PlacementTopThree.Candidate] {
        [
            spot("a", 100, 100, likes: 900), spot("b", 300, 300, likes: 800), spot("c", 100, 500, likes: 700),
            spot("d", 300, 700, likes: 600), spot("e", 200, 400, likes: 500),
        ]
    }

    /// Open, hear a post, leave, come back: another post is heard and the
    /// three differ.
    @Test func theOpeningSkipsThePostsHeardInTheLastTwoVisits() {
        let before = PlacementTopThree.pick(field, viewport: viewport, current: [], weighting: .flat)
        #expect(before == ["a", "b", "c"])
        let heard = ["a": now.addingTimeInterval(-hour), "b": now.addingTimeInterval(-2 * hour)]
        let after = PlacementTopThree.pick(field, viewport: viewport, current: before, weighting: .flat, heard: heard)
        #expect(after.first != "a" && after.first != "b", "the heard post repeats: \(after)")
        #expect(after == ["c", "d", "e"])
    }

    /// With too few others in view, heard posts fill the three after them;
    /// every candidate heard, the least recently heard leads.
    @Test func theLeastRecentlyHeardLeadsWhenEveryCandidateWasHeard() {
        let heard = [
            "a": now.addingTimeInterval(-hour), "b": now.addingTimeInterval(-5 * hour),
            "c": now.addingTimeInterval(-3 * hour), "d": now.addingTimeInterval(-2 * hour),
        ]
        let picked = PlacementTopThree.pick(field, viewport: viewport, current: [], weighting: .flat, heard: heard)
        #expect(picked == ["e", "b", "c"])
        let all = heard.merging(["e": now.addingTimeInterval(-4 * hour)]) { first, _ in first }
        let lead = PlacementTopThree.pick(field, viewport: viewport, current: [], weighting: .flat, heard: all).first
        #expect(lead == "b")
    }

    /// The hold never puts a heard member back over one that was not.
    @Test func theHoldNeverBringsAHeardMemberBack() {
        let current = ["a", "c"]
        let candidates = [spot("a", 100, 100, likes: 100), spot("c", 300, 600, likes: 95)]
        let heard = ["a": now]
        let picked = PlacementTopThree.pick(candidates, viewport: viewport, current: current, heard: heard)
        #expect(picked == ["c", "a"])
    }
}

/// A face's ceiling in the placement and on the faces (#2938).
struct MapVisitCeilingTests {
    private static let region = MapRect(x: -1000, y: -1000, width: 2000, height: 2000)

    private static func layout(_ candidates: [PlacementCandidate], topIDs: [String] = []) -> PlacementLayout {
        PlacementEngine.layout(PlacementSnapshot(
            index: PlacementIndex(candidates), region: region,
            projection: .mercator(origin: MapPoint(x: 0, y: 0), pointsPerMapPoint: 1), topIDs: topIDs
        ))
    }

    /// Alone on the map, a face takes its ceiling, never larger; one of the
    /// three takes its rank's size whatever its ceiling.
    private static func face(_ id: String, x: Double, ceiling: PlacementTier) -> PlacementCandidate {
        var candidate = PlacementCandidate(
            id: id, anchor: MapPoint(x: x, y: 0), priority: PlacementPriority(rank: .rest)
        )
        candidate.ceiling = ceiling
        return candidate
    }

    @Test func aFaceIsPlacedAtItsCeilingAndTheThreeAtTheirRanks() {
        let seen = Self.face("seen", x: 0, ceiling: .medium)
        let other = Self.face("other", x: -400, ceiling: .large)
        let layout = Self.layout([seen, other])
        let tiers = Dictionary(uniqueKeysWithValues: layout.entries.map { ($0.id, $0.tier) })
        #expect(tiers == ["seen": .medium, "other": .large])
        let topped = Self.layout([seen, other], topIDs: ["seen"])
        #expect(topped.entries.first { $0.id == "seen" }?.tier == .topFirst)
    }

    /// Size means importance only (the owner, 2026-12-16, point 5 of #2938
    /// removed): posts of today, of two days and of a week, alone on the map,
    /// all take the large face — and seen at the previous visit, all the
    /// medium. Their dates rank them (a recent post's class), never size them.
    @Test func aFacesSizeNeverDependsOnItsPostsAge() {
        let nowMs: Int64 = 2_000_000_000_000
        let hourMs: Int64 = 3_600_000
        let ages: [String: Int64] = ["today": 2 * hourMs, "twoDays": 50 * hourMs, "aWeek": 7 * 24 * hourMs]
        let unseen = MapVisitOpening(recentlyHeard: [:], seenLastVisit: [:], away: hour, leftRegion: nil)
        let seen = MapVisitOpening(
            recentlyHeard: [:], seenLastVisit: Dictionary(uniqueKeysWithValues: ages.keys.map { (PostID($0), 10) }),
            away: hour, leftRegion: nil
        )
        for (visit, expected) in [(unseen, PlacementTier.large), (seen, .medium)] {
            let candidates = ages.keys.sorted().enumerated().map { index, id in
                var candidate = PlacementCandidate(
                    id: id, anchor: MapPoint(x: Double(index) * 400 - 400, y: 0),
                    priority: .of(isFriend: false, publishedAtMs: nowMs - (ages[id] ?? 0), likeCount: 10, nowMs: nowMs)
                )
                candidate.ceiling = visit.ceiling(for: PostID(id), likes: 10)
                return candidate
            }
            let tiers = Self.layout(candidates).entries.map(\.tier)
            #expect(tiers.count == ages.count)
            #expect(Set(tiers) == [expected], "sized by age: \(tiers)")
        }
    }

    /// A face drawn on screen keeps its size for the visit; a dot or a face
    /// not drawn yet takes the ceiling; the opening sets every face's.
    @Test func aFaceOnScreenNeverResizesForTheCeilingDuringAVisit() {
        var model = MapFacesModel()
        let coordinate = CLLocationCoordinate2D(latitude: 48.85, longitude: 2.35)
        model.upsert(id: "new", coordinate: coordinate, priority: PlacementPriority(rank: .rest), isLocked: false)
        let undrawn = model.setCeiling(.medium, for: "new", atOpening: false)
        #expect(undrawn, "not drawn yet")
        model.upsert(id: "shown", coordinate: coordinate, priority: PlacementPriority(rank: .rest), isLocked: false)
        model.setPicture(cell: 1, for: "shown", at: 0)
        model.apply(PlacementLayout(
            entries: [PlacementEntry(id: "shown", tier: .large, offset: .zero)],
            region: Self.region, considered: 1
        ), at: 0)
        model.step(at: 4)
        let resized = model.setCeiling(.medium, for: "shown", atOpening: false)
        #expect(!resized, "a face on screen resized")
        #expect(model.records["shown"]?.ceiling == .large)
        let opened = model.setCeiling(.medium, for: "shown", atOpening: true)
        #expect(opened)
        #expect(model.records["shown"]?.ceiling == .medium)
    }
}
