import CoreModels
import CoreStorage
import EmoteKit
import Foundation

/// What the viewer has given each post, and the number its ♥ shows (#3216): the
/// ONE copy of it in the app, handed to every stake session
/// (`StakeSession.reactions`), so a card, the page it opens and the comments
/// sheet draw the same button and the same total. None while a like costs a
/// point (`-economy`): a like is then a like.
///
/// - **❤️ is the post's like** (`WalletStaking`, the free likes): given once or
///   three times it is ONE like there, and `given(on:)` always agrees with it.
///   The emotes are the source's (`PostReactionSource`).
/// - **A draft while the rail is up**: every surface shows it, live, and
///   nothing is sent until the rail closes (`StakeSession.sendReactions`).
/// - **What was sent is shown at once**, and what it replaced comes back when
///   it was refused: by the source (`onRefused`), or by the likes, which take
///   their own time to answer and then say it themselves (#1775).
/// - **The total** is every reaction of everyone: the likes, the others' emotes
///   and the viewer's own, a ×3 for three. It is the sum of the rail's counts.
///
/// In memory: the emotes are simulated, so after a relaunch only ❤️ is left.
/// Another account starts from nothing.
@MainActor
public final class PostReactions {
    /// A post whose reactions the viewer changed, or got back.
    public let changes = StoreChanges<PostID>()
    /// Reactions the source did not save, once they are back on the post.
    public var onRefused: (@MainActor (PostID) -> Void)?

    private struct Sent {
        let now: ViewerReactions
        /// What a refusal gives back.
        let before: ViewerReactions
        /// Numbers the sends: only the last one's answer counts.
        let turn: Int
    }

    private let source: any PostReactionSource
    private let likes: any WalletStaking
    private var sent: [PostID: Sent] = [:]
    private var drafts: [PostID: ViewerReactions] = [:]
    private var turn = 0
    /// One more at each change of account: what a surface kept for the last one is
    /// not this one's (`StakeSession.takenBack`).
    private(set) var viewer = 0
    private var account: String
    private var scopeObservation: StoreObservation?

    /// `scope`: whose reactions these are; another account's arrival forgets
    /// them. ⚠️ The ACCOUNT's, as its likes: a sign-in names the account, then its
    /// profile, and a guest's emote is given between the two.
    public init(source: any PostReactionSource, likes: any WalletStaking, scope: StorageScope) {
        self.source = source
        self.likes = likes
        account = scope.accountKey("")
        scopeObservation = scope.ownerChanges.observeOnMain { [weak self, scope] in
            guard let self, scope.accountKey("") != account else { return }
            account = scope.accountKey("")
            forget()
        }
    }

    // MARK: - Reading

    /// What the viewer has given `post`, the rail's draft while it is up.
    public func given(on post: PostID) -> ViewerReactions { drafts[post] ?? settled(on: post) }

    /// Without a draft. The likes have the last word on ❤️: where they
    /// disagree with a send that moved it, it was refused, and what stood before
    /// is back. After one that did not, it is an earlier like refused late, or one
    /// given or taken back out of sight: ❤️ moves alone, the emotes stay.
    func settled(on post: PostID) -> ViewerReactions {
        let liked = isLiked(post)
        guard let sent = sent[post] else { return liked ? .heart : .none }
        let movedHeart = sent.now.hasHeart != sent.before.hasHeart
        return sent.now.hasHeart != liked && movedHeart ? sent.before : sent.now.with(heart: liked)
    }

    private func isLiked(_ post: PostID) -> Bool { likes.boostTotal(forTarget: post.rawValue) > 0 }

    /// What the number beside `post`'s ♥ counts besides its likes: the others'
    /// emotes, and the viewer's own but the ❤️ the likes count already. Added
    /// to a like count, it is the total.
    public func besideLikes(on post: PostID) -> Int64 {
        Int64(source.othersCount(on: post) + given(on: post).count - (isLiked(post) ? 1 : 0))
    }

    private func othersLikes(on post: PostID, likes: Int64) -> Int64 { max(0, likes - (isLiked(post) ? 1 : 0)) }

    /// ❤️ as the rail counts it: the others' likes, and the viewer's own hearts.
    public func hearts(on post: PostID, likes: Int64) -> Int64 {
        othersLikes(on: post, likes: likes) + Int64(given(on: post).times(ViewerReactions.heartID))
    }

    /// The rail's row (#3086): ❤️ first, then every emote the post was given,
    /// most counted first, then, short of `columns` in all, the fillers.
    public func row(for post: PostID, likes: Int64?, columns: Int, catalog: EmoteCatalog) -> [ReactionRailItem] {
        let mine = given(on: post)
        guard let heart = catalog.emote(id: ViewerReactions.heartID) else {
            return source.reactions(for: post, by: mine, filling: columns)
        }
        let like = ReactionRailItem(
            emote: heart, count: likes.map { Int(clamping: hearts(on: post, likes: $0)) },
            times: mine.times(ViewerReactions.heartID), isLike: true
        )
        return [like] + source.reactions(for: post, by: mine, filling: columns - 1)
    }

    // MARK: - Changing (`StakeSession+Reactions`)

    /// `reactions` shown on `post`, and sent nowhere yet. `quietly`: told to
    /// no one, because its like moves in the same turn (`StakeSession`), and a
    /// count read then must already be the total to come.
    func draft(_ reactions: ViewerReactions, on post: PostID, quietly: Bool = false) {
        let changed = given(on: post) != reactions
        drafts[post] = reactions
        if changed, !quietly { changes.send(post) }
    }

    /// The draft on `post`; nil with none.
    func draft(on post: PostID) -> ViewerReactions? { drafts[post] }

    /// The draft dropped: `post` as it was.
    func dropDraft(on post: PostID) {
        guard drafts.removeValue(forKey: post) != nil else { return }
        changes.send(post)
    }

    /// `reactions` are what the viewer gives `post` from now on, in the place
    /// of `before`: shown at once, and sent. Its like has moved already.
    func send(_ reactions: ViewerReactions, over before: ViewerReactions, on post: PostID) {
        turn += 1
        let turn = turn
        sent[post] = Sent(now: reactions, before: before, turn: turn)
        drafts[post] = nil
        changes.send(post)
        Task { [weak self, source] in
            do {
                try await source.send(reactions, on: post)
            } catch {
                self?.refused(turn: turn, on: post)
            }
        }
    }

    /// The source did not save them: what they replaced is back, its ❤️ as the
    /// likes have it. Nothing when a later send has the answer to come.
    private func refused(turn: Int, on post: PostID) {
        guard let sent = sent[post], sent.turn == turn else { return }
        let back = sent.before.with(heart: isLiked(post))
        self.sent[post] = Sent(now: back, before: back, turn: turn)
        changes.send(post)
        onRefused?(post)
    }

    private func forget() {
        viewer += 1
        let posts = Set(sent.keys).union(drafts.keys)
        sent = [:]
        drafts = [:]
        posts.forEach(changes.send)
    }
}
