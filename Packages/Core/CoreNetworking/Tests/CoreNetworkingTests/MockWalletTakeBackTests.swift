import CoreContracts
import Foundation
import SwiftProtobuf
import Testing
@testable import CoreNetworkingMocks

/// The mock's take-back of a committed like (#3084): the account's likes
/// come back to its balance, its position goes, the post's count drops and
/// the post leaves its liked posts — never more than it holds.
struct MockWalletTakeBackTests {
    private let dataset = MockSocialDataset()

    @Test func aCommittedLikeComesBackToTheBalance() throws {
        let store = MockCounterStore(dataset: dataset)
        let wallet = MockWalletService(store: store, dataset: dataset)
        let account = MockAuthService.accountID
        let post = try #require(dataset.posts.first { dataset.accountID(for: $0.authorProfileID) != account }).postID
        let count = store.likeCount(for: post)
        let balance = wallet.likes(of: account)
        var request = Wallet_V1_StakeRequest()
        request.accountID = account
        request.postID = post
        request.points = 1
        request.idempotencyKey = "take-back-stake-1"
        request.firstTapAt = Google_Protobuf_Timestamp(date: Date())
        let staked = try wallet.stake(request, caller: account).get()
        #expect(staked.outcome == .staked)
        #expect(store.likedPosts(by: account).contains(post))

        #expect(wallet.takeBack(likes: 1, account: account, target: "post:" + post) == 1)

        #expect(wallet.likes(of: account) == balance)
        #expect(store.likeCount(for: post) == count)
        #expect(store.myLikes(account: account, target: "post:" + post) == 0)
        #expect(!store.likedPosts(by: account).contains(post), "the post is still among the liked ones")
        #expect(wallet.takeBack(likes: 1, account: account, target: "post:" + post) == 0, "a replay gave twice")
        #expect(wallet.likes(of: account) == balance)
    }

    /// A demo position (never counted on the post) comes back to the balance
    /// and leaves the stakes, the post's count untouched.
    @Test func aDemoPositionComesBackWithoutMovingTheCount() throws {
        let store = MockCounterStore(dataset: dataset)
        let post = try #require(dataset.posts.first).postID
        let wallet = MockWalletService(store: store, dataset: dataset, demoPositions: [post])
        let account = MockAuthService.accountID
        let balance = wallet.likes(of: account)
        let count = store.likeCount(for: post)

        #expect(wallet.takeBack(likes: 10, account: account, target: "post:" + post) == 1)

        #expect(wallet.likes(of: account) == balance + 1)
        #expect(store.likeCount(for: post) == count)
        #expect(wallet.takeBack(likes: 10, account: account, target: "post:" + post) == 0)
    }
}
