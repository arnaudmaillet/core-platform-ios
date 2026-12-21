import Foundation
import Testing
@testable import CoreStorage

/// A like taken back at any time (#3084, one like per viewer): the taps the
/// outbox still holds are cancelled, a committed like is queued to be taken
/// back on the server — or stays, where no take-back reaches one — and the
/// point comes back to the balance, the stake list agreeing.
struct WalletTakeBackTests {
    private let post = "post-1"

    /// A member's wallet with its outbox, as on a device.
    private func memberWallet() -> (WalletStore, LikeOutbox) {
        let name = "wallet-take-back-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let scope = StorageScope(owner: .member(account: "acct-1", profile: "prof-1"))
        let wallet = WalletStore(defaults: defaults, scope: scope)
        let outbox = LikeOutbox(defaults: defaults, scope: scope)
        wallet.likeOutbox = outbox
        return (wallet, outbox)
    }

    /// Inside the undo window: the outbox's taps are cancelled, nothing is
    /// queued, and the balance is back where it was.
    @Test func aLikeNotCommittedYetIsCancelled() {
        let (wallet, outbox) = memberWallet()
        let before = wallet.balance
        wallet.stake(.likes(1), on: post)

        #expect(wallet.takeBackStake(on: post) == .takenBack(likes: 1))

        #expect(wallet.balance == before)
        #expect(wallet.boostTotal(forTarget: post) == 0)
        #expect(outbox.batches.isEmpty, "a cancelled tap was still sent")
        #expect(wallet.stakes().isEmpty)
    }

    /// After the undo window, with a take-back: the like is queued to be
    /// taken back, in order behind its stake, and its point is back at once.
    @Test func aCommittedLikeIsQueuedToBeTakenBack() throws {
        let (wallet, outbox) = memberWallet()
        wallet.takesBackCommittedLikes = true
        let before = wallet.balance
        wallet.stake(.likes(1), on: post)
        wallet.commitStakes(on: post)

        #expect(wallet.takeBackStake(on: post) == .takenBack(likes: 1))

        #expect(wallet.balance == before)
        #expect(wallet.boostTotal(forTarget: post) == 0)
        #expect(outbox.batches.map(\.takesBack) == [false, true], "the take-back overtook its stake")
        let takeBack = try #require(outbox.batches.last)
        #expect(takeBack.isSealed && takeBack.likes == 1 && takeBack.target == .post(post))
        #expect(outbox.takeDue().count == 2)
    }

    /// No take-back reaches the server (the fleet's, backend#1012): a
    /// committed like stays, and nothing moves.
    @Test func aCommittedLikeStaysWithoutATakeBack() {
        let (wallet, outbox) = memberWallet()
        wallet.stake(.likes(1), on: post)
        wallet.commitStakes(on: post)
        let balance = wallet.balance

        #expect(wallet.takeBackStake(on: post) == .final(held: 1))

        #expect(wallet.balance == balance)
        #expect(wallet.boostTotal(forTarget: post) == 1)
        #expect(outbox.batches.map(\.takesBack) == [false])
    }

    /// The local wallet (no outbox: previews, the device's own mock) gives
    /// any stake back.
    @Test func theLocalWalletGivesTheStakeBack() {
        let name = "wallet-take-back-local-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let wallet = WalletStore(defaults: defaults, scope: StorageScope())
        let before = wallet.balance
        wallet.stake(.likes(3), on: post)

        #expect(wallet.takeBackStake(on: post) == .takenBack(likes: 3))
        #expect(wallet.balance == before)
        #expect(wallet.takeBackStake(on: post) == .nothingHeld)
    }

    /// A take-back the server answered stays given back; one it refused is
    /// on the post again.
    @Test func theServersAnswerSettlesTheTakeBack() {
        let (wallet, _) = memberWallet()
        wallet.takesBackCommittedLikes = true
        let before = wallet.balance
        wallet.stake(.likes(1), on: post)
        wallet.commitStakes(on: post)
        wallet.takeBackStake(on: post)

        wallet.settleTakeBack(targetID: post, asked: 1, stillHeld: 0)
        #expect(wallet.boostTotal(forTarget: post) == 0)
        #expect(wallet.balance == before)

        wallet.stake(.likes(1), on: post)
        wallet.commitStakes(on: post)
        wallet.takeBackStake(on: post)
        wallet.settleTakeBack(targetID: post, asked: 1, stillHeld: 1)
        #expect(wallet.boostTotal(forTarget: post) == 1, "a like the server kept left the post")
        #expect(wallet.balance == before - 1)
    }

