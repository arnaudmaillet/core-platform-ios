import CoreModels
import Foundation
import MapsInterface
import Testing
@testable import Maps

/// The search's "View on map" asks the map's own author locator (#2713): a
/// person has posts on the map exactly when the row's selection would find
/// some, and the two say the same words when there are none.
struct MapPresenceTests {
    private struct Posts: MapAuthorPostLocating {
        let byAuthor: [ProfileID: [MapAuthorPost]]
        func posts(by author: ProfileID) async -> [MapAuthorPost] { byAuthor[author] ?? [] }
        func latestPosts(by authors: [ProfileID]) async -> [ProfileID: Date] { [:] }
    }

    @Test func aPersonHasPostsOnTheMapWhenTheLocatorKnowsOne() async {
        let ana = ProfileID("ana")
        let presence = MapPresenceOverAuthorPosts(authorPosts: Posts(byAuthor: [
            ana: [MapAuthorPost(latitude: 48.85, longitude: 2.35, publishedAt: Date())]
        ]))
        #expect(await presence.hasPostsOnMap(ana))
        #expect(await !presence.hasPostsOnMap(ProfileID("ben")))
    }

    @Test func theFleetsLocatorHasNobodyOnTheMap() async {
        let presence = MapPresenceOverAuthorPosts(authorPosts: MapAuthorPostsUnavailable())
        #expect(await !presence.hasPostsOnMap(ProfileID("ana")))
    }

    @MainActor
    @Test func theSearchAndTheRowSayTheSameWords() {
        #expect(MapSelectionFollower.noPostsMessage == MapPresenceMessage.noPosts)
    }
}
