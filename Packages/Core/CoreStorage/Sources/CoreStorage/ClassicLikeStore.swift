import Foundation

/// The likes while the economy is paused (#3095, epic #3094): a like is a
/// like — free, unlimited, one per viewer, taken back by a second tap.
///
/// It stands where the wallet does (`WalletStaking`), so every control likes
/// through the ONE stake session (ADR 0017) and no screen has a second path:
/// the composition root hands the screens this store or the `WalletStore`,
/// and nothing else changes hands. What it changes, against the wallet:
///
/// - **Nothing is spent.** The balance is never read to judge a like, never
///   debited, never credited; no hourly limit, no cap but the one like; one's
///   own post can be liked. A shot has no pack.
/// - **The marks are its own**, per account, on the device. The wallet's
///   stakes are left as they are, for the economy's return.
/// - **A post already staked on is liked** (the owner's point 10): it shows
///   as one like. Taking it back is a mark here; the stake stays.
/// - **It is sent the way #3084's is**: an outbox (its own list), a take-back
///   inside the send delay cancels it, a later one is queued behind it. A
///   refused like comes off the post (`settleCommittedStake`), a refused
///   take-back goes back on it (`settleTakeBack`).
///
/// ⚠️ THE FLEET TAKES NO FREE LIKE YET (backend#1013): a like there is a
/// stake that spends points. `reachesServer` is false on it, and every tap is
/// refused (`.unavailable`), said on screen by the session: never a point
/// spent behind the viewer's back, never a like shown that is not saved.
public final class ClassicLikeStore: WalletStaking, @unchecked Sendable {
    public let changes = StoreChanges<Void>()

    private let wallet: any WalletReading
    private let outbox: LikeOutbox
    private let reachesServer: Bool
    private let defaults: UserDefaults
    private let scope: StorageScope
    private let now: @Sendable () -> Date
    private let lock = NSLock()
    /// The posts the wallet already holds a stake on, for the account it was
    /// read for. Read once per account: the economy is paused, nothing
    /// stakes, and a fresher listing must not read as likes given now.
    private var staked: (owner: StorageScope.Owner, posts: Set<String>)?
    private var walletObservation: StoreObservation?

    static let marksKey = "likes.classic.v1"
    /// The outbox's own list: a free like is never sent as a stake, nor a
    /// stake as a free like.
    public static let outboxKey = "likes.classic.outbox.v1"

    /// - Parameters:
    ///   - wallet: the paused wallet, whose stakes show as likes.
    ///   - outbox: where a like waits to be sent, on `outboxKey`.
    ///   - reachesServer: whether a free like can be saved at all.
    public init(
        wallet: any WalletReading, outbox: LikeOutbox, reachesServer: Bool, scope: StorageScope,
        defaults: UserDefaults = .standard, now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.wallet = wallet
        self.outbox = outbox
        self.reachesServer = reachesServer
        self.scope = scope
        self.defaults = defaults
        self.now = now
        // The wallet follows the account that arrives, and says so.
        walletObservation = wallet.changes.observe { [weak self] in self?.changes.send() }
    }

    public var chargesLikes: Bool { false }

    // MARK: - The likes

    /// Whether the viewer likes the post.
    public func isLiked(_ postID: String) -> Bool {
        let staked = stakedPosts()
        return lock.withLock { Self.isLiked(postID, marks: marksLocked(), staked: staked) }
    }

    /// 1 on a liked post, 0 elsewhere.
    public func boostTotal(forTarget targetID: String) -> Int { isLiked(targetID) ? 1 : 0 }

    /// Every liked post, one like each: what `WalletStakeLikes` moves the
    /// counts by.
    public func stakes() -> [WalletStake] {
        let staked = stakedPosts()
        let marks = lock.withLock { marksLocked() }
        let liked = Set(marks.keys).union(staked).filter { Self.isLiked($0, marks: marks, staked: staked) }
        return liked.sorted().map { postID in
            WalletStake(
                targetID: postID, amount: 1, stakedAt: Date(timeIntervalSince1970: marks[postID] ?? 0),
                settlesAt: .distantFuture, outcome: nil
            )
        }
    }

