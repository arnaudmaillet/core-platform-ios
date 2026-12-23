import Foundation

/// What a screen reads of the viewer's wallet: the balances it shows and what
/// the viewer has staked so far (#2377).
///
/// Modules hold the wallet through this protocol (or `WalletStaking`), never
/// through `WalletStore`. Only the app builds the store. A test can then hand
/// a screen a fake instead of the real store, with its storage, server and
/// launch arguments.
///
/// Observers follow the instance's own `changes` (#2376), so a fake sends
/// its changes there.
public protocol WalletReading: AnyObject, Sendable {
    /// Sent after every balance-affecting change, on whatever thread made it.
    var changes: StoreChanges<Void> { get }
    /// The likes the viewer can spend.
    var balance: Int { get }
    /// What a stake control judges affordability against: the balance, and
    /// no limit for a guest (their tap is the member gate's to answer).
    var stakeableBalance: Int { get }
    /// Shots left in the active stake pack; 0 when none is loaded.
    var stakeShots: Int { get }
    /// The whole wallet, read at once.
    func snapshot() -> WalletSnapshot
    /// Total likes ever boosted into one post or comment, this device.
    func boostTotal(forTarget targetID: String) -> Int
    /// Every stake: the active ones first, soonest to settle first; then the
    /// settled ones, most recent first.
    func stakes() -> [WalletStake]
}

/// What a screen that stakes needs of the wallet: put likes or shots on a
/// target, take them back during the undo window, and commit or settle the
/// stake once the server has answered (#2377).
public protocol WalletStaking: WalletReading {
    /// A like costs a like-point (the economy). False for
    /// `ClassicLikeStore`, the paused economy's (#3095): a like is free, one
    /// per viewer, and nothing about it speaks of stakes.
    var chargesLikes: Bool { get }
    func stake(_ spend: WalletStakeSpend, on targetID: String) -> WalletBoostOutcome
    func undoBoost(targetID: String, amount: Int) -> (newBalance: Int, targetTotal: Int)?
    func commitStakes(on targetID: String)
    func settleCommittedStake(targetID: String, asked: Int, spent: Int)
    /// The viewer's whole stake on a post taken back, at any time (#3084,
    /// `-reaction-toggle`): what the outbox still holds is cancelled, what
    /// it committed is queued to be taken back on the server — or, where no
    /// take-back can reach the server, nothing moves (`.final`).
    @discardableResult
    func takeBackStake(on targetID: String) -> WalletTakeBack
    /// The server's answer to a queued take-back (#3084): what it still
    /// holds of it — all of it when it refused — goes back on the post.
    func settleTakeBack(targetID: String, asked: Int, stillHeld: Int)
}

extension WalletStaking {
    public var chargesLikes: Bool { true }
}

/// What a take-back did (`WalletStaking.takeBackStake`, #3084).
public enum WalletTakeBack: Equatable, Sendable {
    /// `likes` came back to the balance and left the post.
    case takenBack(likes: Int)
    /// The viewer holds nothing on the post.
    case nothingHeld
    /// The stake is committed and no take-back reaches the server yet
    /// (backend#1012): nothing moved, the like stays.
    case final(held: Int)
    /// No free like reaches the server yet (#3095, backend#1013): nothing
    /// moved.
    case unavailable
}

extension WalletStore: WalletStaking {}
