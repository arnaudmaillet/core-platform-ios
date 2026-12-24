import CoreModels
import Foundation
import Testing
@testable import CoreStorage

/// The viewer's new posts, for the surfaces the server has yet to tell (#3108).
@MainActor
struct JustPublishedPostsTests {
    private let events = ViewerEvents()

    private func entry(_ id: String, by author: String = "ava") -> FeedEntry {
        let author = ProfileID(author)
        return FeedEntry(
            post: Post(id: PostID(id), authorID: author, caption: id, attachments: [], publishedAt: Date()),
            author: AuthorSummary(id: author, handle: "a", displayName: "A", avatarURL: nil)
        )
    }

    private func ids(_ entries: [FeedEntry]) -> [String] { entries.map(\.post.id.rawValue) }

    @Test func eachSurfaceWaitsForItsOwnAnswer() {
        let posts = JustPublishedPosts(viewerEvents: events)
        posts.add(entry("one"))
        posts.add(entry("two", by: "tom"))
        #expect(ids(posts.awaited(on: .map)) == ["two", "one"], "the newest first")
        #expect(ids(posts.awaited(on: .gallery, by: ProfileID("ava"))) == ["one"])

        posts.answered([PostID("one"), PostID("someone-elses")], on: .gallery)

        #expect(ids(posts.awaited(on: .gallery)) == ["two"])
        #expect(ids(posts.awaited(on: .map)) == ["two", "one"], "the gallery's answer spoke for the map")
        #expect(posts.contains(PostID("one")), "still one the viewer has just published")
    }

    @Test func aPostSentTwiceIsOnePost() {
        let posts = JustPublishedPosts(viewerEvents: events)
        posts.add(entry("one"))
        posts.add(entry("one"))
        #expect(ids(posts.awaited(on: .map)) == ["one"])
    }

    @Test func aDeletedPostGoesAndEachChangeIsHeard() {
        let posts = JustPublishedPosts(viewerEvents: events)
        var heard = 0
        let observation = posts.observe { heard += 1 }
        posts.add(entry("one"))
        posts.remove(PostID("one"))
        posts.remove(PostID("one"))
        #expect(heard == 2)
        #expect(posts.awaited(on: .map).isEmpty && !posts.contains(PostID("one")))
        withExtendedLifetime(observation) {}
    }

    /// Undo is offered: it is nowhere meanwhile, and back at once.
    @Test func aPostBeingDeletedIsNowhereUntilItIsUndone() {
        let posts = JustPublishedPosts(viewerEvents: events)
        posts.add(entry("one"))
        posts.withhold(PostID("one"))
        #expect(posts.awaited(on: .map).isEmpty && !posts.contains(PostID("one")) && posts.isWithheld(PostID("one")))
        // The server still lists it, and says so meanwhile.
        posts.answered([PostID("one")], on: .map)
        posts.restore(PostID("one"))
        #expect(ids(posts.awaited(on: .map)) == ["one"], "it waited for the map's next answer")

        posts.withhold(PostID("one"))
        posts.remove(PostID("one"))
        posts.restore(PostID("one"))
        #expect(posts.isWithheld(PostID("one")), "an answer from before the delete could bring it back")
        posts.withhold(PostID("not-from-here"))
        #expect(!posts.isWithheld(PostID("not-from-here")))
    }

    @Test func theyGoWithTheViewer() {
        let posts = JustPublishedPosts(viewerEvents: events)
        posts.add(entry("one"))
        events.publishViewerChange()
        #expect(posts.awaited(on: .gallery).isEmpty && !posts.contains(PostID("one")))
    }

    /// It was on its way when the viewer went to another profile.
    @Test func aPostThatLandsForSomeoneElseIsNotKept() {
        let posts = JustPublishedPosts(viewerEvents: events)
        posts.add(entry("one"), viewedBy: .member(account: "acc", profile: "tom"))
        posts.add(entry("two"), viewedBy: .guest)
        #expect(posts.awaited(on: .map).isEmpty)
        posts.add(entry("three"), viewedBy: .member(account: "acc", profile: "ava"))
        #expect(ids(posts.awaited(on: .map)) == ["three"])
    }
}
