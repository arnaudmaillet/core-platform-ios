import Foundation
import Testing
@testable import CoreNetworkingMocks

/// The mock's free likes (#3095, backend#1013): one per account and target,
/// one's own post included, the counts following, the wallet never opened.
struct MockFreeLikesTests {
    private let dataset = MockSocialDataset()
    private let account = MockAuthService.accountID

    @Test func aLikeCountsOnceAndComesBackWithNoPointMoved() throws {
        let store = MockCounterStore(dataset: dataset)
        let wallet = MockWalletService(store: store, dataset: dataset)
        let post = try #require(dataset.posts.first).postID
        let target = "post:" + post
        let count = store.likeCount(for: post)

        #expect(wallet.like(target, account: account))
        #expect(wallet.like(target, account: account), "a repeat is no refusal")
        #expect(store.likeCount(for: post) == count + 1)
        #expect(store.myLikes(account: account, target: target) == 1)
        #expect(store.likedPosts(by: account) == [post])

        #expect(wallet.unlike(target, account: account) == 1)
        #expect(wallet.unlike(target, account: account) == 0)
        #expect(store.likeCount(for: post) == count)
        #expect(store.likedPosts(by: account).isEmpty)
        #expect(wallet.accounts.isEmpty, "a free like opened a wallet")
    }

    @Test func onesOwnPostAndAnyCommentCanBeLiked() throws {
        let store = MockCounterStore(dataset: dataset)
        let wallet = MockWalletService(store: store, dataset: dataset)
        let own = try #require(dataset.posts.first { dataset.accountID(for: $0.authorProfileID) == account })
        #expect(wallet.like("post:" + own.postID, account: account))
        #expect(wallet.like("comment:c-1", account: account))
        #expect(store.likeCount(target: "comment:c-1") == 1)
        wallet.unlike("comment:c-1", account: account)
        #expect(store.likeCount(target: "comment:c-1") == 0)
    }

    @Test func aPostTheAccountMayNotReadTakesNoLike() throws {
        let store = MockCounterStore(dataset: dataset)
        let wallet = MockWalletService(store: store, dataset: dataset, mayStakeOnPost: { _, _ in false })
        let post = try #require(dataset.posts.first).postID
        #expect(!wallet.like("post:" + post, account: account))
        #expect(store.myLikes(account: account, target: "post:" + post) == 0)
    }
}
