import CoreGraphics
import CoreLocation
import CoreModels
import CoreStorage
import Foundation
import Testing
@testable import Maps

// A new window every visit (#2938): the opening never repeats the last two
// visits' heard posts, and a long absence opens on the viewer's own area —
// all decided once, at the opening. Neither a post's age nor having been
// seen before sizes its face (the owner, 2026-12-16).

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

/// A launch knows the account before its profile (#3196).
struct MapVisitsAtLaunchTests {
    let defaults = UserDefaults(suiteName: "MapVisitsAtLaunchTests-\(UUID().uuidString)")!
    let start = Date(timeIntervalSince1970: 1_000_000)
    let lyon = MapRegion(
        center: CLLocationCoordinate2D(latitude: 45.76, longitude: 4.83),
        span: MapSpan(latitudeDelta: 0.5, longitudeDelta: 0.5)
    )

    private func leave(_ region: MapRegion, account: String, profile: String) {
        let scope = StorageScope(owner: .member(account: account, profile: profile))
        let visits = MapVisits(defaults: defaults, scope: scope)
        _ = visits.begin(at: start)
        visits.left(region: region, at: start.addingTimeInterval(60))
    }

    /// The map opens at once where the account's profile left it, and the
    /// profile coming in changes nothing of it.
    @Test func theMapOpensWhereItWasLeftBeforeTheProfileIsKnown() {
        leave(lyon, account: "acc", profile: "pro")
        let scope = StorageScope(owner: .member(account: "acc", profile: nil))
        let visits = MapVisits(defaults: defaults, scope: scope)
        #expect(visits.begin(at: start.addingTimeInterval(hour)).leftRegion == lyon)
        scope.owner = .member(account: "acc", profile: "pro")
        #expect(visits.reopen()?.leftRegion == lyon)
        // One visit, the profile's: what it leaves is the next launch's.
        visits.left(region: nil, at: start.addingTimeInterval(hour + 60))
        #expect(visits.away(at: start.addingTimeInterval(hour + 90)) == 30)
    }

    /// An older launch whose profile never came left a visit under the
    /// account's key: the profile's own is the later one (seen on the
    /// simulator).
    @Test func anOldLaunchWithoutAProfileIsNotWhereItOpens() {
        let scope = StorageScope(owner: .member(account: "acc", profile: nil))
        let old = MapVisits(defaults: defaults, scope: scope)
        _ = old.begin(at: start.addingTimeInterval(-hour))
        old.left(region: nil, at: start.addingTimeInterval(-hour))
        leave(lyon, account: "acc", profile: "pro")
        let visits = MapVisits(defaults: defaults, scope: scope)
        #expect(visits.begin(at: start.addingTimeInterval(hour)).leftRegion == lyon)
    }

    /// Another account never opens there, nor does a profile that is known
    /// and has no visit of its own.
    @Test func nobodyElseOpensThere() {
        leave(lyon, account: "acc", profile: "pro")
        for owner: StorageScope.Owner in [
            .member(account: "other", profile: nil), .member(account: "acc", profile: "new"), .guest, .unscoped,
        ] {
            let visits = MapVisits(defaults: defaults, scope: StorageScope(owner: owner))
            #expect(visits.begin(at: start.addingTimeInterval(hour)).leftRegion == nil, "\(owner)")
        }
    }
}

/// The opening's rules (`MapVisitOpening`), pure.
struct MapVisitOpeningRulesTests {
    private func opening(away: TimeInterval? = hour, left: MapRegion? = nil) -> MapVisitOpening {
        MapVisitOpening(recentlyHeard: [:], away: away, leftRegion: left)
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

/// A face's size means importance only (#2938, the owner, 2026-12-16:
/// points 4 and 5 removed): neither its post's age nor having been on screen
/// at the previous visit sizes it.
struct MapVisitFaceSizeTests {
    private static let region = MapRect(x: -1000, y: -1000, width: 2000, height: 2000)
    let defaults = UserDefaults(suiteName: "MapVisitFaceSizeTests-\(UUID().uuidString)")!

    /// Posts of today, of two days and of a week, alone on the map: all take
    /// the large face — their dates rank them (a recent post's class), never
    /// size them. A visit that showed and heard them all hands the next
    /// opening only what it heard, for the three: nothing a face's size reads.
    @Test func aFacesSizeDependsNeitherOnItsAgeNorOnHavingBeenSeen() {
        let nowMs: Int64 = 2_000_000_000_000
        let hourMs: Int64 = 3_600_000
        let ages: [String: Int64] = ["today": 2 * hourMs, "twoDays": 50 * hourMs, "aWeek": 7 * 24 * hourMs]
        let candidates = ages.keys.sorted().enumerated().map { index, id in
            PlacementCandidate(
                id: id, anchor: MapPoint(x: Double(index) * 400 - 400, y: 0),
                priority: .of(isFriend: false, publishedAtMs: nowMs - (ages[id] ?? 0), likeCount: 10, nowMs: nowMs)
            )
        }
        let tiers = PlacementEngine.layout(PlacementSnapshot(
            index: PlacementIndex(candidates), region: Self.region,
            projection: .mercator(origin: MapPoint(x: 0, y: 0), pointsPerMapPoint: 1)
        )).entries.map(\.tier)
        #expect(tiers.count == ages.count)
        #expect(Set(tiers) == [.large], "sized by age: \(tiers)")

        let visits = MapVisits(defaults: defaults, scope: StorageScope())
        let start = Date(timeIntervalSince1970: 1_000_000)
        _ = visits.begin(at: start)
        for id in ages.keys { visits.heard(PostID(id), at: start.addingTimeInterval(10)) }
        visits.left(region: nil, at: start.addingTimeInterval(60))
        let next = visits.begin(at: start.addingTimeInterval(hour))
        let heardAt = start.addingTimeInterval(10)
        #expect(next == MapVisitOpening(
            recentlyHeard: Dictionary(uniqueKeysWithValues: ages.keys.map { (PostID($0), heardAt) }),
            away: hour - 60, leftRegion: nil
        ))
    }
}
