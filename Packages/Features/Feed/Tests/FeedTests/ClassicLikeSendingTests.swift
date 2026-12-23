import CoreModels
import CoreStorage
import Foundation
import Testing
@testable import Feed

/// A free like on its way (#3095): sent through the same sender as a stake
/// (#676), taken back behind it, and put back when the server refuses it.
@MainActor
struct ClassicLikeSendingTests {
    private final class Server: LikeStaking, LikeTakingBack, @unchecked Sendable {
        private let lock = NSLock()
        private var calls: [String] = []
        private var refusing = false

        var log: [String] { lock.withLock { calls } }
        func refuse() { lock.withLock { refusing = true } }

        func stake(_ batch: LikeOutbox.Batch) async throws -> LikeStakeAnswer {
            try answer("like")
            return LikeStakeAnswer(outcome: .staked, spent: 1, myTotal: 1)
        }

        func takeBack(_ batch: LikeOutbox.Batch) async throws -> Int {
            try answer("take back")
            return 1
        }

        private func answer(_ call: String) throws {
            let refused: Bool = lock.withLock {
                calls.append(call)
                return refusing
            }
            if refused { throw LikeStakeRejected(reason: "no") }
        }
    }

    private struct Fixture {
        let likes: ClassicLikeStore
        let sender: LikeOutboxSender
        let outbox: LikeOutbox
        let server: Server
    }

    private func make() -> Fixture {
        let name = "classic-sending-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let scope = StorageScope(owner: .member(account: "acct-1", profile: "prof-1"))
        let wallet = WalletStore(defaults: defaults, scope: scope)
        let outbox = LikeOutbox(defaults: defaults, key: ClassicLikeStore.outboxKey, scope: scope)
        let likes = ClassicLikeStore(
            wallet: wallet, outbox: outbox, reachesServer: true, scope: scope, defaults: defaults
        )
        let server = Server()
        let sender = LikeOutboxSender(
            outbox: outbox, wallet: likes, staking: server, takingBack: server, retryDelays: [3_600]
        )
        return Fixture(likes: likes, sender: sender, outbox: outbox, server: server)
    }

    @Test func aLikeThenItsTakeBackAreSentInOrder() async {
        let it = make()
        _ = it.likes.stake(.likes(1), on: "p1")
        it.likes.commitStakes(on: "p1")
        it.likes.takeBackStake(on: "p1")
        await it.sender.flush()
        #expect(it.server.log == ["like", "take back"])
        #expect(it.outbox.batches.isEmpty && !it.likes.isLiked("p1"))
    }

    /// Refused for good: the heart empties, and the viewer is told once, with
    /// no word of a balance.
    @Test func aRefusedLikeComesOffThePostAndIsSaid() async {
        let it = make()
        var told = 0
        it.sender.onLikesGivenBack = { _ in told += 1 }
        it.server.refuse()
        _ = it.likes.stake(.likes(1), on: "p1")
        it.likes.commitStakes(on: "p1")
        await it.sender.flush()
        #expect(!it.likes.isLiked("p1") && told == 1)
        #expect(!LikesGivenBack.freeLikeMessage.lowercased().contains("balance"))
    }

    /// A take-back refused: the like the server holds is on the post again.
    @Test func aRefusedTakeBackLeavesThePostLiked() async {
        let it = make()
        _ = it.likes.stake(.likes(1), on: "p1")
        it.likes.commitStakes(on: "p1")
        await it.sender.flush()
        it.server.refuse()
        it.likes.takeBackStake(on: "p1")
        await it.sender.flush()
        #expect(it.likes.isLiked("p1"))
    }
}
