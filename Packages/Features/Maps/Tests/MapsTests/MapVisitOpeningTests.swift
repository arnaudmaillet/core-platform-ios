import CoreGraphics
import CoreLocation
import CoreModels
import CoreStorage
import Foundation
import Testing
@testable import Maps

// A new window every visit (#2938): the opening never repeats the last two
// visits, faces seen last time step down a tier, age shows by size, and a
// long absence opens on the viewer's own area — all decided once, at the
// opening.

private let hour: TimeInterval = 3600
private let day: TimeInterval = 24 * hour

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

    @Test func aPostsDateIsKeptOnceLearned() {
        let visits = store()
        let published = start.addingTimeInterval(-2 * day)
        visits.learn([PostID("a"): published])
        #expect(store().publishedAt(PostID("a")) == published)
        #expect(visits.publishedAt(PostID("b")) == nil)
    }
}

/// The opening's rules (`MapVisitOpening`), pure.
struct MapVisitOpeningRulesTests {
    let now = Date(timeIntervalSince1970: 2_000_000)

    private func opening(
        seen: [PostID: Int64] = [:], away: TimeInterval? = hour, left: MapRegion? = nil
    ) -> MapVisitOpening {
        MapVisitOpening(openedAt: now, recentlyHeard: [:], seenLastVisit: seen, away: away, leftRegion: left)
    }

    // MARK: - Size tiers

    @Test func ageShowsBySize() {
        #expect(MapVisitOpening.ageTier(age: 2 * hour) == .large)
        #expect(MapVisitOpening.ageTier(age: day + 1) == .medium)
        #expect(MapVisitOpening.ageTier(age: 3 * day - 1) == .medium)
        #expect(MapVisitOpening.ageTier(age: 3 * day) == .small)
        #expect(MapVisitOpening.ageTier(age: 30 * day) == .small, "never hidden for age alone")
        #expect(MapVisitOpening.ageTier(age: nil) == .large)
        #expect(MapVisitOpening.ageTier(age: -hour) == .large)
        let visit = opening()
        #expect(visit.ceiling(for: PostID("a"), publishedAt: now.addingTimeInterval(-2 * day), likes: 0) == .medium)
    }

    /// A face seen at the previous visit is one tier smaller; an old one
    /// seen again is the small face, never a dot.
    @Test func aFaceSeenLastVisitStepsDownOneTier() {
        let visit = opening(seen: [PostID("seen"): 40])
        let today = now.addingTimeInterval(-hour)
        #expect(visit.ceiling(for: PostID("seen"), publishedAt: today, likes: 40) == .medium)
        #expect(visit.ceiling(for: PostID("other"), publishedAt: today, likes: 40) == .large)
        let twoDays = now.addingTimeInterval(-2 * day)
        #expect(visit.ceiling(for: PostID("seen"), publishedAt: twoDays, likes: 40) == .small)
        let old = now.addingTimeInterval(-10 * day)
        #expect(visit.ceiling(for: PostID("seen"), publishedAt: old, likes: 40) == .small)
    }

    /// A new like wave since the last visit gives the face its size back.
    @Test func aLikeWaveRestoresTheSize() {
        let visit = opening(seen: [PostID("seen"): 40])
        let today = now.addingTimeInterval(-hour)
        #expect(visit.ceiling(for: PostID("seen"), publishedAt: today, likes: 49) == .medium)
        #expect(visit.ceiling(for: PostID("seen"), publishedAt: today, likes: 50) == .large)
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
        let old = Self.face("old", x: 400, ceiling: .small)
        let fresh = Self.face("fresh", x: -400, ceiling: .large)
        let layout = Self.layout([seen, old, fresh])
        let tiers = Dictionary(uniqueKeysWithValues: layout.entries.map { ($0.id, $0.tier) })
        #expect(tiers == ["seen": .medium, "old": .small, "fresh": .large])
        let topped = Self.layout([seen, old, fresh], topIDs: ["old"])
        #expect(topped.entries.first { $0.id == "old" }?.tier == .topFirst)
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
        let resized = model.setCeiling(.small, for: "shown", atOpening: false)
        #expect(!resized, "a face on screen resized")
        #expect(model.records["shown"]?.ceiling == .large)
        let opened = model.setCeiling(.small, for: "shown", atOpening: true)
        #expect(opened)
        #expect(model.records["shown"]?.ceiling == .small)
    }
}