    /// The server's wallet still holds a queued take-back's likes: the
    /// device's balance is the server's plus them.
    @Test func aQueuedTakeBackIsInTheBalanceTheServerDoesNotKnowYet() async throws {
        let (wallet, outbox) = memberWallet()
        wallet.takesBackCommittedLikes = true
        wallet.server = Server(likes: 99)
        wallet.stake(.likes(1), on: post)
        wallet.commitStakes(on: post)
        // The stake landed: the server holds it.
        for batch in outbox.takeDue() { outbox.complete(batch.idempotencyKey) }
        wallet.takeBackStake(on: post)

        #expect(await wallet.refreshFromServer())

        #expect(wallet.balance == 100, "the like taken back was not in the balance")
    }

    /// The server's list of stakes leaves out a stake queued to be taken
    /// back, and forgets it once the server gave it back.
    @Test func theStakeListAgreesWithTheTakeBack() async throws {
        let (wallet, outbox) = memberWallet()
        wallet.takesBackCommittedLikes = true
        let day = Date(timeIntervalSince1970: 1_790_000_000)
        let listed = WalletStake(
            targetID: post, amount: 1, stakedAt: day, settlesAt: day.addingTimeInterval(86_400), outcome: nil
        )
        wallet.server = Server(likes: 99, stakes: [listed])
        #expect(await wallet.refreshStakesFromServer())
        // The listed one, held on the device too, and sent.
        wallet.stake(.likes(1), on: post)
        wallet.commitStakes(on: post)
        for batch in outbox.takeDue() { outbox.complete(batch.idempotencyKey) }
        #expect(wallet.stakes().map(\.targetID) == [post])

        wallet.takeBackStake(on: post)
        #expect(!wallet.stakes().map(\.targetID).contains(post), "a stake taken back is still listed")

        let queued = try #require(outbox.takeDue().first { $0.takesBack })
        outbox.complete(queued.idempotencyKey)
        wallet.settleTakeBack(targetID: post, asked: queued.likes, stillHeld: 0)
        #expect(!wallet.stakes().map(\.targetID).contains(post), "the server's list brought it back")
    }

    /// A take-back batch keeps its mark across a relaunch; a stake's batch
    /// is stored as before, with no mark.
    @Test func aTakeBackBatchIsKeptAndAStakesIsStoredAsBefore() throws {
        let name = "wallet-take-back-kept-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let scope = StorageScope(owner: .member(account: "acct-1", profile: "prof-1"))
        let outbox = LikeOutbox(defaults: defaults, scope: scope)
        outbox.record(likes: 1, on: .post("p1"))
        outbox.recordTakeBack(likes: 1, on: .post("p2"))

        let relaunched = LikeOutbox(defaults: defaults, scope: scope)
        #expect(relaunched.batches.map(\.takesBack) == [false, true])
        let stake = try #require(relaunched.batches.first)
        let written = try #require(String(data: JSONEncoder().encode(stake), encoding: .utf8))
        #expect(!written.contains("takesBack"), "a stake's batch is stored differently: \(written)")
        // A take-back takes no tap and is no undo's.
        relaunched.record(likes: 1, on: .post("p2"))
        #expect(relaunched.batches.count == 3)
        #expect(relaunched.cancel(likes: 5, on: .post("p2")) == 1)
    }
}

/// The server's wallet: its likes, and the stakes it lists.
private actor Server: WalletServer {
    let likes: Int
    let listed: [WalletStake]

    init(likes: Int, stakes: [WalletStake] = []) {
        self.likes = likes
        listed = stakes
    }

    func wallet() async throws -> WalletServerState {
        WalletServerState(
            likes: likes, claimAvailable: false, nextClaimAt: nil, claimAmount: 25,
            claimedToday: 0, dailyClaimCap: 200, streakDays: 0, likesCap: 2_000
        )
    }

    func claim(idempotencyKey: String) async throws -> (outcome: WalletClaimOutcome, wallet: WalletServerState) {
        (.unavailable, try await wallet())
    }

    func myStakes() async throws -> [WalletStake] { listed }
}
