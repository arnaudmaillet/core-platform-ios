import Foundation

/// A like taken back at any time (#3084, `-reaction-toggle`): one like per
/// viewer, a second tap on ♥ takes it back, and its point comes back to the
/// balance with no refund toast.
///
/// - **Not committed yet** (the burst's taps, while its toast is up): the
///   outbox cancels them, as an undo does.
/// - **Committed** (the toast has gone, the batch sealed or sent): a
///   take-back batch is queued in the outbox (`LikeOutbox.recordTakeBack`),
///   which the sender sends in order, after the stake it takes back, through
///   its take-back (`LikeTakingBack`). The balance and the post's stake move
///   at once; the server's answer settles what it did not take back
///   (`settleTakeBack`).
/// - **No take-back reaches the server** (`takesBackCommittedLikes` false:
///   the fleet has none yet, backend#1012): a committed like is final,
///   `.final`, and nothing moves.
/// - **No outbox** (tests, previews, a wallet that stands alone): the local
///   ledger gives the stake back.
extension WalletStore {
    @discardableResult
    public func takeBackStake(on targetID: String) -> WalletTakeBack {
        let held = boostTotal(forTarget: targetID)
        guard held > 0 else { return .nothingHeld }
        if let likeOutbox, case .member = scope.owner {
            let target = LikeOutbox.Target.post(targetID)
            let uncommitted = min(held, likeOutbox.pendingLikes(on: target))
            let committed = held - uncommitted
            guard committed == 0 || takesBackCommittedLikes else { return .final(held: held) }
            if uncommitted > 0 { likeOutbox.cancel(likes: uncommitted, on: target) }
            if committed > 0 { likeOutbox.recordTakeBack(likes: committed, on: target) }
        }
        guard let result = refund(targetID: targetID, amount: held) else { return .nothingHeld }
        postDidChange()
        return .takenBack(likes: held - result.targetTotal)
    }

    /// What the server still holds of a take-back (it refused: all of it) is
    /// on the post again: staked again on the device, with no outbox entry —
    /// the server has it already. A take-back it answered holds nothing more,
    /// whatever it gave back. The server's list forgets the stake it gave
    /// back, so the wallet's stakes agree with the post's count.
    public func settleTakeBack(targetID: String, asked: Int, stillHeld: Int) {
        let kept = min(asked, max(0, stillHeld))
        let takenBack = asked - kept
        lock.withLock {
            if takenBack > 0, var server = lockedServerStakes {
                server.stakes = server.stakes.compactMap { stake in
                    guard stake.targetID == targetID else { return stake }
                    let left = stake.amount - takenBack
                    guard left > 0 else { return nil }
                    return WalletStake(
                        targetID: stake.targetID, amount: left, stakedAt: stake.stakedAt,
                        settlesAt: stake.settlesAt, outcome: stake.outcome
                    )
                }
                lockedServerStakes = server
            }
            if kept > 0 { _ = boostLocked(targetID: targetID, amount: kept) }
        }
        postDidChange()
    }
}
