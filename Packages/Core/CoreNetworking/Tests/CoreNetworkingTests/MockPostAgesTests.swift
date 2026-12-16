@testable import CoreNetworkingMocks
import Foundation
import Testing

/// The mock's posts are dated over the last week (#2938, the owner,
/// 2026-12-16): some from today, some from the last three days, some older —
/// where a fixed 2026 epoch had made every post months old.
struct MockPostAgesTests {
    private static let hour: Int64 = 3_600_000
    private static let day: Int64 = 24 * hour

    private let world = MockSocialDataset(seedsWorld: true)

    /// Each seeded post's age at the launch the dataset measures from;
    /// the arrivals, ahead of the clock on purpose, left out.
    private func agesOf(_ posts: [MockSocialDataset.PostRecord]) -> [Int64] {
        posts.map { MockSocialDataset.launchMS - $0.publishedAtMS }.filter { $0 >= 0 }
    }

    /// The seed's three bands: under a day, one to three days, older.
    private static func bands(_ ages: [Int64]) -> (today: Int, recent: Int, older: Int) {
        (ages.filter { $0 < day }.count,
         ages.filter { $0 >= day && $0 < 3 * day }.count,
         ages.filter { $0 >= 3 * day }.count)
    }

    /// Where the map opens (Paris) has posts of every band, several each,
    /// and nothing older than a week.
    @Test func theMapAroundParisShowsAMixOfAges() {
        let paris = Set(MockGeoDiscoveryService(dataset: world).placements().filter {
            abs($0.latitude - 48.86) <= 0.1 && abs($0.longitude - 2.35) <= 0.1
        }.map(\.postID))
        let ages = agesOf(world.posts.filter { paris.contains($0.postID) })
        let bands = Self.bands(ages)
        #expect(bands.today >= 5, "posted today: \(bands)")
        #expect(bands.recent >= 5, "one to three days: \(bands)")
        #expect(bands.older >= 5, "older than three days: \(bands)")
        #expect(ages.allSatisfy { $0 <= 7 * Self.day })
    }

    /// The whole seed runs over the last week, and the corpus fills every
    /// band; the world (`MockWorldSeed`) is the timeline's oldest tail.
    @Test func theSeedRunsOverTheLastWeek() {
        let all = agesOf(world.posts)
        let arrivals = world.posts.filter { $0.postID.hasPrefix(MockSocialDataset.arrivalIDPrefix) }
        #expect(all.count == world.posts.count - arrivals.count, "only the arrivals are ahead of the clock")
        #expect(all.allSatisfy { $0 <= 7 * Self.day })
        let corpus = agesOf(MockSocialDataset().posts)
        let bands = Self.bands(corpus)
        #expect(min(bands.today, bands.recent, bands.older) >= corpus.count / 5, "\(bands)")
    }

    /// The timeline is served in array order: newest first end to end, and
    /// the same dates at every build of the seed.
    @Test func theTimelineStaysNewestFirstAndStable() {
        let stamps = world.posts.map(\.publishedAtMS)
        #expect(zip(stamps, stamps.dropFirst()).allSatisfy { $0 > $1 })
        let again = MockSocialDataset(seedsWorld: true)
        #expect(agesOf(again.posts) == agesOf(world.posts))
    }
}
