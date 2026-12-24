import CoreModels
import Foundation
import Testing
@testable import Upload

/// "Your first post is live" (#3108) is said once, and only when it is known.
@MainActor
struct FirstPostsTests {
    private let author = ProfileID("ana")
    private let defaults = UserDefaults.forTest()

    @Test func thePostOfAnAuthorWithNoneIsTheirFirstAndTheNextIsNot() async {
        let first = FirstPosts(defaults: defaults) { _ in EarlierPosts(newest: [], hasMore: false) }
        await first.prepare(author)?.value
        #expect(first.land(PostID("one"), by: author))
        #expect(!first.land(PostID("two"), by: author))
    }

    /// Every post deleted since, the server lists none: the device remembers.
    @Test func anAuthorWhoDeletedTheirPostsHasNoSecondFirst() async {
        let none: @Sendable (ProfileID) async -> EarlierPosts? = { _ in EarlierPosts(newest: [], hasMore: false) }
        let first = FirstPosts(defaults: defaults, ask: none)
        await first.prepare(author)?.value
        #expect(first.land(PostID("one"), by: author))

        let nextLaunch = FirstPosts(defaults: defaults, ask: none)
        #expect(nextLaunch.prepare(author) == nil, "asked for nothing")
        #expect(!nextLaunch.land(PostID("two"), by: author))
        let other = ProfileID("ben")
        await nextLaunch.prepare(other)?.value
        #expect(nextLaunch.land(PostID("three"), by: other), "another profile's posts are its own")
    }

    /// The same post sent twice under one key is in the list it is read against.
    @Test func aPostAlreadyListedIsNotEarlierThanItself() async {
        let first = FirstPosts(defaults: defaults) { _ in EarlierPosts(newest: [PostID("one")], hasMore: false) }
        await first.prepare(author)?.value
        #expect(first.land(PostID("one"), by: author))
    }

    @Test func anAuthorWithPostsOrWhoCouldNotBeReadHasNoFirst() async {
        for answer in [EarlierPosts(newest: [PostID("old")], hasMore: false), EarlierPosts(newest: [], hasMore: true), nil] {
            let first = FirstPosts(defaults: .forTest()) { _ in answer }
            await first.prepare(author)?.value
            #expect(!first.land(PostID("one"), by: author))
        }
    }

    /// Nobody waits for the answer: a post that lands before it is like any other.
    @Test func aPostThatLandsBeforeTheAnswerIsLikeAnyOther() {
        let first = FirstPosts(defaults: defaults) { _ in EarlierPosts(newest: [], hasMore: false) }
        first.prepare(author)
        #expect(!first.land(PostID("one"), by: author))
    }
}