    /// The viewer's one like on a post that has none of theirs.
    public func stake(_ spend: WalletStakeSpend, on targetID: String) -> WalletBoostOutcome {
        guard case .likes = spend else { return .noShotsLeft }
        guard reachesServer else { return .unavailable }
        guard !isLiked(targetID) else { return .targetCapReached(targetTotal: 1) }
        mark(targetID, liked: true)
        outbox.record(likes: 1, on: .post(targetID))
        changes.send()
        return .boosted(newBalance: wallet.balance, targetTotal: 1, spent: 1)
    }

    /// The viewer's like taken back: the outbox still holds it, or a
    /// take-back is queued behind it.
    @discardableResult
    public func takeBackStake(on targetID: String) -> WalletTakeBack {
        guard isLiked(targetID) else { return .nothingHeld }
        guard reachesServer else { return .unavailable }
        if outbox.cancel(likes: 1, on: .post(targetID)) == 0 {
            outbox.recordTakeBack(likes: 1, on: .post(targetID))
        }
        mark(targetID, liked: false)
        changes.send()
        return .takenBack(likes: 1)
    }

    /// The like given and not sent yet, taken back (the post turned
    /// unavailable under it).
    public func undoBoost(targetID: String, amount: Int) -> (newBalance: Int, targetTotal: Int)? {
        guard amount > 0, outbox.cancel(likes: 1, on: .post(targetID)) > 0 else { return nil }
        mark(targetID, liked: false)
        changes.send()
        return (wallet.balance, 0)
    }

    public func commitStakes(on targetID: String) { outbox.seal(target: .post(targetID)) }

    /// The server's answer to a like: one it did not take comes off the
    /// post, unless a later tap on it is still to be sent and decides.
    public func settleCommittedStake(targetID: String, asked: Int, spent: Int) {
        guard spent < asked, !awaitsSending(targetID), isLiked(targetID) else { return }
        mark(targetID, liked: false)
        changes.send()
    }

    /// The server's answer to a take-back: a like it still holds is back on
    /// the post, unless a later tap decides.
    public func settleTakeBack(targetID: String, asked: Int, stillHeld: Int) {
        guard stillHeld > 0, !awaitsSending(targetID), !isLiked(targetID) else { return }
        mark(targetID, liked: true)
        changes.send()
    }

    // MARK: - The wallet, only read

    public var balance: Int { wallet.balance }
    /// No limit: a like is never refused for the balance.
    public var stakeableBalance: Int { .max }
    /// No shot while the economy is paused.
    public var stakeShots: Int { 0 }
    public func snapshot() -> WalletSnapshot { wallet.snapshot() }

    // MARK: - Marks

    /// When each post was liked (seconds since 1970); `takenBack` on a post
    /// liked before the pause and taken back since.
    private typealias Marks = [String: Double]
    private static let takenBack: Double = -1

    private static func isLiked(_ postID: String, marks: Marks, staked: Set<String>) -> Bool {
        if let mark = marks[postID] { return mark != takenBack }
        return staked.contains(postID)
    }

    private func mark(_ postID: String, liked: Bool) {
        let staked = stakedPosts()
        lock.withLock {
            var marks = marksLocked()
            if liked {
                marks[postID] = now().timeIntervalSince1970
            } else {
                marks[postID] = staked.contains(postID) ? Self.takenBack : nil
            }
            defaults.set(marks, forKey: scope.accountKey(Self.marksKey))
        }
    }

    private func marksLocked() -> Marks {
        defaults.dictionary(forKey: scope.accountKey(Self.marksKey)) as? Marks ?? [:]
    }

    private func stakedPosts() -> Set<String> {
        let owner = scope.owner
        if let known = lock.withLock({ staked }), known.owner == owner { return known.posts }
        // Outside the lock: the wallet has its own.
        let posts = Set(wallet.stakes().filter { $0.amount > 0 }.map(\.targetID))
        lock.withLock { staked = (owner, posts) }
        return posts
    }

    /// A tap on the post made after the one just answered is still queued.
    private func awaitsSending(_ postID: String) -> Bool {
        outbox.batches.contains { $0.target == .post(postID) }
    }
}
