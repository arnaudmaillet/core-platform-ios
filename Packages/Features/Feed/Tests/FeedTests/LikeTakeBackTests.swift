import CoreModels
import CoreStorage
import EmoteKit
import Foundation
import PostGrid
import Testing
@testable import Feed

/// Stakes every batch, and takes back what it is asked to of what it holds.
private final class TakeBackServer: LikeStaking, LikeTakingBack, @unchecked Sendable {
    private let lock = NSLock()
    private var held: [LikeOutbox.Target: Int] = [:]
    private var calls: [String] = []

    var log: [String] { lock.withLock { calls } }

    func stake(_ batch: LikeOutbox.Batch) async throws -> LikeStakeAnswer {
        lock.withLock {
            calls.append("stake \(batch.likes)")
            held[batch.target, default: 0] += batch.likes
            return LikeStakeAnswer(outcome: .staked, spent: batch.likes, myTotal: held[batch.target] ?? 0)
        }
    }

    func takeBack(_ batch: LikeOutbox.Batch) async throws -> Int {
        lock.withLock {
            calls.append("take back \(batch.likes)")
            let taken = min(batch.likes, held[batch.target] ?? 0)
            held[batch.target, default: 0] -= taken
            return taken
        }
    }
}

/// A like taken back after its undo window (#3084): the outbox sends the
/// take-back behind the stake it takes back, through the server's take-back,
/// and the answer settles the wallet — silently, with no refund toast.
@MainActor
struct LikeTakeBackSenderTests {
    private func make(takingBack: Bool) -> (LikeOutboxSender, WalletStore, LikeOutbox, TakeBackServer) {
        let name = "like-take-back-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let scope = StorageScope(owner: .member(account: "acct-1", profile: "prof-1"))
        let wallet = WalletStore(defaults: defaults, scope: scope)
        let outbox = LikeOutbox(defaults: defaults, scope: scope)
        wallet.likeOutbox = outbox
        wallet.takesBackCommittedLikes = true
        let server = TakeBackServer()
        let sender = LikeOutboxSender(
            outbox: outbox, wallet: wallet, staking: server, takingBack: takingBack ? server : nil,
            retryDelays: [3_600]
        )
        return (sender, wallet, outbox, server)
    }

    /// The like, then its take-back, in order; the point stays back, and
    /// nothing is announced.
    @Test func theTakeBackGoesBehindItsStakeAndSettlesSilently() async {
        let (sender, wallet, outbox, server) = make(takingBack: true)
        var announced: [LikesGivenBack] = []
        sender.onLikesGivenBack = { announced.append($0) }
        let before = wallet.balance
        wallet.stake(.likes(1), on: "p1")
        wallet.commitStakes(on: "p1")
        #expect(wallet.takeBackStake(on: "p1") == .takenBack(likes: 1))

        await sender.flush()

        #expect(server.log == ["stake 1", "take back 1"])
        #expect(outbox.batches.isEmpty)
        #expect(wallet.boostTotal(forTarget: "p1") == 0)
        #expect(wallet.balance == before)
        #expect(announced.isEmpty, "a take-back was told as likes given back")
    }

    /// With no take-back to send it to, the like the server holds goes back
    /// on the post: the heart fills again.
    @Test func withNoTakeBackTheLikeIsOnThePostAgain() async {
        let (sender, wallet, outbox, server) = make(takingBack: false)
        let before = wallet.balance
        wallet.stake(.likes(1), on: "p1")
        wallet.commitStakes(on: "p1")
        wallet.takeBackStake(on: "p1")

        await sender.flush()

        #expect(server.log == ["stake 1"])
        #expect(outbox.batches.isEmpty)
        #expect(wallet.boostTotal(forTarget: "p1") == 1)
        #expect(wallet.balance == before - 1)
    }

    /// A take-back answered with none given back (the server held none)
    /// leaves the post unliked: the device's stake was the stale one.
    @Test func aTakeBackOfALikeTheServerNeverHeldLeavesThePostUnliked() async {
        let (sender, wallet, outbox, server) = make(takingBack: true)
        let before = wallet.balance
        // Staked before the outbox (a demo stake, another build's): the
        // server holds none of it.
        wallet.likeOutbox = nil
        wallet.stake(.likes(1), on: "p1")
        wallet.likeOutbox = outbox
        wallet.takeBackStake(on: "p1")

        await sender.flush()

        #expect(server.log == ["take back 1"])
        #expect(wallet.boostTotal(forTarget: "p1") == 0, "the like came back on the post")
        #expect(wallet.balance == before)
    }
}

/// The rail's emotes, one per viewer (#3084): the simulated source gives an
/// emote on the first tap and takes it back on the second; a viewer holds
/// several different ones at once.
@MainActor
struct SimulatedReactionToggleTests {
    private func source() -> SimulatedPostReactions {
        let suite = "reaction-toggle-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let pool = SnapShortcutRailView.reactionPool().filter { $0.id != SnapQuickComment.heartID }
        let counts = [pool[0].id: 4, pool[1].id: 7]
        return SimulatedPostReactions(catalog: .shared, recents: EmoteRecents(defaults: defaults)) { emote, _ in
            counts[emote.id] ?? 0
        }
    }

    @Test func aSecondTapTakesTheEmoteBackAndSeveralAreHeld() throws {
        let source = self.source()
        let pool = ReactionPool.emotes(in: .shared).filter { $0.id != SnapQuickComment.heartID }
        let post = PostID("p")
        func item(_ emote: Emote) -> ReactionRailItem? {
            source.reactions(for: post, filling: 8).first { $0.emote == emote }
        }

        #expect(source.toggleReaction(pool[0], on: post))
        #expect(source.toggleReaction(pool[1], on: post))
        #expect(item(pool[0])?.count == 5 && item(pool[0])?.isMine == true)
        #expect(item(pool[1])?.count == 8 && item(pool[1])?.isMine == true, "a second emote took the first's place")

        #expect(!source.toggleReaction(pool[0], on: post))
        #expect(item(pool[0])?.count == 4 && item(pool[0])?.isMine == false, "the emote taken back still counts")
        // Again and again: one at most.
        source.toggleReaction(pool[0], on: post)
        source.toggleReaction(pool[0], on: post)
        source.toggleReaction(pool[0], on: post)
        #expect(item(pool[0])?.count == 5 && item(pool[0])?.isMine == true)
        let elsewhere = source.reactions(for: PostID("q"), filling: 8)
        #expect(elsewhere.allSatisfy { !$0.isMine }, "a reaction reached another post")
    }
}
