import Foundation
import Testing
@testable import CoreStorage

/// The likes while the economy is paused (#3095): free, one per viewer, the
/// wallet untouched, and what was already staked still liked.
struct ClassicLikeStoreTests {
    private struct Fixture {
        let scope = StorageScope(owner: .member(account: "acct-1", profile: "prof-1"))
        let defaults: UserDefaults
        let wallet: WalletStore
        let outbox: LikeOutbox
        let likes: ClassicLikeStore

        init(
            balance: Int? = nil, reachesServer: Bool = true,
            before: (WalletStore) -> Void = { _ in }
        ) {
            let name = "classic-likes-\(UUID().uuidString)"
            defaults = UserDefaults(suiteName: name)!
            defaults.removePersistentDomain(forName: name)
            let arguments = balance.map { ["-wallet-balance", "\($0)"] } ?? []
            wallet = WalletStore(defaults: defaults, scope: scope, launchArguments: arguments)
            before(wallet)
            outbox = LikeOutbox(defaults: defaults, key: ClassicLikeStore.outboxKey, scope: scope)
            likes = ClassicLikeStore(
                wallet: wallet, outbox: outbox, reachesServer: reachesServer, scope: scope, defaults: defaults
            )
        }
    }

    /// A viewer with nothing in the balance likes, and the balance never
    /// moves, given or taken back.
    @Test func aLikeAtBalanceZeroCostsNothing() {
        let it = Fixture(balance: 0)
        #expect(it.wallet.balance == 0)
        #expect(it.likes.stake(.likes(1), on: "p1") == .boosted(newBalance: 0, targetTotal: 1, spent: 1))
        #expect(it.likes.boostTotal(forTarget: "p1") == 1)
        #expect(it.likes.takeBackStake(on: "p1") == .takenBack(likes: 1))
        #expect(it.likes.boostTotal(forTarget: "p1") == 0)
        #expect(it.wallet.balance == 0)
        #expect(it.wallet.boostTotal(forTarget: "p1") == 0, "a free like became a stake")
    }

    /// One per viewer, whatever is asked; no limit on how many posts.
    @Test func oneLikeAPostAndAsManyPostsAsTheViewerLikes() {
        let it = Fixture(balance: 0)
        #expect(it.likes.stake(.likes(100), on: "p1") == .boosted(newBalance: 0, targetTotal: 1, spent: 1))
        #expect(it.likes.stake(.likes(1), on: "p1") == .targetCapReached(targetTotal: 1))
        for index in 0..<300 {
            #expect(it.likes.stake(.likes(1), on: "many-\(index)") == .boosted(newBalance: 0, targetTotal: 1, spent: 1))
        }
        #expect(it.likes.stake(.shot, on: "p2") == .noShotsLeft)
        #expect(!it.likes.chargesLikes && it.wallet.chargesLikes)
    }

    /// Not sent yet, a like taken back is cancelled; sent, a take-back is
    /// queued behind it.
    @Test func aTakeBackCancelsOrFollowsTheLike() {
        let it = Fixture()
        _ = it.likes.stake(.likes(1), on: "p1")
        it.likes.takeBackStake(on: "p1")
        #expect(it.outbox.batches.isEmpty)
        _ = it.likes.stake(.likes(1), on: "p1")
        it.likes.commitStakes(on: "p1")
        it.likes.takeBackStake(on: "p1")
        #expect(it.outbox.batches.map(\.takesBack) == [false, true])
        #expect(it.likes.takeBackStake(on: "p1") == .nothingHeld)
    }

    /// A post staked on before the pause is liked, as one like; taking it
    /// back is a mark here, and the stake is there for the economy's return.
    @Test func aStakeFromBeforeShowsAsALikeAndIsNeverTouched() {
        let it = Fixture(before: { _ = $0.stake(.likes(12), on: "old") })
        let balance = it.wallet.balance
        #expect(it.likes.boostTotal(forTarget: "old") == 1)
        #expect(it.likes.stakes().map(\.targetID) == ["old"])
        it.likes.takeBackStake(on: "old")
        #expect(it.likes.boostTotal(forTarget: "old") == 0 && it.likes.stakes().isEmpty)
        _ = it.likes.stake(.likes(1), on: "old")
        #expect(it.likes.boostTotal(forTarget: "old") == 1)
        #expect(it.wallet.boostTotal(forTarget: "old") == 12)
        #expect(it.wallet.balance == balance)
    }

    /// The server refused the like: it comes off the post. A take-back it
    /// refused goes back on it. A later tap still to be sent decides alone.
    @Test func whatTheServerRefusesIsPutBack() {
        let it = Fixture()
        _ = it.likes.stake(.likes(1), on: "p1")
        it.outbox.complete(it.outbox.batches[0].idempotencyKey)
        it.likes.settleCommittedStake(targetID: "p1", asked: 1, spent: 0)
        #expect(it.likes.boostTotal(forTarget: "p1") == 0)
        it.likes.settleTakeBack(targetID: "p1", asked: 1, stillHeld: 1)
        #expect(it.likes.boostTotal(forTarget: "p1") == 1)

        _ = it.likes.stake(.likes(1), on: "p2")
        it.likes.settleCommittedStake(targetID: "p2", asked: 1, spent: 0)
        #expect(it.likes.boostTotal(forTarget: "p2") == 1, "a refusal undid a later tap")
    }

    /// No free like reaches the fleet yet (backend#1013): nothing is marked,
    /// queued or spent.
    @Test func whereNoLikeCanBeSavedNothingMoves() {
        let it = Fixture(reachesServer: false, before: { _ = $0.stake(.likes(1), on: "old") })
        let balance = it.wallet.balance
        #expect(it.likes.stake(.likes(1), on: "p1") == .unavailable)
        #expect(it.likes.takeBackStake(on: "old") == .unavailable)
        #expect(it.likes.boostTotal(forTarget: "p1") == 0 && it.likes.boostTotal(forTarget: "old") == 1)
        #expect(it.outbox.batches.isEmpty && it.wallet.balance == balance)
    }

    /// Kept across launches, per account.
    @Test func theLikesAreTheAccountsAndLastARelaunch() {
        let it = Fixture()
        _ = it.likes.stake(.likes(1), on: "p1")
        let again = ClassicLikeStore(
            wallet: it.wallet, outbox: it.outbox, reachesServer: true, scope: it.scope, defaults: it.defaults
        )
        #expect(again.isLiked("p1"))
        it.scope.owner = .member(account: "acct-2", profile: "prof-2")
        #expect(!again.isLiked("p1"))
        it.scope.owner = .guest
        #expect(!again.isLiked("p1"))
    }
}
