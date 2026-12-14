import CoreLocation
import CoreModels
import CoreStorage
import Foundation
import Testing
@testable import Maps

// "Next" in the reader (#2926, `-map-mvp`): the trail's order, its rings and
// when it leaves one early, its variety rules, a minor's end; the seen store.

struct MapReaderTrailTests {
    /// Ring 0: a 100 × 100 square around (1000, 1000).
    let start = MapRect(x: 950, y: 950, width: 100, height: 100)

    func post(
        _ id: String, by author: String?, _ kind: MapPin.Kind = .photo, score: Double = 0, unseen: Bool = true,
        watched: Bool = false, at point: MapPoint = MapPoint(x: 1000, y: 1000), city: String? = nil
    ) -> MapReaderTrail.Candidate {
        MapReaderTrail.Candidate(
            id: PostID(id), author: author.map { ProfileID($0) }, kind: kind, score: score, isUnseen: unseen,
            watchedRecently: watched, point: point, city: city
        )
    }

    func trail(
        opened: MapReaderTrail.Candidate? = nil, hidden: [MapReaderTrail.Candidate] = [],
        around: [MapReaderTrail.Candidate], limits: MapReaderTrail.Limits = .adult
    ) -> MapReaderTrail {
        MapReaderTrail(opened: opened ?? post("o", by: "a"), hidden: hidden, around: around, start: start,
                       limits: limits)
    }

    /// Open a map post and swipe up five times: five different posts from
    /// around it, no author twice within 5.
    @Test func fiveNextsAreFiveDifferentPostsNoAuthorTwiceWithinFive() {
        let authors = ["a", "b", "c", "d", "e", "f"]
        let around = (0..<18).map { post("n\($0)", by: authors[$0 % 6], score: Double(100 - $0)) }
        var trail = trail(around: around)
        let next = (0..<5).flatMap { _ in trail.next(count: 1) }
        #expect(next.count == 5 && Set(next).count == 5)
        let served = trail.served.compactMap(\.author)
        for index in served.indices {
            let window = served[max(0, index - 4)...index]
            #expect(Set(window).count == window.count, "an author twice within 5 at \(index)")
        }
    }

    /// The face's hidden posts come first (the aimed tap wins over the
    /// order), then the unseen, then the best scored.
    @Test func theHiddenComeFirstThenTheUnseenThenTheScore() {
        let hidden = [post("h1", by: "a", .video), post("h2", by: "a")]
        let around = [
            post("seen-top", by: "d", score: 1_000, unseen: false), post("new-low", by: "e", .video, score: 1),
            post("new-high", by: "f", score: 50)
        ]
        var trail = trail(hidden: hidden, around: around)
        #expect(trail.served.map(\.id.rawValue) == ["o", "h1", "h2"])
        #expect(trail.next(count: 5).map(\.rawValue) == ["new-high", "new-low", "seen-top"])
    }

    /// At most two of a kind in a row, softly; never a post watched in the
    /// last day; never the other kind of page (#1421).
    @Test func noThirdOfAKindNoWatchedPostNoOtherKindOfPage() {
        let around = [
            post("v1", by: "b", .video, score: 9), post("v2", by: "c", .video, score: 8),
            post("p1", by: "d", .photo, score: 1), post("w", by: "e", .photo, score: 99, watched: true),
            post("t", by: "f", .text, score: 50)
        ]
        var trail = trail(opened: post("o", by: "a", .video), around: around)
        #expect(trail.next(count: 5).map(\.rawValue) == ["v1", "p1", "v2"])
    }

    /// Posts of one kind still fill the trail: the kind rule gives way.
    @Test func postsOfOneKindStillCome() {
        let around = (0..<6).map { post("p\($0)", by: "x\($0)", score: Double(10 - $0)) }
        var trail = trail(around: around)
        #expect(trail.next(count: 6).count == 6)
    }

    /// The ring ran dry: nothing more from it, and the next ring opens on
    /// the posts of its band only — inside its box, outside the last one's.
    @Test func whenTheAreaRunsDryTheNextRingOpensOnItsBand() {
        var trail = trail(around: [post("near", by: "b")])
        #expect(trail.next(count: 3).map(\.rawValue) == ["near"])
        #expect(trail.next(count: 3).isEmpty && trail.canWiden)
        let ring1 = MapReaderTrail.box(ring: 1, around: start)
        #expect(ring1 == MapRect(x: 850, y: 850, width: 300, height: 300))
        trail.widen(with: [
            post("inner", by: "c", at: MapPoint(x: 1000, y: 1000)),
            post("band", by: "d", at: MapPoint(x: 1100, y: 1000)),
            post("far", by: "e", at: MapPoint(x: 1300, y: 1000))
        ])
        #expect(trail.ring == 1)
        #expect(trail.next(count: 3).map(\.rawValue) == ["band"])
    }

