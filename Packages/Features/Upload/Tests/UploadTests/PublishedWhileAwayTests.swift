import CoreModels
import CoreStorage
import Foundation
import Testing
import TestSupport
import UploadInterface
@testable import Upload

/// A post that went out with the app away is said once its author is back and
/// looking (#3108), or not at all.
@MainActor
struct PublishedWhileAwayTests {
    private final class Said {
        var posts: [PublishedPost] = []
        var ids: [String] { posts.map(\.id.rawValue) }
    }

    private let phone = FakeSurroundings()
    private let said = Said()
    private let events = ViewerEvents()

    private func announcer(
        isHeard: Bool = true, isStillThere: @escaping (PostID) -> Bool = { _ in true }
    ) -> PublishedWhileAway {
        let announcer = PublishedWhileAway(surroundings: phone, isStillThere: isStillThere) { [said] in
            said.posts.append($0)
        }
        announcer.isHeard = isHeard
        // The outbox passes every change on.
        phone.onChange = { [weak announcer] in announcer?.sayWhenBack() }
        return announcer
    }

    private func post(_ id: String, isFirst: Bool = false, copyFailed: Bool = false) -> PublishedPost {
        PublishedPost(id: PostID(id), coverURL: nil, mapPoint: nil, isFirst: isFirst, copyFailed: copyFailed)
    }

    // MARK: - When

    @Test func withTheAppActiveItIsSaidAtOnce() {
        announcer().landed(post("one"))
        #expect(said.ids == ["one"])
        #expect(phone.pauses.isEmpty)
    }

    @Test func publishedWhileAwayItIsSaidOnceOnTheWayBack() async {
        let announcer = announcer()
        phone.isInBackground = true
        announcer.landed(post("one"))
        #expect(said.posts.isEmpty)

        phone.isInBackground = false
        #expect(said.posts.isEmpty, "over the way in")
        #expect(await settle { !said.posts.isEmpty })
        #expect(phone.pauses == Array(repeating: PublishedWhileAway.look, count: PublishedWhileAway.calmLooks))

        phone.isInBackground = true
        phone.isInBackground = false
        #expect(await settle { announcer.isWaiting == false })
        #expect(said.ids == ["one"], "said again at the next return")
    }

    /// Behind the lock screen or a system prompt, the app is still in front.
    @Test func inFrontButInactiveIsAway() async {
        let announcer = announcer()
        phone.isInactive = true
        announcer.landed(post("one"))
        #expect(said.posts.isEmpty)
        phone.isInactive = false
        phone.onChange?()
        #expect(await settle { said.ids == ["one"] })
    }

    /// Left again before it was said: the next return says it.
    @Test func leftAgainItWaitsForTheNextReturn() async {
        let announcer = announcer()
        phone.isInBackground = true
        announcer.landed(post("one"))
        phone.isInBackground = false
        phone.isInBackground = true
        #expect(await settle { !announcer.isWaiting })
        #expect(said.posts.isEmpty)
        phone.isInBackground = false
        #expect(await settle { said.ids == ["one"] })
    }

    /// The app's own lock is still over everything.
    @Test func behindTheAppsOwnLockItWaitsForItToGo() async {
        let announcer = announcer()
        phone.isInBackground = true
        announcer.landed(post("one"))
        phone.isCovered = true
        phone.isInBackground = false
        #expect(await settle { phone.pauses.count > 3 * PublishedWhileAway.calmLooks }, "it stopped looking")
        #expect(said.posts.isEmpty)
        phone.isCovered = false
        #expect(await settle { said.ids == ["one"] })
    }

    /// A process iOS started for the uploads has no shell yet, nor one that
    /// is still launching.
    @Test func whileTheAppLaunchesItWaitsForSomeoneToSayIt() async {
        let announcer = announcer(isHeard: false)
        announcer.landed(post("one"))
        #expect(said.posts.isEmpty && !announcer.isWaiting)
        announcer.isHeard = true
        #expect(await settle { said.ids == ["one"] })
    }

    // MARK: - Which

    @Test func ofSeveralTheLatestIsSaidAlone() async {
        let announcer = announcer()
        phone.isInBackground = true
        ["one", "two", "three"].forEach { announcer.landed(post($0)) }
        phone.isInBackground = false
        #expect(await settle { !said.posts.isEmpty })
        #expect(said.ids == ["three"])
    }

    @Test func theFirstPostEverComesBeforeTheLatest() async {
        let announcer = announcer()
        phone.isInBackground = true
        announcer.landed(post("one", isFirst: true))
        announcer.landed(post("two"))
        phone.isInBackground = false
        #expect(await settle { !said.posts.isEmpty })
        #expect(said.posts == [post("one", isFirst: true)])
    }

    /// Landed between the return and the word: one word for both.
    @Test func oneThatLandsOnTheWayInSpeaksForBoth() async {
        let announcer = announcer()
        phone.isInBackground = true
        announcer.landed(post("one"))
        phone.isInBackground = false
        announcer.landed(post("two"))
        #expect(await settle { !said.posts.isEmpty })
        #expect(said.ids == ["two"])
    }

    /// "Posted, but the copy couldn't be saved to Photos".
    @Test func aCopyThatFailedIsSaidTheSameWay() async {
        let announcer = announcer()
        phone.isInBackground = true
        announcer.landed(post("one", copyFailed: true))
        #expect(said.posts.isEmpty)
        phone.isInBackground = false
        #expect(await settle { said.posts == [post("one", copyFailed: true)] })
    }

    // MARK: - Not at all

    private func published(_ ids: String...) -> JustPublishedPosts {
        let posts = JustPublishedPosts(viewerEvents: events)
        let author = AuthorSummary(id: ProfileID("ava"), handle: "a", displayName: "A", avatarURL: nil)
        for id in ids {
            posts.add(FeedEntry(
                post: Post(id: PostID(id), authorID: author.id, caption: id, attachments: [], publishedAt: Date()),
                author: author
            ))
        }
        return posts
    }

    @Test func onceItsAuthorSignsOutNothingIsSaid() async {
        let posts = published("one")
        let announcer = announcer { posts.contains($0) }
        phone.isInBackground = true
        announcer.landed(post("one"))
        events.publishViewerChange()
        phone.isInBackground = false
        #expect(await settle { !announcer.isWaiting })
        #expect(said.posts.isEmpty)
        // Dropped, not kept for later.
        announcer.landed(post("two"))
        #expect(said.ids == ["two"])
    }

    @Test func oneDeletedMeanwhileLeavesTheWordToTheOther() async {
        let posts = published("one", "two")
        let announcer = announcer { posts.contains($0) }
        phone.isInBackground = true
        announcer.landed(post("one"))
        announcer.landed(post("two"))
        posts.remove(PostID("two"))
        phone.isInBackground = false
        #expect(await settle { !said.posts.isEmpty })
        #expect(said.ids == ["one"])
    }
}