/// Every visit sizes its faces by their age before they show (#2938, the
/// owner, 2026-12-16): the dates come with the posts' authors, a moment after
/// the pins — at an install's first visit none was known yet, its faces
/// showed at full size and could not shrink, where later visits (the dates
/// kept) showed the ages.
struct MapVisitAgeWaitTests {
    private static let region = MapRect(x: -1000, y: -1000, width: 2000, height: 2000)

    private static func laid(_ id: String, _ tier: PlacementTier) -> PlacementLayout {
        PlacementLayout(entries: [PlacementEntry(id: id, tier: tier, offset: .zero)], region: region, considered: 1)
    }

    /// The first visit: a face whose age is not known waits as a dot, its
    /// picture there; its age lands (two days old) and it first shows one
    /// tier smaller — never at full size first.
    @Test func theFirstVisitsFacesTakeTheirAgeBeforeTheyShow() {
        var model = MapFacesModel()
        let coordinate = CLLocationCoordinate2D(latitude: 48.85, longitude: 2.35)
        model.upsert(id: "new", coordinate: coordinate, priority: PlacementPriority(rank: .rest), isLocked: false)
        model.setPicture(cell: 1, for: "new", at: 0)
        model.setCeiling(.large, awaitsAge: true, for: "new", atOpening: false)
        model.apply(Self.laid("new", .large), at: 0)
        model.step(at: 4)
        #expect((model.records["new"]?.current.dot ?? 0) > 0.999, "shown before its age was known")

        let aged = model.setCeiling(.medium, awaitsAge: false, for: "new", atOpening: false)
        #expect(aged, "the age that landed was refused")
        model.apply(Self.laid("new", .medium), at: 4)
        model.step(at: 8)
        #expect((model.records["new"]?.current.dot ?? 1) < 0.001)
        #expect(model.records["new"]?.ceiling == .medium)
    }

    /// A face on screen never turns back into a dot to wait; one of the
    /// three shows whatever its age: its size is its rank's.
    @Test func aShownFaceNeverWaitsAndTheThreeNeverDo() {
        var model = MapFacesModel()
        let coordinate = CLLocationCoordinate2D(latitude: 48.85, longitude: 2.35)
        for id in ["shown", "top"] {
            model.upsert(id: id, coordinate: coordinate, priority: PlacementPriority(rank: .rest), isLocked: false)
            model.setPicture(cell: 1, for: id, at: 0)
        }
        model.apply(Self.laid("shown", .large), at: 0)
        model.step(at: 4)
        model.setCeiling(.large, awaitsAge: true, for: "shown", atOpening: true)
        #expect(model.records["shown"]?.awaitsAge == false)
        model.setCeiling(.large, awaitsAge: true, for: "top", atOpening: false)
        model.apply(Self.laid("top", .topFirst), at: 4)
        model.step(at: 8)
        #expect((model.records["top"]?.current.dot ?? 1) < 0.001)
    }

    /// A face waits while its post's author is not known, at most `limit`;
    /// known, never; the next wait's end is when the earliest runs out.
    @Test func aFaceWaitsForItsAgeAtMostTheLimit() {
        var wait = MapVisitAgeWait()
        let limit = MapVisitAgeWait.limit
        let first = wait.waits(PostID("a"), known: false, now: 10)
        let second = wait.waits(PostID("b"), known: false, now: 11)
        #expect(first && second)
        #expect(wait.nextEnd(after: 11) == 10 + limit)
        let halfway = wait.waits(PostID("a"), known: false, now: 10 + limit / 2)
        #expect(halfway)
        let past = wait.waits(PostID("a"), known: false, now: 10 + limit)
        #expect(!past, "past the limit: full size")
        #expect(wait.nextEnd(after: 10 + limit) == 11 + limit)
        let known = wait.waits(PostID("b"), known: true, now: 11.1)
        #expect(!known, "known: its age decides at once")
        #expect(wait.nextEnd(after: 11 + limit) == nil)
    }
}