    /// Never more than one ring at a time: 1, 3, 5, 7 times the first, then
    /// doubling past the city.
    @Test func theRingsGrowOneAtATime() {
        #expect((0...5).map(MapReaderTrail.scale) == [1, 3, 5, 7, 14, 28])
    }

    /// It moves on early: the ring's last 3 posts each under 60 % of the
    /// session's average…
    @Test func threeWeakPostsInARowLeaveTheRing() {
        let opened = post("o", by: "a", score: 100)
        let around = [
            post("w1", by: "b", score: 10), post("w2", by: "c", score: 9), post("w3", by: "d", score: 8),
            post("w4", by: "e", score: 7)
        ]
        var trail = trail(opened: opened, around: around)
        #expect(trail.next(count: 5).map(\.rawValue) == ["w1", "w2", "w3"])
        #expect(trail.leavesRingEarly)
        #expect(trail.next(count: 5).isEmpty)
    }

    /// …or two in a row already seen.
    @Test func twoSeenInARowLeaveTheRing() {
        let around = [
            post("new", by: "b", score: 5), post("s1", by: "c", score: 4, unseen: false),
            post("s2", by: "d", score: 3, unseen: false), post("s3", by: "e", score: 2, unseen: false)
        ]
        var trail = trail(opened: post("o", by: "a", score: 5), around: around)
        #expect(trail.next(count: 5).map(\.rawValue) == ["new", "s1", "s2"])
        #expect(trail.next(count: 5).isEmpty)
    }

    /// 13–17: two rings past the first at most, never out of the opened
    /// post's city; then it ends.
    @Test func aMinorsTrailEndsInTheCityWithinTwoRings() {
        let opened = post("o", by: "a", city: "Paris")
        var trail = trail(opened: opened, around: [], limits: .minor)
        #expect(trail.canWiden)
        trail.widen(with: [
            post("paris", by: "b", at: MapPoint(x: 1100, y: 1000), city: "Paris"),
            post("lyon", by: "c", at: MapPoint(x: 1100, y: 1010), city: "Lyon")
        ])
        #expect(trail.next(count: 3).map(\.rawValue) == ["paris"])
        trail.widen(with: [])
        #expect(trail.ring == 2 && !trail.canWiden)
        #expect(MapReaderTrail.Limits.adult.lastRing > MapReaderTrail.Limits.minor.lastRing)
    }

    /// The visible map plus half a screen.
    @Test func theFirstRingIsTheViewPlusHalfAScreen() {
        let area = MapReaderTrail.area(around: MapRect(x: 100, y: 100, width: 40, height: 80))
        #expect(area == MapRect(x: 90, y: 80, width: 60, height: 120))
    }

    /// A ring's box asks the tiles as a viewport around its centre.
    @MainActor
    @Test func aRingsBoxAsksTheTilesAroundItsCentre() {
        let paris = MapPoint(CLLocationCoordinate2DMake(48.8566, 2.3522))
        let box = MapRect(x: paris.x - 500, y: paris.y - 500, width: 1000, height: 1000)
        let viewport = MapsViewController.viewport(of: box)
        #expect(abs((viewport.swLng + viewport.neLng) / 2 - 2.3522) < 1e-6)
        #expect(viewport.swLat < 48.8566 && viewport.neLat > 48.8566)
    }
}

struct MapSeenPostsTests {
    let defaults = UserDefaults(suiteName: "MapSeenPostsTests-\(UUID().uuidString)")!

    @Test func heardIsSeenAndWatchedStaysOutForADay() {
        let store = MapSeenPosts(defaults: defaults, scope: StorageScope())
        let now = Date(timeIntervalSince1970: 1_000_000)
        store.markSeen(PostID("heard"), at: now)
        store.markWatched(PostID("read"), at: now)
        #expect(store.isSeen(PostID("heard")) && store.isSeen(PostID("read")))
        #expect(!store.isSeen(PostID("other")))
        #expect(!store.wasWatched(PostID("heard"), now: now))
        #expect(store.wasWatched(PostID("read"), now: now.addingTimeInterval(3_600)))
        #expect(!store.wasWatched(PostID("read"), now: now.addingTimeInterval(25 * 3_600)))
    }
}
