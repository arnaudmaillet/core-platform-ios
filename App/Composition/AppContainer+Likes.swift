import CoreModels
import CoreStorage
import EmoteKit
import EntityStore
import Feed
import Foundation
import LaunchArguments
import PostGrid

// The likes (#3095, epic #3094): what every ♥ of the app gives through. The
// ONE place that turns the economy's switch into a like: a stake from the
// wallet, or — paused, today's default — a free like. Every surface is handed
// `likes` and goes through the same stake session (ADR 0017), whichever it is.
extension AppContainer {
    func makeLikes() -> any WalletStaking {
        Economy.isOn ? walletStore : makeClassicLikes()
    }

    /// The viewer's reactions to posts (#3216), on simulated ones
    /// (`SimulatedPostReactions`). Nil with `-economy`: a like is a stake then,
    /// and a post takes no other reaction.
    func makePostReactions() -> PostReactions? {
        guard !Economy.isOn else { return nil }
        let reactions = PostReactions(
            source: SimulatedPostReactions(
                catalog: .shared, recents: .shared,
                // A post no one liked is a new one, whose numbers start at 0
                // (#3108), never a stand-in's thousands.
                isNew: { [weak entityStore, likes] post in
                    guard let known = entityStore?.post(post)?.likeCount else { return false }
                    return known <= Int64(likes.boostTotal(forTarget: post.rawValue))
                }
            ),
            likes: likes, scope: storageScope
        )
        reactions.onRefused = { [likesGivenBack] _ in likesGivenBack.send(LikesGivenBack.reactionMessage) }
        return reactions
    }

    /// The free likes, with an outbox and a sender of their own: a like taken
    /// back in time is never sent, a lost connection retries, and what the
    /// server refuses comes off the post, said over the screen in front.
    private func makeClassicLikes() -> ClassicLikeStore {
        let service = classicLikeService
        let outbox = LikeOutbox(key: ClassicLikeStore.outboxKey, scope: storageScope)
        let store = ClassicLikeStore(
            wallet: walletStore, outbox: outbox, reachesServer: service != nil, scope: storageScope
        )
        // The fleet takes no free like yet: nothing is ever queued, so
        // nothing is sent.
        guard let service else { return store }
        let sender = LikeOutboxSender(outbox: outbox, wallet: store, staking: service, takingBack: service)
        sender.onLikesGivenBack = { [likesGivenBack] _ in likesGivenBack.send(LikesGivenBack.freeLikeMessage) }
        sender.start()
        likeOutboxSender = sender
        return store
    }

    /// Where a free like is saved: the mock backend, in mock mode; nowhere on
    /// the fleet until it has one (backend#1013).
    private var classicLikeService: (any LikeStaking & LikeTakingBack)? {
        #if MOCK_BACKEND
        return makeMockClassicLikes()
        #else
        return nil
        #endif
    }

    /// Where a comment's like goes, sent at once rather than through an
    /// outbox: the wallet's stake with `-economy`, else a free like. Nil: the
    /// comment's ♥ says likes aren't available yet, and spends nothing.
    var commentLikeStaking: (any LikeStaking)? { Economy.isOn ? likeStaking : classicLikeService }
    /// And where it is taken back.
    var commentLikeTakingBack: (any LikeTakingBack)? { Economy.isOn ? likeTakeBack : classicLikeService }
}
